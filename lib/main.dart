import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/rate_models.dart';
import 'services/rate_service.dart';
import 'services/update_service.dart';
import 'utils/number_utils.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MonitorBcvApp());
}

class MonitorBcvApp extends StatefulWidget {
  const MonitorBcvApp({super.key, this.rateService});

  final RateService? rateService;

  @override
  State<MonitorBcvApp> createState() => _MonitorBcvAppState();
}

class _MonitorBcvAppState extends State<MonitorBcvApp> {
  late final RateService _service = widget.rateService ?? RateService();
  bool _isDark = true;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final savedDark = await _service.loadIsDarkTheme();
    if (mounted) {
      setState(() => _isDark = savedDark);
    }
  }

  void _toggleTheme() {
    final next = !_isDark;
    setState(() => _isDark = next);
    _service.saveIsDarkTheme(next);
  }

  @override
  Widget build(BuildContext context) {
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.dark,
      surface: const Color(0xFF0D1123),
    );
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.light,
      surface: Colors.white,
    );

    return MaterialApp(
      title: 'Monitor BCV',
      debugShowCheckedModeBanner: false,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: lightScheme,
        scaffoldBackgroundColor: const Color(0xFFF0F4FF),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF070B14),
      ),
      home: HomePage(
        service: _service,
        isDark: _isDark,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.service,
    required this.isDark,
    required this.onToggleTheme,
  });

  final RateService service;
  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final UpdateService _updateService = UpdateService();
  RateSnapshot? _snapshot;
  RateEntry? _selectedEntry;
  CurrencyType _currency = CurrencyType.usd;

  bool _isLoading = false;
  bool _hasError = false;
  String? _calendarError;

  final TextEditingController _foreignCtrl = TextEditingController();
  final TextEditingController _bsCtrl = TextEditingController();
  bool _updatingFields = false;

  Timer? _refreshTimer;
  Timer? _dayCheckTimer;
  String _lastVenezuelaDay = '';

  @override
  void initState() {
    super.initState();
    _lastVenezuelaDay = venezuelaDateKey();
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForAppUpdate();
    });
    _refreshTimer = Timer.periodic(
      const Duration(hours: 1),
      (_) => _refreshRates(),
    );
    _dayCheckTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final today = venezuelaDateKey();
      if (_lastVenezuelaDay != today) {
        _lastVenezuelaDay = today;
        _refreshRates();
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _dayCheckTimer?.cancel();
    _foreignCtrl.dispose();
    _bsCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final cached = await widget.service.loadCache();
    if (cached != null && mounted) {
      setState(() {
        _snapshot = cached;
        _selectedEntry = _defaultEntryFor(_currency, cached);
      });
    }
    await _refreshRates();
  }

  Future<void> _checkForAppUpdate() async {
    final update = await _updateService.checkForUpdate();
    if (update == null || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(
        updateInfo: update,
        updateService: _updateService,
      ),
    );
  }

  Future<void> _refreshRates() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
      _calendarError = null;
    });

    final result = await widget.service.fetchRates(fallbackCache: _snapshot);
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (result != null) {
        _snapshot = result;
        _selectedEntry = _defaultEntryFor(_currency, result);
        _hasError = false;
      } else {
        _hasError = _snapshot == null;
      }
    });
    _clearConverter();
  }

  List<RateEntry> _activeHistory(CurrencyType currency, RateSnapshot? snap) {
    if (snap == null) return const [];
    return currency == CurrencyType.usdt
        ? snap.usdtHistorial
        : snap.bcvHistorial;
  }

  RateEntry? _defaultEntryFor(CurrencyType currency, RateSnapshot snap) {
    final hist = _activeHistory(currency, snap);
    if (hist.isEmpty) return snap.current;
    final hoy = venezuelaDateKey();
    for (final entry in hist) {
      if (entry.fecha == hoy) return entry;
    }
    for (final entry in hist) {
      if (entry.fecha.compareTo(hoy) <= 0) return entry;
    }
    return hist.first;
  }

  List<RateEntry> _visibleChipEntries() {
    final hist = _activeHistory(_currency, _snapshot);
    final hoy = venezuelaDateKey();
    final isUsdt = _currency == CurrencyType.usdt;

    // Mirror original behavior: hide future BCV "Próxima" rate when USDT is active.
    final futuras = isUsdt
        ? <RateEntry>[]
        : hist.where((e) => e.fecha.compareTo(hoy) > 0).toList();
    var pasadas = hist.where((e) => e.fecha.compareTo(hoy) <= 0).toList();
    if (isUsdt) {
      pasadas = pasadas.where((e) => e.usdt != null && e.usdt! > 0).toList();
    }

    return [...futuras, ...pasadas.take(3)];
  }

  void _onCurrencySelected(CurrencyType next) {
    if (next == _currency) return;
    setState(() {
      _currency = next;
      _calendarError = null;
      if (_snapshot != null) {
        _selectedEntry = _defaultEntryFor(next, _snapshot!);
      }
    });
    _clearConverter();
  }

  void _onEntrySelected(RateEntry entry) {
    setState(() {
      _selectedEntry = entry;
      _calendarError = null;
    });
    _clearConverter();
  }

  Future<void> _openCalendarLookup() async {
    final nowVe = venezuelaNow();
    final picked = await showDatePicker(
      context: context,
      initialDate: nowVe,
      firstDate: DateTime(nowVe.year - 3, nowVe.month, nowVe.day),
      lastDate: nowVe.add(const Duration(days: 7)),
      helpText: 'Buscar tasa por fecha',
      cancelText: 'Cancelar',
      confirmText: 'Buscar',
    );
    if (picked == null || !mounted) return;

    final dateKey = venezuelaDateKey(picked);
    setState(() {
      _isLoading = true;
      _calendarError = null;
    });

    final entry = await widget.service.fetchRateByDate(
      dateKey,
      cache: _snapshot,
    );
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (entry != null) {
        _selectedEntry = entry;
        _calendarError = null;
      } else {
        _calendarError =
            'No hay datos registrados para el ${formatFechaShort(dateKey, null)}.';
      }
    });
    if (entry != null) _clearConverter();
  }

  double? get _activeRate {
    final entry = _selectedEntry ?? _snapshot?.current;
    if (entry != null) {
      final val = entry.rateFor(_currency);
      if (val != null && val > 0) return val;
    }
    return _snapshot?.current.rateFor(_currency);
  }

  bool get _isShowingLiveUsdt {
    if (_currency != CurrencyType.usdt) return false;
    final entry = _selectedEntry;
    return entry == null || entry.usdt == null;
  }

  bool get _isViewingHistorical {
    final entry = _selectedEntry;
    if (entry == null || _snapshot == null) return false;
    final defaultEntry = _defaultEntryFor(_currency, _snapshot!);
    return defaultEntry != null && entry.fecha != defaultEntry.fecha;
  }

  void _clearConverter() {
    _updatingFields = true;
    _foreignCtrl.clear();
    _bsCtrl.clear();
    _updatingFields = false;
  }

  void _onForeignChanged(String raw) {
    if (_updatingFields) return;
    _updatingFields = true;
    final formatted = formatCentsInput(raw);
    _foreignCtrl.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    final val = parseCentsValue(formatted);
    final rate = _activeRate;
    if (val > 0 && rate != null && rate > 0) {
      final bsFormatted = formatVeRate(val * rate);
      _bsCtrl.value = TextEditingValue(
        text: bsFormatted,
        selection: TextSelection.collapsed(offset: bsFormatted.length),
      );
    } else {
      _bsCtrl.clear();
    }
    _updatingFields = false;
  }

  void _onBsChanged(String raw) {
    if (_updatingFields) return;
    _updatingFields = true;
    final formatted = formatCentsInput(raw);
    _bsCtrl.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    final val = parseCentsValue(formatted);
    final rate = _activeRate;
    if (val > 0 && rate != null && rate > 0) {
      final divFormatted = formatVeRate(val / rate);
      _foreignCtrl.value = TextEditingValue(
        text: divFormatted,
        selection: TextSelection.collapsed(offset: divFormatted.length),
      );
    } else {
      _foreignCtrl.clear();
    }
    _updatingFields = false;
  }

  void _copyToClipboard(String text, String label) {
    if (text.isEmpty || text == '—' || text == 'N/A') return;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copiado: $text'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  ({String text, Color color}) _badgeInfo() {
    if (_isLoading && _snapshot == null) {
      return (text: 'Conectando...', color: const Color(0xFF6366F1));
    }
    if (_isLoading) {
      return (text: 'Actualizando...', color: const Color(0xFF6366F1));
    }
    if (_hasError && _snapshot == null) {
      return (text: 'Error de conexión', color: const Color(0xFFEF4444));
    }
    if (_isViewingHistorical && _selectedEntry != null) {
      return (
        text: formatFechaShort(_selectedEntry!.fecha, null),
        color: const Color(0xFFF59E0B),
      );
    }
    switch (_snapshot?.source) {
      case RateSource.api:
        return (
          text: _currency == CurrencyType.usdt
              ? 'Referencia Binance P2P'
              : 'Tasa Oficial BCV',
          color: const Color(0xFF10B981),
        );
      case RateSource.direct:
        return (
          text: 'Fallback directo',
          color: const Color(0xFF3B82F6),
        );
      case RateSource.cache:
      case null:
        return (
          text: 'Datos en caché',
          color: const Color(0xFFF59E0B),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final cardBg = isDark ? const Color(0xFF0D1123) : Colors.white;
    final cardBorder = isDark
        ? Colors.indigo.withValues(alpha: 0.22)
        : Colors.indigo.withValues(alpha: 0.12);
    final mutedText = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF070A16) : const Color(0xFFF8FAFC);

    final rate = _activeRate;
    final rateText = rate != null ? formatVeRate(rate) : '—';
    final entry = _selectedEntry ?? _snapshot?.current;
    final fechaDisplay = _isShowingLiveUsdt
        ? formatFechaShort(venezuelaDateKey(), null)
        : formatFechaShort(entry?.fecha, entry?.fechaVenezuela);
    final badge = _badgeInfo();
    final chips = _visibleChipEntries();
    final hoyKey = venezuelaDateKey();

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshRates,
          color: _currency.color,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ───── TOP BAR ─────
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            'assets/icon.png',
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Monitor BCV',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              Text(
                                'Banco Central de Venezuela',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: mutedText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Actualizar',
                          onPressed: _isLoading ? null : _refreshRates,
                          icon: _isLoading
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _currency.color,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                        ),
                        IconButton(
                          tooltip: 'Cambiar tema',
                          onPressed: widget.onToggleTheme,
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // ───── RATE CARD ─────
                    _CardShell(
                      backgroundColor: cardBg,
                      borderColor: cardBorder,
                      child: Column(
                        children: [
                          // Status badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: badge.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: badge.color.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: badge.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  badge.text,
                                  style: TextStyle(
                                    color: badge.color,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 14),

                          // Currency selector pills
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: inputBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: cardBorder),
                            ),
                            child: Row(
                              children: CurrencyType.values.map((c) {
                                final selected = c == _currency;
                                return Expanded(
                                  child: GestureDetector(
                                    onTap: () => _onCurrencySelected(c),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? c.color.withValues(alpha: 0.18)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: selected
                                              ? c.color.withValues(alpha: 0.5)
                                              : Colors.transparent,
                                        ),
                                      ),
                                      child: Text(
                                        '${c.flag} ${c.code}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          fontSize: 13,
                                          color: selected ? c.color : mutedText,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Hero rate (tap to copy)
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _copyToClipboard(
                              rateText,
                              'Tasa ${_currency.code}',
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    rateText,
                                    style: TextStyle(
                                      fontSize: 44,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.2,
                                      color: _currency.color,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Bolívares por ${_currency.code}  •  toca para copiar',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: 14),

                          // Fecha Valor
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 14,
                                color: mutedText,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Fecha Valor: ',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: mutedText,
                                ),
                              ),
                              Text(
                                fechaDisplay,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),

                          if (_calendarError != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _calendarError!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),
                          Divider(height: 1, color: cardBorder),
                          const SizedBox(height: 12),

                          // Historial chips + Calendar button
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'HISTORIAL',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: mutedText,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                ...chips.map((item) {
                                  final isFuture =
                                      item.fecha.compareTo(hoyKey) > 0;
                                  final isActive =
                                      _selectedEntry?.fecha == item.fecha;
                                  final chip = formatChipDate(item.fecha);
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => _onEntrySelected(item),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isActive
                                              ? _currency.color
                                                  .withValues(alpha: 0.18)
                                              : inputBg,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isActive
                                                ? _currency.color
                                                : (isFuture
                                                    ? const Color(0xFFF59E0B)
                                                        .withValues(alpha: 0.5)
                                                    : cardBorder),
                                          ),
                                        ),
                                        child: Column(
                                          children: [
                                            if (isFuture)
                                              const Text(
                                                'PRÓXIMA',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFFF59E0B),
                                                ),
                                              ),
                                            Text(
                                              chip.day,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isActive
                                                    ? _currency.color
                                                    : mutedText,
                                              ),
                                            ),
                                            Text(
                                              chip.date,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: isActive
                                                    ? _currency.color
                                                    : null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                                InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _openCalendarLookup,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: inputBg,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: cardBorder),
                                    ),
                                    child: Icon(
                                      Icons.date_range_rounded,
                                      size: 20,
                                      color: _currency.color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ───── CONVERTER CARD ─────
                    _CardShell(
                      backgroundColor: cardBg,
                      borderColor: cardBorder,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: _currency.color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.swap_vert_rounded,
                                  size: 20,
                                  color: _currency.color,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Conversor',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Conversión en tiempo real',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _clearConverter,
                                icon: const Icon(
                                  Icons.backspace_outlined,
                                  size: 16,
                                ),
                                label: const Text('Limpiar'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _AmountInput(
                            label: _currency.label,
                            code: _currency.code,
                            accent: _currency.color,
                            background: inputBg,
                            borderColor: cardBorder,
                            controller: _foreignCtrl,
                            onChanged: _onForeignChanged,
                            onCopy: () => _copyToClipboard(
                              _foreignCtrl.text,
                              _currency.code,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _AmountInput(
                            label: 'Bolívares',
                            code: 'VES',
                            accent: const Color(0xFF10B981),
                            background: inputBg,
                            borderColor: cardBorder,
                            controller: _bsCtrl,
                            onChanged: _onBsChanged,
                            onCopy: () => _copyToClipboard(
                              _bsCtrl.text,
                              'Bolívares',
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_snapshot?.fetchedAtMs != null &&
                        _snapshot!.fetchedAtMs > 0) ...[
                      const SizedBox(height: 14),
                      Text(
                        _formatLastSync(_snapshot!.fetchedAtMs),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: mutedText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatLastSync(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
        .subtract(const Duration(hours: 4));
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'Última sincronización: $hh:$mm VET';
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
  });

  final Color backgroundColor;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _AmountInput extends StatelessWidget {
  const _AmountInput({
    required this.label,
    required this.code,
    required this.accent,
    required this.background,
    required this.borderColor,
    required this.controller,
    required this.onChanged,
    required this.onCopy,
  });

  final String label;
  final String code;
  final Color accent;
  final Color background;
  final Color borderColor;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  code,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: onChanged,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    hintText: '0,00',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copiar',
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.updateInfo,
    required this.updateService,
  });

  final AppUpdateInfo updateInfo;
  final UpdateService updateService;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _error;

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _startUpdate() async {
    setState(() {
      _downloading = true;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = widget.updateInfo.apkSizeBytes;
      _error = null;
    });

    try {
      final result = await widget.updateService.downloadAndInstall(
        widget.updateInfo,
        onProgress: (progress, received, total) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );

      if (!mounted) return;
      if (result.type.name != 'done') {
        setState(() {
          _downloading = false;
          _error = result.message.isNotEmpty
              ? result.message
              : 'No se pudo abrir el instalador.';
        });
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = 'Error al descargar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.updateInfo;
    final sizeText = info.apkSizeBytes > 0
        ? '${_formatMb(info.apkSizeBytes)} MB'
        : 'APK';

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.system_update_rounded, color: Color(0xFF3B82F6)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Actualización ${info.tagName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Versión actual: v${info.currentVersion}  →  Nueva: v${info.latestVersion} ($sizeText)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (info.releaseNotes.isNotEmpty && !_downloading) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Text(
                  info.releaseNotes,
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ),
            ),
          ],
          if (_downloading) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: _totalBytes > 0 ? _progress : null,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 8),
            Text(
              _totalBytes > 0
                  ? '${(_progress * 100).toStringAsFixed(0)}%  (${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)} MB)'
                  : 'Descargando... ${_formatMb(_receivedBytes)} MB',
              style: const TextStyle(fontSize: 12),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
            ),
          ],
        ],
      ),
      actions: [
        if (!_downloading)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Más tarde'),
          ),
        FilledButton.icon(
          onPressed: _downloading ? null : _startUpdate,
          icon: Icon(
            _error != null
                ? Icons.refresh_rounded
                : Icons.download_rounded,
            size: 18,
          ),
          label: Text(
            _downloading
                ? 'Descargando...'
                : (_error != null ? 'Reintentar' : 'Actualizar ahora'),
          ),
        ),
      ],
    );
  }
}
