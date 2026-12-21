import '../models/account.dart';
import 'monthly.dart';

/// Where extra money goes after minimums (and promo deadlines).
enum Strategy {
  avalanche('Highest rate first', 'Least interest'),
  snowball('Smallest balance first', 'Quick wins');

  const Strategy(this.label, this.short);
  final String label;
  final String short;

  static Strategy fromName(String? s) => values.firstWhere((v) => v.name == s, orElse: () => avalanche);
}

/// Why a payment is what it is.
enum PayReason {
  minimum('Minimum'),
  promo('Clears the promo balance before it ends'),
  utilization('Brings credit used under 30%'),
  extra('Extra: next in line'),
  penalty('Minimum only: prepayment penalty');

  const PayReason(this.label);
  final String label;
}

/// Assumed when the bank and the person haven't given a rate.
const assumedCardApr = 24.0;
const assumedLoanApr = 8.0;

/// One card or loan, as the plan sees it.
class Debt {
  const Debt({
    required this.id,
    required this.name,
    required this.isCard,
    required this.balanceCents,
    required this.apr,
    required this.minCents,
    this.aprAssumed = false,
    this.minAssumed = false,
    this.promoApr,
    this.promoEnds,
    this.promoBalanceCents,
    this.deferredInterest = false,
    this.penalty = false,
    this.limitCents,
  });

  final String id;
  final String name;
  final bool isCard;
  final int balanceCents;

  /// Percent per year on the regular balance.
  final double apr;
  final bool aprAssumed;
  final int minCents;
  final bool minAssumed;
  final double? promoApr;

  /// The last month the promo rate applies.
  final Month? promoEnds;

  /// On the promo rate; null = the whole balance.
  final int? promoBalanceCents;
  final bool deferredInterest;

  /// Prepayment penalty: kept at the minimum.
  final bool penalty;
  final int? limitCents;

  /// From an account, with [extraBalanceCents] added back (payments made
  /// this cycle, so the plan covers the whole cycle).
  factory Debt.of(Account a, DateTime today, {int extraBalanceCents = 0}) {
    final balance = a.balanceCents + extraBalanceCents;
    final apr = a.apr ?? (a.isCard ? assumedCardApr : assumedLoanApr);
    final promo = a.promoActive(today);
    final monthlyInterest = (balance * apr / 1200).round();
    final min = a.minPaymentCents ?? estimatedMinCents(balance, monthlyInterest);
    return Debt(
      id: a.id,
      name: a.displayName,
      isCard: a.isCard,
      balanceCents: balance < 0 ? 0 : balance,
      apr: apr,
      aprAssumed: a.apr == null,
      minCents: min,
      minAssumed: a.minPaymentCents == null,
      promoApr: promo ? a.promoApr : null,
      promoEnds: promo ? Month.of(a.promoEnds!) : null,
      promoBalanceCents: promo ? a.promoBalanceCents : null,
      deferredInterest: promo && a.deferredInterest,
      penalty: a.isLoan && a.hasPenalty,
      limitCents: a.creditLimitCents,
    );
  }

  Debt copyWith({int? balanceCents}) => Debt(
    id: id,
    name: name,
    isCard: isCard,
    balanceCents: balanceCents ?? this.balanceCents,
    apr: apr,
    aprAssumed: aprAssumed,
    minCents: minCents,
    minAssumed: minAssumed,
    promoApr: promoApr,
    promoEnds: promoEnds,
    promoBalanceCents: promoBalanceCents,
    deferredInterest: deferredInterest,
    penalty: penalty,
    limitCents: limitCents,
  );
}

/// A typical card minimum: 1% of the balance plus [interest], at least $25.
int estimatedMinCents(int balance, int interest) {
  final m = (balance * 0.01).round() + interest;
  return m < 2500 ? 2500 : m;
}

/// A one-time extra amount, e.g. a tax refund or bonus.
class Windfall {
  const Windfall({required this.month, required this.cents, this.note = ''});

  final Month month;
  final int cents;
  final String note;

  Map<String, Object?> toMap() => {'month': month.toString(), 'cents': cents, 'note': note};

  static Windfall? fromMap(Object? m) {
    if (m is! Map) return null;
    final s = m['month'];
    final match = s is String ? RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s) : null;
    final cents = (m['cents'] as num?)?.toInt();
    if (match == null || cents == null || cents <= 0) return null;
    return Windfall(
      month: Month(int.parse(match.group(1)!), int.parse(match.group(2)!)),
      cents: cents,
      note: (m['note'] as String?) ?? '',
    );
  }
}

