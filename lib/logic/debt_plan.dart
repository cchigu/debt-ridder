import '../models/account.dart';
import '../models/budget.dart';
import '../models/transaction.dart';
import 'categorize.dart';
import 'money.dart';
import 'monthly.dart';
import 'payoff.dart';
import 'summary.dart';

/// Categories that mean money moved onto a card or loan as a payment.
const _paymentCategories = {'card_payment', 'loan_payment', 'transfer'};

/// The payment cycle a debt is in on [today]: from the day after the last
/// due date through the next one. Without a due day, the calendar month.
(DateTime from, DateTime? due) currentCycle(Account a, DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  final day = a.dueDay;
  if (day == null) return (DateTime(t.year, t.month), null);
  final due = nextDueDate(day, t);
  final last = DateTime(due.year, due.month, 0).day; // days in the month before
  final prev = DateTime(due.year, due.month - 1, day > last ? last : day);
  return (DateTime(prev.year, prev.month, prev.day + 1), due);
}

/// Payments that have posted to [a] this cycle (positive cents).
int paidThisCycle(Account a, Iterable<Txn> txns, Categorizer cz, DateTime today) {
  final (from, _) = currentCycle(a, today);
  var paid = 0;
  var seen = false;
  for (final t in txns) {
    if (t.accountId != a.id || t.amountCents >= 0 || t.date.isBefore(from)) continue;
    seen = true;
    if (cz.of(t).splits.any((s) => _paymentCategories.contains(s.categoryId))) paid -= t.amountCents;
  }
  // Accounts without transactions (typed in by hand, or a loan the bank
  // only reports on): the bank's last payment.
  final lp = a.lastPaymentDate;
  if (!seen && lp != null && !lp.isBefore(from) && (a.lastPaymentCents ?? 0) > 0) paid = a.lastPaymentCents!;
  return paid;
}

/// Purchases on [a] this cycle (positive cents).
int purchasesThisCycle(Account a, Iterable<Txn> txns, Categorizer cz, DateTime today) {
  final (from, _) = currentCycle(a, today);
  var sum = 0;
  for (final t in txns) {
    if (t.accountId != a.id || t.amountCents <= 0 || t.date.isBefore(from)) continue;
    for (final s in cz.of(t).splits) {
      if (cz.isSpending(s.categoryId) && s.amountCents > 0) sum += s.amountCents;
    }
  }
  return sum;
}

/// What to pay on one card or loan this cycle.
class DebtRow {
  const DebtRow({
    required this.account,
    required this.plannedCents,
    required this.paidCents,
    required this.reason,
    required this.due,
    required this.payBy,
    required this.paidOffIn,
    required this.warnings,
  });

  final Account account;

  /// For the whole cycle, including what's already paid.
  final int plannedCents;
  final int paidCents;
  final PayReason reason;
  final DateTime? due;

  /// In credit-score mode, the statement closing date when it comes before
  /// the due date (paying by then lowers the balance reported).
  final DateTime? payBy;
  final Month? paidOffIn;
  final List<String> warnings;

  int get leftCents => plannedCents - paidCents < 0 ? 0 : plannedCents - paidCents;
  bool get done => plannedCents > 0 && paidCents >= plannedCents;
}

/// The whole debt picture: this cycle's payments, the payoff plan and the
/// other strategies to compare with.
class DebtPlan {
  const DebtPlan({
    required this.rows,
    required this.plan,
    required this.other,
    required this.minimumsOnly,
    required this.warnings,
    required this.debts,
    required this.start,
    required this.strategy,
  });

  final Strategy strategy;
  Strategy get otherStrategy => strategy == Strategy.avalanche ? Strategy.snowball : Strategy.avalanche;

  final List<DebtRow> rows;

  /// With the chosen strategy.
  final PayoffPlan plan;

  /// The same money with the other strategy.
  final PayoffPlan other;
  final PayoffPlan minimumsOnly;
  final List<String> warnings;

  /// As at the start of this cycle.
  final List<Debt> debts;
  final Month start;

  bool get isEmpty => debts.isEmpty;
  int get thisMonthCents => rows.fold(0, (s, r) => s + r.plannedCents);
  int get leftThisMonthCents => rows.fold(0, (s, r) => s + r.leftCents);

  /// Same debts and settings, with a different monthly amount (what-if).
  PayoffPlan withMonthly(int cents, UserPrefs prefs) => simulate(
    debts,
    start: start,
    monthlyCents: cents,
    strategy: prefs.debtStrategy,
    creditScore: prefs.creditScoreMode,
    windfalls: prefs.windfalls,
  );

