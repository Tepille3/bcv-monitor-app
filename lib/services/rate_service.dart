import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/rate_models.dart';
import '../utils/number_utils.dart';

class RateService {
  static const String apiBaseUrl = 'https://bcv-project.vercel.app';
  static const String bcvUrl = 'https://www.bcv.org.ve/';
  static const String bcvUsdBackendUrl =
      'https://www.bcv.org.ve/backend/abrir-bcv-dolar';
  static const String bcvEurBackendUrl =
      'https://www.bcv.org.ve/backend/abrir-bcv-euro';
  static const String binanceP2pUrl =
      'https://p2p.binance.com/bapi/c2c/v2/friendly/c2c/adv/search';

  static const String _cacheKey = 'bcv_monitor_snapshot_v1';
  static const String _themeKey = 'bcv_monitor_theme_dark';

  /// Loads persisted theme preference (dark by default, matching the web app).
  Future<bool> loadIsDarkTheme() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_themeKey) ?? true;
  }

  Future<void> saveIsDarkTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themeKey, isDark);
  }

  /// Loads last cached snapshot for instant offline startup.
  Future<RateSnapshot?> loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return RateSnapshot.fromJson(map).copyWith(source: RateSource.cache);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCache(RateSnapshot snapshot) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(snapshot.toJson()));
    } catch (_) {}
  }

  /// Hybrid strategy:
  /// 1) Try deployed Vercel API first (includes shared 3-year / 1095-day Redis history).
  /// 2) On failure, fall back to direct BCV + Binance P2P scraping in Dart.
  /// 3) On total failure, return cached snapshot if available.
  Future<RateSnapshot?> fetchRates({RateSnapshot? fallbackCache}) async {
    final apiResult = await _fetchFromApi();
    if (apiResult != null) {
      await saveCache(apiResult);
      return apiResult;
    }

    final directResult = await _fetchDirectFallback(fallbackCache);
    if (directResult != null) {
      await saveCache(directResult);
      return directResult;
    }

    return fallbackCache ?? await loadCache();
  }

  /// Fetches historical rate for a specific `YYYY-MM-DD` date.
  /// Checks the API first, then local cached history.
  Future<RateEntry?> fetchRateByDate(
    String dateKey, {
    RateSnapshot? cache,
  }) async {
    try {
      final uri = Uri.parse('$apiBaseUrl/api/rates-by-date?date=$dateKey');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['success'] == true) {
          return RateEntry.fromJson({
            'fecha': data['date'] ?? dateKey,
            'fechaVenezuela': data['fechaVenezuela'] ?? formatFechaLarga(dateKey),
            'tasas': data['tasas'],
            'ultima_actualizacion': data['fuente'],
          });
        }
      }
    } catch (_) {}

    if (cache != null) {
      for (final entry in cache.bcvHistorial) {
        if (entry.fecha == dateKey) return entry;
      }
      for (final entry in cache.usdtHistorial) {
        if (entry.fecha == dateKey) return entry;
      }
    }
    return null;
  }

  Future<RateSnapshot?> _fetchFromApi() async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final uri = Uri.parse('$apiBaseUrl/api/consulta?nocache=$ts');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final historial = (data['historial'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(RateEntry.fromJson)
          .toList();
      final usdtHistorial = (data['usdtHistorial'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(RateEntry.fromJson)
          .toList();

      if (data['success'] != true && historial.isEmpty) {
        return null;
      }

      final hoyKey = venezuelaDateKey();
      final current = data['success'] == true
          ? RateEntry.fromJson({
              'fecha': _resolveCurrentFecha(historial, hoyKey),
              'fechaVenezuela': data['fechaVenezuela'] ?? '',
              'tasas': data['tasas'],
              'ultima_actualizacion': data['ultima_actualizacion'],
            })
          : historial.first;

      if (current.usd == null && current.eur == null && current.usdt == null) {
        return null;
      }

      return RateSnapshot(
        source: RateSource.api,
        current: current,
        bcvHistorial: historial,
        usdtHistorial: usdtHistorial,
        fetchedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }

  String _resolveCurrentFecha(List<RateEntry> historial, String fallback) {
    for (final entry in historial) {
      if (entry.fecha.compareTo(fallback) <= 0) {
        return entry.fecha;
      }
    }
    return historial.isNotEmpty ? historial.first.fecha : fallback;
  }

  /// Creates an HTTP client that relaxes SSL validation ONLY for `bcv.org.ve`
  /// (mirrors `rejectUnauthorized: false` in the original Node.js scraper).
  IOClient _createBcvClient() {
    final ioClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..badCertificateCallback = (cert, host, port) =>
          host.toLowerCase().endsWith('bcv.org.ve');
    return IOClient(ioClient);
  }

  Future<RateSnapshot?> _fetchDirectFallback(RateSnapshot? prevCache) async {
    final bcvFuture = _fetchBcvWithFallback();
    final usdtFuture = _fetchFromBinanceP2P();

    final bcv = await bcvFuture;
    final usdt = await usdtFuture;

    if ((bcv == null || bcv.usd == null) && usdt == null) {
      return null;
    }

    final hoyKey = venezuelaDateKey();
    final fechaKey = bcv?.fechaKey ?? hoyKey;
    final fechaLarga = bcv?.fechaVenezuela ?? formatFechaLarga(fechaKey);

    final usdVal = bcv?.usd ?? prevCache?.current.usd;
    final eurVal = bcv?.eur ?? prevCache?.current.eur;
    final usdtVal = usdt ?? prevCache?.current.usdt;

    final entry = RateEntry(
      fecha: fechaKey,
      fechaVenezuela: fechaLarga,
      usd: usdVal,
      eur: eurVal,
      usdt: usdtVal,
      ultimaActualizacion:
          '${bcv?.fuente ?? "Binance P2P"} (Directo) | Fecha BCV: $fechaLarga',
    );

    final mergedBcv = _mergeEntry(prevCache?.bcvHistorial ?? [], entry);
    final mergedUsdt = usdtVal != null
        ? _mergeEntry(
            prevCache?.usdtHistorial ?? [],
            RateEntry(
              fecha: hoyKey,
              fechaVenezuela: formatFechaLarga(hoyKey),
              usdt: usdtVal,
            ),
          )
        : (prevCache?.usdtHistorial ?? []);

    return RateSnapshot(
      source: RateSource.direct,
      current: entry,
      bcvHistorial: mergedBcv,
      usdtHistorial: mergedUsdt,
      fetchedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  List<RateEntry> _mergeEntry(List<RateEntry> list, RateEntry entry) {
    final filtered = list.where((e) => e.fecha != entry.fecha).toList();
    filtered.insert(0, entry);
    filtered.sort((a, b) => b.fecha.compareTo(a.fecha));
    return filtered.take(1095).toList();
  }

  Future<_BcvParsed?> _fetchBcvWithFallback() async {
    final mainPage = await _scrapeBcvHome();
    if (mainPage != null && mainPage.usd != null && mainPage.usd! > 0) {
      return mainPage;
    }
    return _fetchBcvBackend();
  }

  Future<_BcvParsed?> _scrapeBcvHome() async {
    final client = _createBcvClient();
    try {
      final response = await client.get(
        Uri.parse(bcvUrl),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          'Accept-Language': 'es-ES,es;q=0.9',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;

      final document = html_parser.parse(response.body);
      double? usd;
      double? eur;

      final dolarEl = document.querySelector('#dolar');
      if (dolarEl != null) {
        final txt = dolarEl.querySelector('strong')?.text.trim() ?? dolarEl.text;
        final val = parseFlexibleNumber(txt);
        if (val != null && val > 0) usd = val;
      }

      final euroEl = document.querySelector('#euro');
      if (euroEl != null) {
        final txt = euroEl.querySelector('strong')?.text.trim() ?? euroEl.text;
        final val = parseFlexibleNumber(txt);
        if (val != null && val > 0) eur = val;
      }

      // Secondary selector fallback (div.recuadrotsmc)
      if (usd == null || eur == null) {
        final pattern = RegExp(r'\b(USD|EUR)\b\s*([\d.,]+)', caseSensitive: false);
        for (final el in document.querySelectorAll('div.recuadrotsmc')) {
          final text = el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          final match = pattern.firstMatch(text);
          if (match != null) {
            final code = match.group(1)?.toUpperCase();
            final val = parseFlexibleNumber(match.group(2));
            if (val != null && val > 0) {
              if (code == 'USD' && usd == null) usd = val;
              if (code == 'EUR' && eur == null) eur = val;
            }
          }
        }
      }

      final fechaEl = document.querySelector('span.date-display-single');
      final rawFecha = fechaEl?.text
              .replaceAll(RegExp(r'Fecha\s*Valor:\s*', caseSensitive: false), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim() ??
          '';

      String? fechaKey;
      String? fechaVenezuela;
      final dateMatch = RegExp(r'(\d{1,2})\s+(\w+)\s+(\d{4})').firstMatch(rawFecha);
      if (dateMatch != null) {
        final dia = dateMatch.group(1)!.padLeft(2, '0');
        final mesNombre = dateMatch.group(2)!.toLowerCase();
        final mes = mesesNombreAMes[mesNombre] ?? '01';
        final anio = dateMatch.group(3)!;
        fechaKey = '$anio-$mes-$dia';
        fechaVenezuela = '$dia de $mesNombre de $anio';
      }

      return _BcvParsed(
        usd: usd,
        eur: eur,
        fechaKey: fechaKey,
        fechaVenezuela: fechaVenezuela,
        fuente: 'BCV (www.bcv.org.ve)',
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<_BcvParsed?> _fetchBcvBackend() async {
    final client = _createBcvClient();
    try {
      final results = await Future.wait([
        client
            .get(Uri.parse(bcvUsdBackendUrl))
            .timeout(const Duration(seconds: 8)),
        client
            .get(Uri.parse(bcvEurBackendUrl))
            .timeout(const Duration(seconds: 8)),
      ]);
      final usd = results[0].statusCode == 200
          ? parseFlexibleNumber(results[0].body)
          : null;
      final eur = results[1].statusCode == 200
          ? parseFlexibleNumber(results[1].body)
          : null;
      if (usd == null && eur == null) return null;

      final hoy = venezuelaDateKey();
      return _BcvParsed(
        usd: usd,
        eur: eur,
        fechaKey: hoy,
        fechaVenezuela: formatFechaLarga(hoy),
        fuente: 'BCV Backend',
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<double?> _fetchFromBinanceP2P() async {
    try {
      final sides = await Future.wait([
        _fetchBinanceSide('SELL'),
        _fetchBinanceSide('BUY'),
      ]);
      final vals = sides.whereType<double>().where((v) => v > 0).toList();
      if (vals.isEmpty) return null;
      return vals.reduce((a, b) => a + b) / vals.length;
    } catch (_) {
      return null;
    }
  }

  Future<double?> _fetchBinanceSide(String tradeType) async {
    final response = await http
        .post(
          Uri.parse(binanceP2pUrl),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
          body: jsonEncode({
            'asset': 'USDT',
            'fiat': 'VES',
            'tradeType': tradeType,
            'page': 1,
            'rows': 20,
            'payTypes': [],
            'publisherType': null,
          }),
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final ads = data['data'] as List<dynamic>? ?? [];
    final prices = ads
        .whereType<Map<String, dynamic>>()
        .map((ad) => ad['adv'] as Map<String, dynamic>?)
        .map((adv) => parseFlexibleNumber(adv?['price']))
        .whereType<double>()
        .where((p) => p > 0)
        .toList()
      ..sort();

    if (prices.isEmpty) return null;
    final mid = prices.length ~/ 2;
    return prices.length.isOdd
        ? prices[mid]
        : (prices[mid - 1] + prices[mid]) / 2;
  }
}

class _BcvParsed {
  const _BcvParsed({
    this.usd,
    this.eur,
    this.fechaKey,
    this.fechaVenezuela,
    required this.fuente,
  });

  final double? usd;
  final double? eur;
  final String? fechaKey;
  final String? fechaVenezuela;
  final String fuente;
}
