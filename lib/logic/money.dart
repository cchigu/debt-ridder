import 'package:intl/intl.dart';

/// All money in the app is whole cents (int), so sums never drift the way
/// doubles do. Plaid sends dollars as doubles; convert at the edge.

final _withCents = NumberFormat.simpleCurrency(locale: 'en_US');
final _noCents = NumberFormat.simpleCurrency(locale: 'en_US', decimalDigits: 0);

/// $1,234.56, or $1,235 with [showCents] false. Negative amounts get a minus
/// sign.
String formatCents(int cents, {bool showCents = true}) {
  final f = showCents ? _withCents : _noCents;
  return f.format(cents / 100);
}

/// Dollars as typed by a person ("1,234.5", "$80", "-12.30") to cents.
/// Null if it isn't a number or has more than two decimal places.
int? parseCents(String input) {
  var s = input.trim().replaceAll(',', '').replaceAll(r'$', '').replaceAll(' ', '');
  if (s.isEmpty) return null;
  var negative = false;
  if (s.startsWith('-')) {
    negative = true;
    s = s.substring(1);
  }
  final match = RegExp(r'^(\d*)(?:\.(\d{0,2}))?$').firstMatch(s);
  if (match == null) return null;
  final whole = match.group(1)!;
  final frac = match.group(2) ?? '';
  if (whole.isEmpty && frac.isEmpty) return null;
  final cents = int.parse(whole.isEmpty ? '0' : whole) * 100 + int.parse(frac.padRight(2, '0'));
  return negative ? -cents : cents;
}

/// Plaid-style dollars (double) to cents, rounded to the nearest cent.
int dollarsToCents(num dollars) => (dollars * 100).round();

/// Cents to the text an amount field starts with: "1234.50", "" for null.
String centsToInput(int? cents) {
  if (cents == null) return '';
  final negative = cents < 0;
  final abs = cents.abs();
  final text = '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  return negative ? '-$text' : text;
}

/// An APR as typed ("24.99", "24.99%") to a percent. Null if not 0–100.
double? parseApr(String input) {
  final s = input.trim().replaceAll('%', '').trim();
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  if (v == null || v < 0 || v > 100) return null;
  return v;
}

/// 24.99 → "24.99%", 0 → "0%", 7.5 → "7.5%".
String formatApr(double apr) {
  var s = apr.toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return '$s%';
}
