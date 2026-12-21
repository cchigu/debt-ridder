import '../models/budget.dart';
import '../models/category.dart';
import 'bills.dart';
import 'budget.dart';
import 'categorize.dart';
import 'debt_plan.dart';
import 'monthly.dart';
import 'net_worth.dart';

/// A category this month against its usual month.
class CategoryChange {
  const CategoryChange(this.categoryId, this.cents, this.averageCents);

  final String categoryId;
  final int cents;
  final int averageCents;

  int get diffCents => cents - averageCents;
}

/// How one budget went in a month.
class BudgetResult {
  const BudgetResult(this.categoryId, this.spentCents, this.availableCents);

  final String categoryId;
  final int spentCents;

  /// The limit plus what carried in.
  final int availableCents;

  bool get kept => spentCents <= availableCents;
}

/// Smallest change worth calling out.
const notableChangeCents = 2000;

/// One month looked back on: money in and out against the usual month,
/// where it went, budgets, debt, net worth and new bills.
class MonthlyReview {
  const MonthlyReview({
    required this.month,
    required this.partial,
    required this.incomeCents,
    required this.spentCents,
    required this.averageIncomeCents,
    required this.averageSpentCents,
    required this.monthsAveraged,
    required this.topCategories,
    required this.ups,
    required this.downs,
    required this.budgets,
    required this.interestCents,
    required this.owedChangeCents,
    required this.netWorthChangeCents,
    required this.newBills,
    required this.priceIncreases,
  });

  final Month month;

  /// The month isn't over yet.
  final bool partial;
  final int incomeCents;
  final int spentCents;

  /// Over up to 6 whole months before [month]; null without any.
  final int? averageIncomeCents;
  final int? averageSpentCents;
  final int monthsAveraged;

  /// Spending categories, biggest first.
  final List<(String, int)> topCategories;

  /// Biggest rises and falls against the usual month (at least
  /// [notableChangeCents]), up to 3 each.
  final List<CategoryChange> ups;
  final List<CategoryChange> downs;
  final List<BudgetResult> budgets;

  /// Interest and fees charged.
  final int interestCents;

  /// Change in what's owed on cards and loans over the month (negative =
  /// paid down); null without the month before.
  final int? owedChangeCents;
  final int? netWorthChangeCents;

  /// Recurring charges that started this month.
  final List<Bill> newBills;
  final List<Bill> priceIncreases;

  int get leftCents => incomeCents - spentCents;

  /// Share of income not spent; null without income.
  double? get savingsRate => incomeCents <= 0 ? null : leftCents / incomeCents;
  bool get isEmpty => incomeCents == 0 && spentCents == 0;
  int get budgetsKept => budgets.where((b) => b.kept).length;

