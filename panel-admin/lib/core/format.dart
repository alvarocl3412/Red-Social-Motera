import 'package:intl/intl.dart';

final _int = NumberFormat.decimalPattern('es_ES');
final _eur = NumberFormat.currency(locale: 'es_ES', symbol: '€');
final _eurSmall = NumberFormat.currency(
  locale: 'es_ES',
  symbol: '€',
  decimalDigits: 2,
);

String fmtInt(num n) => _int.format(n);
String fmtEur(double v) => v.abs() < 100 ? _eurSmall.format(v) : _eur.format(v);
String fmtDec(double v, [int digits = 2]) =>
    NumberFormat.decimalPatternDigits(locale: 'es_ES', decimalDigits: digits)
        .format(v);

String fmtDay(DateTime d) => DateFormat('d MMM', 'es_ES').format(d);
String fmtDayLong(DateTime d) => DateFormat('d MMM y', 'es_ES').format(d);
String fmtMonth(DateTime d) => DateFormat('MMM y', 'es_ES').format(d);
String fmtTime(DateTime d) => DateFormat('HH:mm:ss').format(d);
String fmtDateTime(DateTime d) => DateFormat('d MMM y, HH:mm', 'es_ES').format(d);

/// «hace 3 min», para la hora de la última actualización.
String ago(DateTime t) {
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 10) return 'ahora mismo';
  if (s < 60) return 'hace $s s';
  if (s < 3600) return 'hace ${s ~/ 60} min';
  return 'a las ${DateFormat('HH:mm').format(t)}';
}