/// One payment in the schedule.
class Pay {
  const Pay({
    required this.cents,
    required this.interestCents,
    required this.balanceAfterCents,
    required this.reason,
    this.paidOff = false,
  });

  final int cents;
  final int interestCents;
  final int balanceAfterCents;
  final PayReason reason;
  final bool paidOff;
}

class PlanMonth {
  const PlanMonth(this.month, this.pays, this.windfallCents);

  final Month month;

  /// By debt id; debts already paid off are left out.
  final Map<String, Pay> pays;
  final int windfallCents;

  int get paidCents => pays.values.fold(0, (s, p) => s + p.cents);
  int get interestCents => pays.values.fold(0, (s, p) => s + p.interestCents);
  int get balanceAfterCents => pays.values.fold(0, (s, p) => s + p.balanceAfterCents);
}

class PayoffPlan {
  const PayoffPlan({
    required this.months,
    required this.paidOffIn,
    required this.finished,
    required this.minimumsCents,
    required this.monthlyCents,
  });

  final List<PlanMonth> months;

  /// The month each debt is paid off.
  final Map<String, Month> paidOffIn;

  /// False when the payments never catch up with the interest (gave up
  /// after 50 years).
  final bool finished;

  /// All minimums at the start.
  final int minimumsCents;

  /// The monthly amount the plan used (at least [minimumsCents]).
  final int monthlyCents;

  Month? get debtFree => finished && months.isNotEmpty ? months.last.month : null;
  int get totalInterestCents => months.fold(0, (s, m) => s + m.interestCents);
  int get totalPaidCents => months.fold(0, (s, m) => s + m.paidCents);
  PlanMonth? get first => months.isEmpty ? null : months.first;
}

const _maxMonths = 600;

class _Bal {
  _Bal(this.debt, this.regular, this.promo);
  final Debt debt;
  int regular;
  int promo;
  int deferredAccrued = 0;
  int get total => regular + promo;

  /// Pays toward the promo part first.
  int payPromoFirst(int cents) {
    final a = cents < promo ? cents : promo;
    promo -= a;
    final b = cents - a < regular ? cents - a : regular;
    regular -= b;
    return a + b;
  }

  /// Pays toward the regular (higher-rate) part first.
  int payRegularFirst(int cents) {
    final a = cents < regular ? cents : regular;
    regular -= a;
    final b = cents - a < promo ? cents - a : promo;
    promo -= b;
    return a + b;
  }

  /// The rate the next extra dollar saves.
  double get rate => regular > 0 ? debt.apr : (debt.promoApr ?? debt.apr);
}