  factory DebtPlan.of({
    required List<Account> accounts,
    required Iterable<Txn> txns,
    required Categorizer cz,
    required UserPrefs prefs,
    required DateTime today,
  }) {
    final t = DateTime(today.year, today.month, today.day);
    final open = accounts.where((a) => a.isDebt && !a.archived && a.balanceCents > 0).toList();
    final paid = {for (final a in open) a.id: paidThisCycle(a, txns, cz, t)};
    final debts = [for (final a in open) Debt.of(a, t, extraBalanceCents: paid[a.id]!)];
    final start = Month.of(t);
    final monthly = prefs.debtMonthlyCents ?? 0;
    PayoffPlan run(Strategy s, {bool minimumsOnly = false}) => simulate(
      debts,
      start: start,
      monthlyCents: monthly,
      strategy: s,
      creditScore: prefs.creditScoreMode,
      windfalls: prefs.windfalls,
      minimumsOnly: minimumsOnly,
    );
    final plan = run(prefs.debtStrategy);
    final other = run(prefs.debtStrategy == Strategy.avalanche ? Strategy.snowball : Strategy.avalanche);
    final minOnly = run(prefs.debtStrategy, minimumsOnly: true);

    final warnings = <String>[];
    if (prefs.debtMonthlyCents != null && prefs.debtMonthlyCents! < plan.minimumsCents) {
      warnings.add(
        'Your monthly amount for debt is less than the minimums. The plan pays all minimums anyway, to avoid late '
        'fees and penalty rates.',
      );
    }
    if (!plan.finished) {
      warnings.add('At this amount the debt never gets paid off: the payments don\'t keep up with the interest.');
    }
    final first = plan.first;
    final rows = <DebtRow>[];
    for (final a in open) {
      final d = debts.firstWhere((d) => d.id == a.id);
      final pay = first?.pays[a.id];
      final (_, due) = currentCycle(a, t);
      final rowWarnings = <String>[];
      if (a.isOverdue) rowWarnings.add('The bank says a payment is late. Pay at least the minimum now.');
      if (d.aprAssumed) {
        rowWarnings.add('No interest rate yet, so the plan assumes ${d.apr.round()}%. Add it in Accounts.');
      }
      if (d.minAssumed) rowWarnings.add('No minimum payment yet, so the plan estimates one. Add it in Accounts.');
      if (a.isCard) {
        final carried = a.lastStatementBalanceCents ?? a.balanceCents;
        final paidInFull = a.lastStatementBalanceCents != null && (a.lastPaymentCents ?? 0) >= carried;
        final noInterest = d.promoEnds != null && (d.promoApr ?? 0) == 0 && d.promoBalanceCents == null;
        final bought = purchasesThisCycle(a, txns, cz, t);
        if (carried > 0 && !paidInFull && !noInterest && d.apr > 0 && bought > 0) {
          rowWarnings.add(
            'You bought ${formatCents(bought, showCents: false)} on this card this cycle. It carries a balance, so new purchases '
            'are charged interest right away (no grace period). Use debit or a card you pay in full.',
          );
        }
      }
      if (d.promoEnds != null && d.deferredInterest) {
        rowWarnings.add(
          'Deferred interest: if the promo balance isn\'t paid by ${_monthName(d.promoEnds!)}, all the interest '
          'since the start is charged.',
        );
      }
      if (d.penalty) {
        rowWarnings.add(
          'Prepayment penalty: the plan keeps this at the minimum. Check the fee before paying it off early.',
        );
        if (pay != null && pay.reason == PayReason.extra) {
          rowWarnings.add('Everything else is paid off, so extra goes here now: check the penalty first.');
        }
      }
      DateTime? payBy;
      if (prefs.creditScoreMode && a.isCard && a.statementCloseDay != null) {
        final close = nextDueDate(a.statementCloseDay!, t);
        if (due == null || close.isBefore(due)) payBy = close;
      }
      rows.add(
        DebtRow(
          account: a,
          plannedCents: pay?.cents ?? 0,
          paidCents: paid[a.id]!,
          reason: pay?.reason ?? PayReason.minimum,
          due: due,
          payBy: payBy,
          paidOffIn: plan.paidOffIn[a.id],
          warnings: rowWarnings,
        ),
      );
    }
    rows.sort((a, b) {
      final da = a.payBy ?? a.due, db = b.payBy ?? b.due;
      if (da == null || db == null) return da == null ? (db == null ? 0 : 1) : -1;
      return da.compareTo(db);
    });
    return DebtPlan(
      rows: rows,
      plan: plan,
      other: other,
      minimumsOnly: minOnly,
      warnings: warnings,
      debts: debts,
      start: start,
      strategy: prefs.debtStrategy,
    );
  }
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _monthName(Month m) => '${_months[m.month - 1]} ${m.year}';
