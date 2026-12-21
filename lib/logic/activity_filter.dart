import '../models/transaction.dart';
import 'categorize.dart';

/// Which slice of time the Activity feed shows.
enum Period {
  days30('Last 30 days'),
  thisMonth('This month'),
  lastMonth('Last month'),
  months3('Last 3 months'),
  months12('Last 12 months'),
  all('All time');

  const Period(this.label);
  final String label;

  /// First day included (null = no limit) and the day after the last.
  (DateTime?, DateTime?) range(DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    final tomorrow = DateTime(t.year, t.month, t.day + 1);
    return switch (this) {
      Period.days30 => (DateTime(t.year, t.month, t.day - 29), tomorrow),
      Period.thisMonth => (DateTime(t.year, t.month), tomorrow),
      Period.lastMonth => (DateTime(t.year, t.month - 1), DateTime(t.year, t.month)),
      Period.months3 => (DateTime(t.year, t.month - 3, t.day + 1), tomorrow),
      Period.months12 => (DateTime(t.year - 1, t.month, t.day + 1), tomorrow),
      Period.all => (null, null),
    };
  }
}

enum MoneyFlow {
  all('Everything'),
  spending('Spending'),
  income('Income'),
  notCounted('Transfers & payments');

  const MoneyFlow(this.label);
  final String label;
}

class ActivityFilter {
  const ActivityFilter({
    this.query = '',
    this.accountIds = const {},
    this.period = Period.days30,
    this.flow = MoneyFlow.all,
    this.categoryIds = const {},
  });

  final String query;

  /// Empty = every account.
  final Set<String> accountIds;
  final Period period;
  final MoneyFlow flow;

  /// Empty = every category.
  final Set<String> categoryIds;

  ActivityFilter copyWith({
    String? query,
    Set<String>? accountIds,
    Period? period,
    MoneyFlow? flow,
    Set<String>? categoryIds,
  }) => ActivityFilter(
    query: query ?? this.query,
    accountIds: accountIds ?? this.accountIds,
    period: period ?? this.period,
    flow: flow ?? this.flow,
    categoryIds: categoryIds ?? this.categoryIds,
  );

  /// [accountName] lets a search match the account, e.g. "freedom". With
  /// [cz], the person's names and categories are used; without it, money
  /// in/out goes by sign alone.
  List<Txn> apply(
    List<Txn> all,
    DateTime today, {
    String Function(String accountId)? accountName,
    Categorizer? cz,
  }) {
    final (from, to) = period.range(today);
    final q = query.trim().toLowerCase();
    return [
      for (final t in all)
        if ((from == null || !t.date.isBefore(from)) &&
            (to == null || t.date.isBefore(to)) &&
            (accountIds.isEmpty || accountIds.contains(t.accountId)) &&
            _flowOk(t, cz) &&
            (categoryIds.isEmpty || cz == null || cz.of(t).splits.any((s) => categoryIds.contains(s.categoryId))) &&
            (q.isEmpty || _matches(t, q, accountName, cz)))
          t,
    ];
  }

  bool _flowOk(Txn t, Categorizer? cz) {
    if (flow == MoneyFlow.all) return true;
    if (cz == null) {
      return switch (flow) {
        MoneyFlow.spending => t.isOutflow,
        MoneyFlow.income => !t.isOutflow,
        _ => false,
      };
    }
    final ids = cz.of(t).splits.map((s) => s.categoryId);
    return switch (flow) {
      MoneyFlow.spending => ids.any(cz.isSpending),
      MoneyFlow.income => ids.any(cz.isIncome),
      _ => ids.any(cz.isNotCounted),
    };
  }

  static bool _matches(Txn t, String q, String Function(String)? accountName, Categorizer? cz) {
    if (t.name.toLowerCase().contains(q) ||
        (t.merchantName?.toLowerCase().contains(q) ?? false) ||
        (t.categoryLabel?.toLowerCase().contains(q) ?? false) ||
        (accountName?.call(t.accountId).toLowerCase().contains(q) ?? false) ||
        _amountMatches(t.amountCents, q)) {
      return true;
    }
    if (cz == null) return false;
    final ct = cz.of(t);
    return ct.title.toLowerCase().contains(q) ||
        ct.splits.any((s) => cz.category(s.categoryId)?.name.toLowerCase().contains(q) ?? false);
  }

  /// "12.5" or "$12.50" finds $12.50 either way.
  static bool _amountMatches(int cents, String q) {
    final digits = q.replaceAll(RegExp(r'[\$,\s]'), '');
    final v = double.tryParse(digits);
    if (v == null) return false;
    return (v * 100).round() == cents.abs();
  }
}

/// Money out and money in across [txns].
(int out, int inflow) totals(Iterable<Txn> txns) {
  var out = 0, inflow = 0;
  for (final t in txns) {
    if (t.isOutflow) {
      out += t.amountCents;
    } else {
      inflow -= t.amountCents;
    }
  }
  return (out, inflow);
}