/// Pays [debts] down month by month from [start].
///
/// Each month interest is added, every minimum is paid (so there are no
/// late fees), then the rest of [monthlyCents] (plus any windfall) goes,
/// in order, to:
///  1. promo balances that won't otherwise clear before the promo ends
///     (deferred-interest ones first, since missing those charges all the
///     back interest);
///  2. with [creditScore], cards over 30% of their limit;
///  3. by [strategy]: highest rate first, or smallest balance first.
/// Loans with a prepayment penalty stay at the minimum while anything else
/// is owed. As debts are paid off their minimums roll into the extra.
/// With [minimumsOnly] nothing extra is paid and freed minimums don't roll.
PayoffPlan simulate(
  List<Debt> debts, {
  required Month start,
  required int monthlyCents,
  Strategy strategy = Strategy.avalanche,
  bool creditScore = false,
  List<Windfall> windfalls = const [],
  bool minimumsOnly = false,
}) {
  final bals = <_Bal>[
    for (final d in debts)
      if (d.balanceCents > 0)
        () {
          final promo = d.promoEnds == null
              ? 0
              : (d.promoBalanceCents ?? d.balanceCents).clamp(0, d.balanceCents).toInt();
          return _Bal(d, d.balanceCents - promo, promo);
        }(),
  ];
  final minimums = bals.fold(0, (s, b) => s + (b.debt.minCents < b.total ? b.debt.minCents : b.total));
  final budget = monthlyCents < minimums ? minimums : monthlyCents;
  final months = <PlanMonth>[];
  final paidOff = <String, Month>{};

  for (var i = 0; i < _maxMonths && bals.any((b) => b.total > 0); i++) {
    final m = start.plus(i);
    final interest = <String, int>{};
    final paid = <String, int>{};
    final reason = <String, PayReason>{};

    // Promo over: what's left moves to the regular rate (plus, for deferred
    // interest, everything that built up since the start).
    for (final b in bals) {
      final ends = b.debt.promoEnds;
      if (ends != null && m.compareTo(ends) > 0 && b.promo > 0) {
        b.regular += b.promo + (b.debt.deferredInterest ? b.deferredAccrued : 0);
        b.promo = 0;
      }
    }
    // Interest for the month.
    for (final b in bals.where((b) => b.total > 0)) {
      final promoActive = b.debt.promoEnds != null && m.compareTo(b.debt.promoEnds!) <= 0;
      final onRegular = (b.regular * b.debt.apr / 1200).round();
      final onPromo = promoActive ? (b.promo * (b.debt.promoApr ?? 0) / 1200).round() : 0;
      if (promoActive && b.debt.deferredInterest) b.deferredAccrued += (b.promo * b.debt.apr / 1200).round();
      b.regular += onRegular;
      b.promo += onPromo;
      interest[b.debt.id] = onRegular + onPromo;
    }
    // Minimums.
    var used = 0;
    for (final b in bals.where((b) => b.total > 0)) {
      final p = b.payPromoFirst(b.debt.minCents);
      paid[b.debt.id] = p;
      reason[b.debt.id] = b.debt.penalty ? PayReason.penalty : PayReason.minimum;
      used += p;
    }
    final windfall = windfalls.where((w) => w.month == m).fold(0, (s, w) => s + w.cents);
    var pool = minimumsOnly ? 0 : budget - used + windfall;
    if (pool < 0) pool = 0;

    void give(_Bal b, int cents, PayReason why, {bool promoFirst = false}) {
      if (cents <= 0 || pool <= 0) return;
      final amount = cents < pool ? cents : pool;
      final p = promoFirst ? b.payPromoFirst(amount) : b.payRegularFirst(amount);
      if (p <= 0) return;
      pool -= p;
      paid[b.debt.id] = (paid[b.debt.id] ?? 0) + p;
      reason[b.debt.id] = why;
    }

    // 1. Promo deadlines.
    final promos = bals.where((b) => b.promo > 0 && b.debt.promoEnds != null).toList()
      ..sort((a, b) {
        if (a.debt.deferredInterest != b.debt.deferredInterest) return a.debt.deferredInterest ? -1 : 1;
        return a.debt.promoEnds!.compareTo(b.debt.promoEnds!);
      });
    for (final b in promos) {
      final left = m.monthsUntil(b.debt.promoEnds!) + 1;
      final need = (b.promo + left - 1) ~/ left;
      give(b, need, PayReason.promo, promoFirst: true);
    }
    final open = bals.where((b) => b.total > 0 && !b.debt.penalty).toList();
    // 2. Credit score: cards over 30%.
    if (creditScore) {
      final high = open.where((b) => b.debt.isCard && (b.debt.limitCents ?? 0) > 0).toList()
        ..sort((a, b) => (b.total / b.debt.limitCents!).compareTo(a.total / a.debt.limitCents!));
      for (final b in high) {
        final target = (b.debt.limitCents! * 0.3).floor();
        if (b.total > target) give(b, b.total - target, PayReason.utilization);
      }
    }
    // 3. Strategy.
    open.sort(
      strategy == Strategy.avalanche
          ? (a, b) {
              final r = b.rate.compareTo(a.rate);
              return r != 0 ? r : a.total.compareTo(b.total);
            }
          : (a, b) {
              final t = a.total.compareTo(b.total);
              return t != 0 ? t : b.rate.compareTo(a.rate);
            },
    );
    for (final b in open) {
      give(b, b.total, PayReason.extra);
    }
    // Only penalty loans left: extra goes there too (the plan warns).
    for (final b in bals.where((b) => b.total > 0 && b.debt.penalty)) {
      give(b, b.total, PayReason.extra);
    }

    final pays = <String, Pay>{};
    for (final b in bals) {
      final id = b.debt.id;
      if (!paid.containsKey(id) && !interest.containsKey(id)) continue;
      final off = b.total == 0 && !paidOff.containsKey(id);
      if (off) paidOff[id] = m;
      pays[id] = Pay(
        cents: paid[id] ?? 0,
        interestCents: interest[id] ?? 0,
        balanceAfterCents: b.total,
        reason: reason[id] ?? PayReason.minimum,
        paidOff: off,
      );
    }
    months.add(PlanMonth(m, pays, windfall));
    bals.removeWhere((b) => b.total == 0);
  }
  return PayoffPlan(
    months: months,
    paidOffIn: paidOff,
    finished: bals.every((b) => b.total == 0),
    minimumsCents: minimums,
    monthlyCents: budget,
  );
}
