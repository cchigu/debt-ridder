import '../models/account.dart';
import '../models/income_override.dart';
import '../models/transaction.dart';
import 'bills.dart';
import 'categorize.dart';
import 'debt_plan.dart';
import 'income.dart';
import 'summary.dart';

enum FlowKind { income, bill, debt }

/// Money expected in or out of checking on one day.
class FlowEvent {
  const FlowEvent({
    required this.date,
    required this.name,
    required this.cents,
    required this.kind,
    this.estimate = false,
  });

  final DateTime date;
  final String name;

  /// Positive = money in, negative = money out.
  final int cents;
  final FlowKind kind;

  /// The amount changes from charge to charge (utilities, say).
  final bool estimate;
}

/// Payments to cards and loans: covered by the debt plan instead of the
/// everyday-spending estimate.
const _paymentCategories = {'card_payment', 'loan_payment'};

/// How far back everyday spending is averaged.
const spendingWindowDays = 90;

/// Less history than this and everyday spending isn't estimated.
const minSpendingDays = 14;

/// The checking balance day by day for the next [days] days: paychecks,
/// bills, the debt plan's payments and everyday spending.
class CashForecast {
  const CashForecast({
    required this.today,
    required this.days,
    required this.startCents,
    required this.events,
    required this.dailySpendCents,
    required this.spendingDays,
    required this.balances,
    required this.notCounted,
    required this.checkingCount,
  });

  final DateTime today;
  final int days;

  /// In checking now, with pending charges taken off.
  final int startCents;

  /// Soonest first.
  final List<FlowEvent> events;

  /// Everything else that usually leaves checking per day (debit
  /// purchases, cash, transfers), from the last [spendingDays] days.
  final int dailySpendCents;

  /// 0 when there isn't enough history to estimate everyday spending.
  final int spendingDays;

  /// At the end of each day; [0] is today, [days] the last day.
  final List<int> balances;

  /// Income sources that are counted elsewhere but have no steady
  /// schedule, so they aren't in the forecast.
  final List<String> notCounted;

  /// How many checking accounts the forecast adds together.
  final int checkingCount;

  DateTime dateAt(int i) => DateTime(today.year, today.month, today.day + i);
  int get endCents => balances.last;

  /// The lowest point (the first day it's reached).
  ({DateTime date, int cents}) get lowest {
    var best = 0;
    for (var i = 1; i < balances.length; i++) {
      if (balances[i] < balances[best]) best = i;
    }
    return (date: dateAt(best), cents: balances[best]);
  }

  /// The first day checking is forecast to go below $0; null if it doesn't.
  DateTime? get firstShort {
    for (var i = 0; i < balances.length; i++) {
      if (balances[i] < 0) return dateAt(i);
    }
    return null;
  }

  /// Balance at the end of [date] (clamped to the forecast's days).
  int balanceOn(DateTime date) {
    final i = daysUntil(date, today).clamp(0, days);
    return balances[i];
  }

  int _sum(FlowKind k) => events.where((e) => e.kind == k).fold(0, (s, e) => s + e.cents);
  int get incomeCents => _sum(FlowKind.income);

  /// Negative.
  int get billsCents => _sum(FlowKind.bill);

  /// Negative.
  int get debtCents => _sum(FlowKind.debt);

  /// Negative.
  int get spendingCents => -dailySpendCents * days;
}

