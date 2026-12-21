import '../models/account.dart';
import '../models/transaction.dart';
import 'categorize.dart';
import 'monthly.dart';

final _number = RegExp(r'^-?\d+(\.\d+)?$');

/// One CSV cell: quoted when it holds a comma, quote or line break. Text
/// that a spreadsheet would run as a formula gets a leading apostrophe
/// (plain numbers like "-12.50" stay as they are).
String csvCell(Object? v) {
  var s = v?.toString() ?? '';
  if (s.isNotEmpty && '=+-@'.contains(s[0]) && !_number.hasMatch(s)) s = "'$s";
  if (s.contains(RegExp('[",\r\n]'))) s = '"${s.replaceAll('"', '""')}"';
  return s;
}

String _row(List<Object?> cells) => cells.map(csvCell).join(',');

/// Cents as plain dollars, e.g. -12.5 → "-12.50".
String csvDollars(int cents) {
  final sign = cents < 0 ? '-' : '';
  final a = cents.abs();
  return '$sign${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
}

/// Transactions dated [from] through [to] (inclusive), newest first, one row
/// per split. Amounts are signed like a bank statement: money in positive,
/// money out negative.
String transactionsCsv({
  required Iterable<Txn> txns,
  required Categorizer cz,
  required Map<String, Account> accounts,
  DateTime? from,
  DateTime? to,
}) {
  final list = [
    for (final t in txns)
      if ((from == null || !t.date.isBefore(from)) && (to == null || !t.date.isAfter(to))) t,
  ]..sort((a, b) => b.date.compareTo(a.date));
  final lines = [
    _row(['Date', 'Description', 'Bank description', 'Amount', 'Category', 'Group', 'Account', 'Pending']),
  ];
  for (final t in list) {
    final ct = cz.of(t);
    for (final s in ct.splits) {
      final cat = cz.category(s.categoryId);
      lines.add(
        _row([
          dayKey(t.date),
          ct.title,
          t.name,
          csvDollars(-s.amountCents),
          cat?.name ?? s.categoryId,
          cz.groupOf(s.categoryId).label,
          accounts[t.accountId]?.displayName ?? '',
          t.pending ? 'yes' : '',
        ]),
      );
    }
  }
  return '${lines.join('\r\n')}\r\n';
}

/// Income and spending per category for [months] (oldest first), with
/// totals: one row per category, one column per month.
String monthlyCsv({required MonthlyReport report, required Categorizer cz, required List<Month> months}) {
  final lines = [
    _row(['Category', 'Group', for (final m in months) m.toString()]),
  ];
  final ids = report.categoryIds.toList()
    ..sort((a, b) {
      final ga = cz.groupOf(a).index, gb = cz.groupOf(b).index;
      if (ga != gb) return ga.compareTo(gb);
      return (cz.category(a)?.name ?? a).compareTo(cz.category(b)?.name ?? b);
    });
  for (final id in ids) {
    final values = [for (final m in months) report.inMonth(id, m)];
    if (values.every((v) => v == 0)) continue;
    lines.add(_row([cz.category(id)?.name ?? id, cz.groupOf(id).label, for (final v in values) csvDollars(v)]));
  }
  lines.add(_row(['Total income', '', for (final m in months) csvDollars(report.incomeIn(m))]));
  lines.add(_row(['Total spending', '', for (final m in months) csvDollars(report.spentIn(m))]));
  return '${lines.join('\r\n')}\r\n';
}
