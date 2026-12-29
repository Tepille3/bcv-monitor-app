const Map<String, String> mesesLargo = {
  '01': 'enero',
  '02': 'febrero',
  '03': 'marzo',
  '04': 'abril',
  '05': 'mayo',
  '06': 'junio',
  '07': 'julio',
  '08': 'agosto',
  '09': 'septiembre',
  '10': 'octubre',
  '11': 'noviembre',
  '12': 'diciembre',
};

const Map<String, String> mesesNombreAMes = {
  'enero': '01',
  'febrero': '02',
  'marzo': '03',
  'abril': '04',
  'mayo': '05',
  'junio': '06',
  'julio': '07',
  'agosto': '08',
  'septiembre': '09',
  'octubre': '10',
  'noviembre': '11',
  'diciembre': '12',
};

const List<String> _diasSemana = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];

/// Current date/time in Venezuela (UTC-4, no DST).
DateTime venezuelaNow() =>
    DateTime.now().toUtc().subtract(const Duration(hours: 4));

/// Date key formatted as `YYYY-MM-DD` in Venezuela time.
String venezuelaDateKey([DateTime? dt]) {
  final d = dt ?? venezuelaNow();
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// Converts `YYYY-MM-DD` to `"DD de MMMM de YYYY"`.
String formatFechaLarga(String dateKey) {
  final parts = dateKey.split('-');
  if (parts.length != 3) return dateKey;
  final mes = mesesLargo[parts[1]] ?? '';
  return '${parts[2]} de $mes de ${parts[0]}';
}

/// Converts `YYYY-MM-DD` or `"DD de mes de YYYY"` to `DD/MM/YYYY`.
String formatFechaShort(String? dateKey, String? fechaVenezuela) {
  if (fechaVenezuela != null && fechaVenezuela.contains(' de ')) {
    final parts = fechaVenezuela.split(' de ');
    if (parts.length == 3) {
      final d = parts[0].trim().padLeft(2, '0');
      final m = mesesNombreAMes[parts[1].trim().toLowerCase()] ?? '01';
      final y = parts[2].trim();
      return '$d/$m/$y';
    }
  }
  if (dateKey != null && dateKey.contains('-')) {
    final parts = dateKey.split('-');
    if (parts.length == 3) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
  }
  return fechaVenezuela ?? dateKey ?? '—';
}

/// Converts `YYYY-MM-DD` to short label like `("Lunes", "12/05")`.
({String day, String date}) formatChipDate(String dateKey) {
  final parts = dateKey.split('-');
  if (parts.length != 3) return (day: '', date: dateKey);
  final year = int.tryParse(parts[0]) ?? 2026;
  final month = int.tryParse(parts[1]) ?? 1;
  final day = int.tryParse(parts[2]) ?? 1;
  final dt = DateTime(year, month, day);
  return (day: _diasSemana[dt.weekday - 1], date: '${parts[2]}/${parts[1]}');
}

/// Parses numeric strings in Spanish (`1.010,56`) or US (`1,010.56`) format.
double? parseFlexibleNumber(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.isNaN ? null : raw.toDouble();
  final str = raw.toString();
  final cleaned = str.replaceAll(RegExp(r'[^\d.,]'), '').trim();
  if (cleaned.isEmpty) return null;

  final lastDot = cleaned.lastIndexOf('.');
  final lastComma = cleaned.lastIndexOf(',');

  String normalized = cleaned;
  if (lastComma > -1 && lastDot > -1) {
    if (lastComma > lastDot) {
      normalized = cleaned.replaceAll('.', '').replaceAll(',', '.');
    } else {
      normalized = cleaned.replaceAll(',', '');
    }
  } else if (lastComma > -1) {
    normalized = cleaned.replaceAll(',', '.');
  }

  final value = double.tryParse(normalized);
  return (value == null || value.isNaN) ? null : value;
}

/// Formats a double in Venezuelan notation (`1.234,56`).
String formatVeRate(double? val) {
  if (val == null || val.isNaN) return 'N/A';
  final fixed = val.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '$intPart,${parts[1]}';
}

/// Formats raw digit string as ATM-style cents (`1234` -> `12,34`).
String formatCentsInput(String rawDigits) {
  var digits = rawDigits.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.isEmpty) return '';
  if (digits.length > 13) digits = digits.substring(digits.length - 13);
  while (digits.length < 3) {
    digits = '0$digits';
  }
  final dec = digits.substring(digits.length - 2);
  var intPart = digits.substring(0, digits.length - 2).replaceFirst(RegExp(r'^0+'), '');
  if (intPart.isEmpty) intPart = '0';
  final formattedInt = intPart.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '$formattedInt,$dec';
}

/// Converts a formatted currency string (`1.234,56`) back to double.
double parseCentsValue(String formatted) {
  final digits = formatted.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.isEmpty) return 0;
  return (int.tryParse(digits) ?? 0) / 100.0;
}