/// Builds the forecast. [debts] decides card and loan payments: this
/// cycle's unpaid amounts, then the plan's payments in later months.
CashForecast forecastCash({
  required List<Account> accounts,
  required Iterable<Txn> txns,
  required Categorizer cz,
  required IncomePlan income,
  required BillPlan bills,
  required DebtPlan debts,
  required DateTime today,
  int days = 30,
}) {
  final t = DateTime(today.year, today.month, today.day);
  final end = DateTime(t.year, t.month, t.day + days);
  final checking = [
    for (final a in accounts)
      if (!a.archived && a.type == AccountType.checking) a,
  ];
  final checkingIds = {for (final a in checking) a.id};
  final accountOf = {for (final x in txns) x.id: x.accountId};

  var start = 0;
  for (final a in checking) {
    final avail = a.availableCents;
    start += avail != null && avail < a.balanceCents ? avail : a.balanceCents;
  }

  final events = <FlowEvent>[];
  final notCounted = <String>[];

  // Paychecks that land in checking.
  for (final s in income.sources) {
    if (!s.counted) continue;
    if (s.schedule == PaySchedule.irregular || s.nextPay == null) {
      notCounted.add(s.name);
      continue;
    }
    final lastAccount = accountOf[s.payments.first.txnIds.firstOrNull];
    if (lastAccount != null && !checkingIds.contains(lastAccount)) continue;
    for (final d in payDates(s, t, end)) {
      events.add(FlowEvent(date: d, name: s.name, cents: s.typicalCents, kind: FlowKind.income));
    }
  }

  // Bills and subscriptions charged to checking (or typed in by hand).
  for (final (:date, :bill) in bills.dueBetween(t.subtract(const Duration(days: 3)), end)) {
    if (bill.looksCanceled || !(bill.manual || checkingIds.contains(bill.accountId))) continue;
    events.add(
      FlowEvent(
        date: date.isBefore(t) ? t : date,
        name: bill.name,
        cents: -bill.amountCents,
        kind: FlowKind.bill,
        estimate: bill.variable,
      ),
    );
  }

  // Card and loan payments from the plan.
  final months = debts.plan.months;
  for (final r in debts.rows) {
    final a = r.account;
    var date = r.payBy ?? r.due ?? _lastDay(t.year, t.month);
    if (r.leftCents > 0 && !date.isAfter(end)) {
      events.add(FlowEvent(date: date.isBefore(t) ? t : date, name: a.name, cents: -r.leftCents, kind: FlowKind.debt));
    }
    var due = r.due ?? _lastDay(t.year, t.month);
    for (var k = 1; k < months.length; k++) {
      due = a.dueDay != null
          ? nextDueDate(a.dueDay!, DateTime(due.year, due.month, due.day + 1))
          : _lastDay(due.year, due.month + 1);
      if (due.isAfter(end)) break;
      final pay = months[k].pays[a.id];
      if (pay == null || pay.cents <= 0) continue;
      events.add(FlowEvent(date: due, name: a.name, cents: -pay.cents, kind: FlowKind.debt));
    }
  }
  events.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : b.cents.compareTo(a.cents); // money in first
  });

  // Everyday spending: what else left checking lately, per day.
  final excluded = <String>{
    for (final b in bills.bills)
      for (final c in b.charges) ...c.txnIds,
  };
  final payDebtsFromPlan = debts.rows.isNotEmpty;
  DateTime? earliest;
  for (final x in txns) {
    if (!checkingIds.contains(x.accountId) || x.pending) continue;
    if (earliest == null || x.date.isBefore(earliest)) earliest = x.date;
  }
  var spendingDays = 0;
  var daily = 0;
  if (earliest != null) {
    final windowStart = t.subtract(const Duration(days: spendingWindowDays));
    final from = earliest.isAfter(windowStart) ? earliest : windowStart;
    spendingDays = daysUntil(t, from);
    if (spendingDays >= minSpendingDays) {
      var net = 0;
      for (final x in txns) {
        if (!checkingIds.contains(x.accountId) || x.pending || x.date.isBefore(from) || !x.date.isBefore(t)) continue;
        if (excluded.contains(x.id)) continue;
        for (final s in cz.of(x).splits) {
          if (cz.isIncome(s.categoryId)) continue;
          if (payDebtsFromPlan && _paymentCategories.contains(s.categoryId)) continue;
          net += s.amountCents;
        }
      }
      daily = net <= 0 ? 0 : (net / spendingDays).round();
    } else {
      spendingDays = 0;
    }
  }

  final byDay = List<int>.filled(days + 1, 0);
  for (final e in events) {
    final i = daysUntil(e.date, t);
    if (i >= 0 && i <= days) byDay[i] += e.cents;
  }
  final balances = <int>[];
  var bal = start;
  for (var i = 0; i <= days; i++) {
    bal += byDay[i] - (i == 0 ? 0 : daily);
    balances.add(bal);
  }

  return CashForecast(
    today: t,
    days: days,
    startCents: start,
    events: events,
    dailySpendCents: daily,
    spendingDays: spendingDays,
    balances: balances,
    notCounted: notCounted,
    checkingCount: checking.length,
  );
}

/// Expected paydays of [s] from [from] through [to].
List<DateTime> payDates(IncomeSource s, DateTime from, DateTime to) {
  final out = <DateTime>[];
  final past = [for (final p in s.payments) p.date];
  var d = s.nextPay;
  while (d != null && !d.isAfter(to) && out.length < 60) {
    if (!d.isBefore(from)) out.add(d);
    final DateTime? next = switch (s.schedule) {
      PaySchedule.weekly || PaySchedule.biweekly => DateTime(d.year, d.month, d.day + s.schedule.days),
      PaySchedule.monthly ||
      PaySchedule.semimonthly => nextPayDate(s.schedule, [d, ...past], DateTime(d.year, d.month, d.day + 1)),
      PaySchedule.irregular => null,
    };
    if (next == null || !next.isAfter(d)) break;
    d = next;
  }
  return out;
}

DateTime _lastDay(int year, int month) => DateTime(year, month + 1, 0);