  factory MonthlyReview.of({
    required MonthlyReport report,
    required Categorizer cz,
    required Month month,
    Map<String, Budget> budgets = const {},
    NetWorthHistory? history,
    BillPlan? bills,
  }) {
    final before = <Month>[];
    final first = report.firstFullMonth;
    for (var m = month.plus(-1); before.length < 6 && first != null && m.compareTo(first) >= 0; m = m.plus(-1)) {
      before.add(m);
    }
    int? avg(int Function(Month) f) =>
        before.isEmpty ? null : (before.fold(0, (s, m) => s + f(m)) / before.length).round();

    final spending = [
      for (final id in report.categoryIds)
        if (cz.isSpending(id)) id,
    ];
    final top = [
      for (final id in spending)
        if (report.inMonth(id, month) > 0) (id, report.inMonth(id, month)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    final changes = <CategoryChange>[];
    if (before.isNotEmpty) {
      for (final id in spending) {
        final a = avg((m) => report.inMonth(id, m))!;
        final c = CategoryChange(id, report.inMonth(id, month), a);
        if (c.diffCents.abs() >= notableChangeCents) changes.add(c);
      }
    }
    final ups = changes.where((c) => c.diffCents > 0).toList()..sort((a, b) => b.diffCents.compareTo(a.diffCents));
    final downs = changes.where((c) => c.diffCents < 0).toList()..sort((a, b) => a.diffCents.compareTo(b.diffCents));

    final results = <BudgetResult>[
      for (final b in budgets.values)
        if (cz.category(b.categoryId) != null && (b.since == null || b.since!.compareTo(month) <= 0))
          BudgetResult(b.categoryId, report.inMonth(b.categoryId, month), b.limitCents + carryInto(b, report, month)),
    ]..sort((a, b) => (a.kept ? 1 : 0).compareTo(b.kept ? 1 : 0));

    int? owed, worth;
    if (history != null) {
      final i = history.points.indexWhere((p) => p.month == month);
      if (i > 0) {
        final now = history.points[i].snapshot, prev = history.points[i - 1].snapshot;
        owed = now.owedCents - prev.owedCents;
        worth = now.netCents - prev.netCents;
      }
    }

    bool inMonth(DateTime d) => Month.of(d) == month;
    final newBills = [
      for (final b in bills?.active ?? const <Bill>[])
        if (!b.manual && b.charges.isNotEmpty && inMonth(b.charges.last.date)) b,
    ];
    final increases = [
      for (final b in bills?.active ?? const <Bill>[])
        if (b.priceChange != null && b.priceChange!.isIncrease && inMonth(b.priceChange!.date)) b,
    ];

    return MonthlyReview(
      month: month,
      partial: month == report.thisMonth,
      incomeCents: report.incomeIn(month),
      spentCents: report.spentIn(month),
      averageIncomeCents: avg(report.incomeIn),
      averageSpentCents: avg(report.spentIn),
      monthsAveraged: before.length,
      topCategories: top,
      ups: ups.take(3).toList(),
      downs: downs.take(3).toList(),
      budgets: results,
      interestCents: report.inMonth(interestFeesId, month),
      owedChangeCents: owed,
      netWorthChangeCents: worth,
      newBills: newBills,
      priceIncreases: increases,
    );
  }
}

/// One band of the income-to-spending chart.
class FlowPart {
  const FlowPart(this.label, this.cents, {this.color, this.kind = FlowPartKind.spending});

  final String label;
  final int cents;

  /// ARGB, from the category, if any.
  final int? color;
  final FlowPartKind kind;
}

enum FlowPartKind { income, shortfall, spending, debt, saved }

/// Where a month's money came from and where it went. Both sides add up
/// to [totalCents].
class MoneyFlow {
  const MoneyFlow(this.sources, this.uses);

  final List<FlowPart> sources;
  final List<FlowPart> uses;

  int get totalCents => sources.fold(0, (s, p) => s + p.cents);
  bool get isEmpty => totalCents <= 0;
}

/// Income by category on the left; spending by group, debt paid down and
/// what was left over on the right. When more went out than came in, the
/// difference shows on the left as coming from savings or new debt.
MoneyFlow moneyFlow(MonthlyReport report, Categorizer cz, Month month, {int? owedChangeCents}) {
  final sources = <FlowPart>[];
  final byGroup = <CategoryGroup, int>{};
  var interest = 0;
  for (final id in report.categoryIds) {
    final c = report.inMonth(id, month);
    if (c <= 0) continue;
    if (cz.isIncome(id)) {
      sources.add(
        FlowPart(cz.category(id)?.name ?? 'Income', c, color: cz.category(id)?.color, kind: FlowPartKind.income),
      );
    } else if (id == interestFeesId) {
      interest += c;
    } else if (cz.isSpending(id)) {
      final g = cz.groupOf(id);
      byGroup[g] = (byGroup[g] ?? 0) + c;
    }
  }
  sources.sort((a, b) => b.cents.compareTo(a.cents));
  final uses = <FlowPart>[
    for (final g in [CategoryGroup.essentials, CategoryGroup.lifestyle, CategoryGroup.other])
      if ((byGroup[g] ?? 0) > 0) FlowPart(g == CategoryGroup.other ? 'Other spending' : g.label, byGroup[g]!),
    if (interest > 0) FlowPart('Interest & fees', interest),
    if ((owedChangeCents ?? 0) < 0) FlowPart('Paid down debt', -owedChangeCents!, kind: FlowPartKind.debt),
  ];
  final income = sources.fold(0, (s, p) => s + p.cents);
  final out = uses.fold(0, (s, p) => s + p.cents);
  if (income > out) {
    uses.add(FlowPart('Left over', income - out, kind: FlowPartKind.saved));
  } else if (out > income) {
    sources.add(FlowPart('From savings or new debt', out - income, kind: FlowPartKind.shortfall));
  }
  return MoneyFlow(sources, uses);
}

/// Income and spending for one month of the trend chart.
class MonthTotals {
  const MonthTotals(this.month, this.incomeCents, this.spentCents);

  final Month month;
  final int incomeCents;
  final int spentCents;
}

/// The last [count] months, oldest first (this month last, so far).
List<MonthTotals> monthTotals(MonthlyReport report, int count) => [
  for (final m in report.recentMonths(count)) MonthTotals(m, report.incomeIn(m), report.spentIn(m)),
];

/// One spending category over the last few whole months.
class CategoryTrend {
  const CategoryTrend(this.categoryId, this.months, this.averageCents, this.thisMonthCents);

  final String categoryId;

  /// Oldest first.
  final List<int> months;
  final int averageCents;
  final int thisMonthCents;

  /// Last whole month against the average before it (0.25 = 25% more);
  /// null when there's nothing to compare.
  double? get lastVsAverage {
    if (months.length < 2) return null;
    final before = months.sublist(0, months.length - 1);
    final a = before.fold(0, (s, c) => s + c) / before.length;
    return a <= 0 ? null : (months.last - a) / a;
  }
}

/// Spending categories over up to [count] whole months, biggest average
/// first.
List<CategoryTrend> categoryTrends(MonthlyReport report, Categorizer cz, {int count = 6}) {
  final months = report.fullMonths(max: count).reversed.toList();
  final out = <CategoryTrend>[];
  for (final id in report.categoryIds) {
    if (!cz.isSpending(id)) continue;
    final values = [for (final m in months) report.inMonth(id, m)];
    final now = report.inMonth(id, report.thisMonth);
    if (values.every((v) => v <= 0) && now <= 0) continue;
    final avg = values.isEmpty ? 0 : (values.fold(0, (s, v) => s + v) / values.length).round();
    out.add(CategoryTrend(id, values, avg, now));
  }
  out.sort((a, b) => b.averageCents.compareTo(a.averageCents));
  return out;
}

/// How long until the debt is gone, and how much is paid off so far.
class DebtCountdown {
  const DebtCountdown({
    required this.owedCents,
    required this.debtFree,
    required this.monthsLeft,
    required this.peakOwedCents,
  });

  final int owedCents;

  /// The month of the last payment; null when the plan never finishes.
  final Month? debtFree;

  /// Months from this one to [debtFree], counting both.
  final int? monthsLeft;

  /// The most owed in the history the app has.
  final int peakOwedCents;

  /// Share of the peak paid off (0–1); null when nothing's been paid down.
  double? get paidShare =>
      peakOwedCents <= 0 || owedCents >= peakOwedCents ? null : (peakOwedCents - owedCents) / peakOwedCents;
  bool get noDebt => owedCents <= 0;

  /// "2 years, 3 months", "5 months", "this month".
  String get timeLeft => monthsLeftText(monthsLeft);

  factory DebtCountdown.of(DebtPlan plan, NetWorthHistory history, DateTime today) {
    final owed = history.now.snapshot.owedCents;
    var peak = owed;
    for (final p in history.points) {
      if (p.snapshot.owedCents > peak) peak = p.snapshot.owedCents;
    }
    final free = plan.isEmpty ? null : plan.plan.debtFree;
    return DebtCountdown(
      owedCents: owed,
      debtFree: free,
      monthsLeft: free == null ? null : Month.of(today).monthsUntil(free) + 1,
      peakOwedCents: peak,
    );
  }
}

/// 27 → "2 years, 3 months"; 1 → "this month"; null → "not yet on track".
String monthsLeftText(int? months) {
  if (months == null) return 'not yet on track';
  if (months <= 1) return 'this month';
  final y = months ~/ 12, m = months % 12;
  String unit(int n, String w) => '$n $w${n == 1 ? '' : 's'}';
  return [if (y > 0) unit(y, 'year'), if (m > 0) unit(m, 'month')].join(', ');
}
