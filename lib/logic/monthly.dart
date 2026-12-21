import '../models/transaction.dart';
import 'categorize.dart';

/// A calendar month.
class Month implements Comparable<Month> {
  Month(int year, int month) : this._(DateTime(year, month));
  Month._(DateTime d) : year = d.year, month = d.month;

  factory Month.of(DateTime d) => Month(d.year, d.month);

  final int year;
  final int month;

  Month plus(int months) => Month(year, month + months);
  DateTime get start => DateTime(year, month);
  DateTime get end => DateTime(year, month + 1);
  int get daysInMonth => DateTime(year, month + 1, 0).day;

  int monthsUntil(Month other) => (other.year - year) * 12 + other.month - month;

  @override
  int compareTo(Month other) => year != other.year ? year.compareTo(other.year) : month.compareTo(other.month);

  @override
  bool operator ==(Object other) => other is Month && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}';
}

/// How much went where, month by month.
///
/// Amounts are positive for spending (purchases minus refunds) and positive
/// for income (money in), unlike Plaid's sign.
class MonthlyReport {
  MonthlyReport._(this.thisMonth, this.firstMonth, this.firstFullMonth, this._byCategory, this._income, this._spent);

  /// Builds the report from every transaction, as of [today].
  factory MonthlyReport.of(Categorizer cz, Iterable<Txn> txns, DateTime today) {
    final byCategory = <String, Map<Month, int>>{};
    final income = <Month, int>{};
    final spent = <Month, int>{};
    DateTime? earliest;
    for (final t in txns) {
      if (earliest == null || t.date.isBefore(earliest)) earliest = t.date;
      final m = Month.of(t.date);
      for (final s in cz.of(t).splits) {
        if (cz.isSpending(s.categoryId)) {
          final map = byCategory.putIfAbsent(s.categoryId, () => {});
          map[m] = (map[m] ?? 0) + s.amountCents;
          spent[m] = (spent[m] ?? 0) + s.amountCents;
        } else if (cz.isIncome(s.categoryId)) {
          final map = byCategory.putIfAbsent(s.categoryId, () => {});
          map[m] = (map[m] ?? 0) - s.amountCents;
          income[m] = (income[m] ?? 0) - s.amountCents;
        } else {
          // Savings, payments, transfers: net money out, so a savings
          // budget can be tracked. Not part of spending or income.
          final map = byCategory.putIfAbsent(s.categoryId, () => {});
          map[m] = (map[m] ?? 0) + s.amountCents;
        }
      }
    }
    final thisMonth = Month.of(today);
    // The first month with history is usually only partly covered (the bank
    // sends 24 months back from the day of linking), so it's left out of
    // averages unless it starts in the first few days.
    Month? first, firstFull;
    if (earliest != null) {
      first = Month.of(earliest);
      firstFull = earliest.day <= 3 ? first : first.plus(1);
    }
    return MonthlyReport._(thisMonth, first, firstFull, byCategory, income, spent);
  }

  final Month thisMonth;

  /// The month of the oldest transaction; null with no history.
  final Month? firstMonth;

  /// The first month the transactions fully cover; null with no history.
  final Month? firstFullMonth;
  final Map<String, Map<Month, int>> _byCategory;
  final Map<Month, int> _income;
  final Map<Month, int> _spent;

  Month get lastMonth => thisMonth.plus(-1);

  /// Categories with any money in or out (spending, income, and the
  /// uncounted ones like savings).
  Iterable<String> get categoryIds => _byCategory.keys;

  int inMonth(String categoryId, Month m) => _byCategory[categoryId]?[m] ?? 0;
  int spentIn(Month m) => _spent[m] ?? 0;
  int incomeIn(Month m) => _income[m] ?? 0;

  /// Up to [max] whole months before this one that the history covers,
  /// newest first.
  List<Month> fullMonths({int max = 12}) {
    final first = firstFullMonth;
    if (first == null) return const [];
    final out = <Month>[];
    for (var m = lastMonth; out.length < max && m.compareTo(first) >= 0; m = m.plus(-1)) {
      out.add(m);
    }
    return out;
  }

  CategoryStats stats(String categoryId) {
    final full = fullMonths();
    final last3 = full.take(3).fold(0, (sum, m) => sum + inMonth(categoryId, m));
    final total = full.fold(0, (sum, m) => sum + inMonth(categoryId, m));
    return CategoryStats(
      thisMonthCents: inMonth(categoryId, thisMonth),
      lastMonthCents: inMonth(categoryId, lastMonth),
      last3MonthsCents: last3,
      monthsInLast3: full.length < 3 ? full.length : 3,
      averageCents: full.isEmpty ? null : (total / full.length).round(),
      monthsAveraged: full.length,
    );
  }

  /// Up to [count] months ending with this one, oldest first, not going
  /// back past the oldest transaction.
  List<Month> recentMonths(int count) => [
    for (var i = count - 1; i >= 0; i--)
      if (firstMonth == null || thisMonth.plus(-i).compareTo(firstMonth!) >= 0) thisMonth.plus(-i),
  ];
}

class CategoryStats {
  const CategoryStats({
    required this.thisMonthCents,
    required this.lastMonthCents,
    required this.last3MonthsCents,
    required this.monthsInLast3,
    required this.averageCents,
    required this.monthsAveraged,
  });

  /// So far this month.
  final int thisMonthCents;
  final int lastMonthCents;

  /// Total over the 3 whole months before this one.
  final int last3MonthsCents;

  /// How many whole months [last3MonthsCents] covers (fewer with little
  /// history).
  final int monthsInLast3;

  /// Per whole month, over up to the last 12; null with no whole month yet.
  final int? averageCents;
  final int monthsAveraged;
}
