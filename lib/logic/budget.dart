import '../models/account.dart';
import '../models/budget.dart';
import '../models/category.dart';
import 'bills.dart';
import 'categorize.dart';
import 'income.dart';
import 'monthly.dart';
import 'summary.dart';

enum BudgetLevel { ok, near, over }

/// Share of a budget that counts as "almost used up".
const nearFraction = 0.8;

BudgetLevel budgetLevel(int spentCents, int availableCents) {
  if (spentCents <= 0) return BudgetLevel.ok;
  if (availableCents <= 0 || spentCents >= availableCents) return BudgetLevel.over;
  if (spentCents >= availableCents * nearFraction) return BudgetLevel.near;
  return BudgetLevel.ok;
}

/// How a budget stands this month.
class BudgetStatus {
  const BudgetStatus({required this.budget, required this.spentCents, required this.carryCents});

  final Budget budget;

  /// So far this month (refunds subtracted).
  final int spentCents;

  /// Carried in from earlier months: + unspent, − overspent. 0 without
  /// rollover.
  final int carryCents;

  String get categoryId => budget.categoryId;
  int get availableCents => budget.limitCents + carryCents;
  int get leftCents => availableCents - spentCents;
  double get fraction => availableCents <= 0 ? (spentCents > 0 ? 1 : 0) : spentCents / availableCents;
  BudgetLevel get level => budgetLevel(spentCents, availableCents);
}

/// What has carried over into [month] for [b].
int carryInto(Budget b, MonthlyReport r, Month month) {
  if (!b.rollover) return 0;
  final since = b.since ?? month;
  var carry = b.carryInCents;
  for (var m = since; m.compareTo(month) < 0; m = m.plus(1)) {
    carry += b.limitCents - r.inMonth(b.categoryId, m);
  }
  return carry;
}

BudgetStatus budgetStatus(Budget b, MonthlyReport r) =>
    BudgetStatus(budget: b, spentCents: r.inMonth(b.categoryId, r.thisMonth), carryCents: carryInto(b, r, r.thisMonth));

/// The budget to save after the person edits [old] (null for a new one):
/// what carried over so far is kept, and the new limit counts from this
/// month on.
Budget updatedBudget({
  required Budget? old,
  required String categoryId,
  required int limitCents,
  required bool rollover,
  required MonthlyReport report,
}) {
  final carry = old != null && old.rollover && rollover ? carryInto(old, report, report.thisMonth) : 0;
  return Budget(
    categoryId: categoryId,
    limitCents: limitCents,
    rollover: rollover,
    since: report.thisMonth,
    carryInCents: carry,
  );
}

/// A starting limit from what the person usually spends: the monthly
/// average (or last month), rounded up to the next $10.
int suggestedLimit(CategoryStats s) {
  final base = s.averageCents ?? s.lastMonthCents;
  if (base <= 0) return 0;
  return ((base + 999) ~/ 1000) * 1000;
}

/// Every-dollar mode: expected income this month minus what's budgeted.
class Assignment {
  const Assignment({required this.incomeCents, required this.assignedCents, required this.incomeIsExpected});

  final int incomeCents;
  final int assignedCents;

  /// True when [incomeCents] is the expected monthly income; false when
  /// it's what came in so far (no schedule found, or more came in).
  final bool incomeIsExpected;

  int get toAssignCents => incomeCents - assignedCents;

  factory Assignment.of(List<Budget> budgets, IncomePlan plan, MonthlyReport r) {
    final expected = plan.monthlyCents;
    final actual = r.incomeIn(r.thisMonth);
    return Assignment(
      incomeCents: actual > expected ? actual : expected,
      assignedCents: budgets.fold(0, (sum, b) => sum + b.limitCents),
      incomeIsExpected: expected >= actual,
    );
  }
}

/// How much can be spent before the next paycheck without shorting bills
/// or essentials.
class SafeToSpend {
  const SafeToSpend({
    required this.cashCents,
    required this.bills,
    required this.essentialsLeftCents,
    this.recurring = const [],
    required this.until,
    required this.untilPayday,
    required this.today,
  });

  /// In checking accounts.
  final int cashCents;

  /// Card and loan minimums due before [until].
  final List<DueItem> bills;

  /// Unspent money in budgets for essentials this month.
  final int essentialsLeftCents;

  /// Bills and subscriptions charged to checking before [until], in
  /// categories without a budget (a budget's leftover already covers them).
  final List<({DateTime date, Bill bill})> recurring;
  int get recurringCents => recurring.fold(0, (s, r) => s + r.bill.amountCents);

  /// The next payday, or the start of next month without one.
  final DateTime until;
  final bool untilPayday;
  final DateTime today;

  int get billsCents => bills.fold(0, (sum, d) => sum + (d.account.minPaymentCents ?? 0));
  int get safeCents => cashCents - billsCents - recurringCents - essentialsLeftCents;
  int get days {
    final d = daysUntil(until, today);
    return d < 1 ? 1 : d;
  }

  /// Per day until [until]; 0 when nothing is safe to spend.
  int get perDayCents => safeCents <= 0 ? 0 : safeCents ~/ days;

  factory SafeToSpend.of({
    required List<Account> accounts,
    required List<BudgetStatus> budgets,
    required Categorizer cz,
    required IncomePlan plan,
    required DateTime today,
    BillPlan? recurringBills,
  }) {
    final t = DateTime(today.year, today.month, today.day);
    final payday = plan.nextPaycheck?.nextPay;
    final until = payday ?? DateTime(t.year, t.month + 1);
    final active = accounts.where((a) => !a.archived).toList();
    final cash = active.where((a) => a.type == AccountType.checking).fold(0, (sum, a) => sum + a.balanceCents);
    final bills = Summary.of(active, t).upcoming.where((d) => d.date.isBefore(until)).toList();
    var essentials = 0;
    for (final s in budgets) {
      if (cz.groupOf(s.categoryId) == CategoryGroup.essentials && s.leftCents > 0) essentials += s.leftCents;
    }
    final checking = {
      for (final a in active)
        if (a.type == AccountType.checking) a.id,
    };
    final budgeted = {for (final s in budgets) s.categoryId};
    final recurring = <({DateTime date, Bill bill})>[
      for (final r
          in recurringBills?.dueBetween(t.subtract(const Duration(days: 3)), until) ??
              const <({DateTime date, Bill bill})>[])
        if (r.date.isBefore(until) &&
            !budgeted.contains(r.bill.categoryId) &&
            !r.bill.looksCanceled &&
            (r.bill.manual || checking.contains(r.bill.accountId)))
          r,
    ];
    return SafeToSpend(
      cashCents: cash,
      bills: bills,
      essentialsLeftCents: essentials,
      recurring: recurring,
      until: until,
      untilPayday: payday != null,
      today: t,
    );
  }
}
