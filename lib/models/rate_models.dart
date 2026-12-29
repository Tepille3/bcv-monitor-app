import 'package:material_ui/material_ui.dart';

enum CurrencyType { usd, eur, usdt }

extension CurrencyTypeX on CurrencyType {
  String get code {
    switch (this) {
      case CurrencyType.usd:
        return 'USD';
      case CurrencyType.eur:
        return 'EUR';
      case CurrencyType.usdt:
        return 'USDT';
    }
  }

  String get label {
    switch (this) {
      case CurrencyType.usd:
        return 'Dólares';
      case CurrencyType.eur:
        return 'Euros';
      case CurrencyType.usdt:
        return 'USDT';
    }
  }

  String get flag {
    switch (this) {
      case CurrencyType.usd:
        return '💵';
      case CurrencyType.eur:
        return '💶';
      case CurrencyType.usdt:
        return '🟠';
    }
  }

  Color get color {
    switch (this) {
      case CurrencyType.usd:
        return const Color(0xFF3B82F6);
      case CurrencyType.eur:
        return const Color(0xFF38BDF8);
      case CurrencyType.usdt:
        return const Color(0xFFF59E0B);
    }
  }
}

enum RateSource { api, direct, cache }

class RateEntry {
  const RateEntry({
    required this.fecha,
    required this.fechaVenezuela,
    this.usd,
    this.eur,
    this.usdt,
    this.ultimaActualizacion,
  });

  /// ISO date key `YYYY-MM-DD`.
  final String fecha;

  /// Human-readable date string from BCV or formatted in Spanish.
  final String fechaVenezuela;

  final double? usd;
  final double? eur;
  final double? usdt;
  final String? ultimaActualizacion;

  double? rateFor(CurrencyType currency) {
    switch (currency) {
      case CurrencyType.usd:
        return usd;
      case CurrencyType.eur:
        return eur;
      case CurrencyType.usdt:
        return usdt;
    }
  }

  RateEntry copyWith({
    String? fecha,
    String? fechaVenezuela,
    double? usd,
    double? eur,
    double? usdt,
    String? ultimaActualizacion,
  }) {
    return RateEntry(
      fecha: fecha ?? this.fecha,
      fechaVenezuela: fechaVenezuela ?? this.fechaVenezuela,
      usd: usd ?? this.usd,
      eur: eur ?? this.eur,
      usdt: usdt ?? this.usdt,
      ultimaActualizacion: ultimaActualizacion ?? this.ultimaActualizacion,
    );
  }

  Map<String, dynamic> toJson() => {
        'fecha': fecha,
        'fechaVenezuela': fechaVenezuela,
        'tasas': {
          'USD': usd,
          'EUR': eur,
          'USDT': usdt,
        },
        'ultima_actualizacion': ultimaActualizacion,
      };

  factory RateEntry.fromJson(Map<String, dynamic> json) {
    final tasas = json['tasas'] as Map<String, dynamic>?;
    final usdVal = _toDouble(tasas?['USD'] ?? json['usd']);
    final eurRaw = _toDouble(tasas?['EUR'] ?? json['eur']);
    final eurVal = (eurRaw != null && eurRaw > 10) ? eurRaw : null;
    final usdtVal = _toDouble(tasas?['USDT'] ?? json['usdt']);

    return RateEntry(
      fecha: (json['fecha'] ?? json['date'] ?? '').toString(),
      fechaVenezuela: (json['fechaVenezuela'] ?? json['fecha'] ?? '').toString(),
      usd: usdVal,
      eur: eurVal,
      usdt: usdtVal,
      ultimaActualizacion: json['ultima_actualizacion']?.toString(),
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.isNaN ? null : value.toDouble();
    return double.tryParse(value.toString());
  }
}

class RateSnapshot {
  const RateSnapshot({
    required this.source,
    required this.current,
    required this.bcvHistorial,
    required this.usdtHistorial,
    required this.fetchedAtMs,
  });

  final RateSource source;
  final RateEntry current;
  final List<RateEntry> bcvHistorial;
  final List<RateEntry> usdtHistorial;
  final int fetchedAtMs;

  RateSnapshot copyWith({
    RateSource? source,
    RateEntry? current,
    List<RateEntry>? bcvHistorial,
    List<RateEntry>? usdtHistorial,
    int? fetchedAtMs,
  }) {
    return RateSnapshot(
      source: source ?? this.source,
      current: current ?? this.current,
      bcvHistorial: bcvHistorial ?? this.bcvHistorial,
      usdtHistorial: usdtHistorial ?? this.usdtHistorial,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'source': source.name,
        'current': current.toJson(),
        'bcvHistorial': bcvHistorial.map((e) => e.toJson()).toList(),
        'usdtHistorial': usdtHistorial.map((e) => e.toJson()).toList(),
        'fetchedAtMs': fetchedAtMs,
      };

  factory RateSnapshot.fromJson(Map<String, dynamic> json) {
    final sourceName = json['source']?.toString() ?? 'cache';
    final source = RateSource.values.firstWhere(
      (e) => e.name == sourceName,
      orElse: () => RateSource.cache,
    );
    final bcvList = (json['bcvHistorial'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(RateEntry.fromJson)
        .toList();
    final usdtList = (json['usdtHistorial'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(RateEntry.fromJson)
        .toList();
    final currentMap = json['current'] as Map<String, dynamic>?;

    return RateSnapshot(
      source: source,
      current: currentMap != null
          ? RateEntry.fromJson(currentMap)
          : (bcvList.isNotEmpty
              ? bcvList.first
              : const RateEntry(fecha: '', fechaVenezuela: '')),
      bcvHistorial: bcvList,
      usdtHistorial: usdtList,
      fetchedAtMs: (json['fetchedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}
