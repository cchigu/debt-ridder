import 'dart:math' as math;

import 'money.dart';
import 'monthly.dart';
import 'payoff.dart';

/// A balance-transfer card offer.
class TransferOffer {
  const TransferOffer({
    this.promoApr = 0,
    this.promoMonths = 18,
    this.feePercent = 3,
    this.minFeeCents = 500,
    this.aprAfter = assumedCardApr,
    this.limitCents,
  });

  final double promoApr;
  final int promoMonths;

  /// Of the amount moved, at least [minFeeCents]. Added to the new card.
  final double feePercent;
  final int minFeeCents;

  /// The rate once the promo ends.
  final double aprAfter;

  /// The new card's limit; the amount moved plus the fee fits under it.
  /// Null = everything fits.
  final int? limitCents;
}

/// A personal loan that pays the debts off.
class LoanOffer {
  const LoanOffer({this.apr = 12, this.termMonths = 36, this.feePercent = 3});

  final double apr;
  final int termMonths;

  /// Origination fee, taken out of the loan before it's paid out, so the
  /// loan is made big enough to still cover every balance.
  final double feePercent;
}

/// One way of paying the chosen debts off.
class PayoffOption {
  const PayoffOption({
    required this.title,
    required this.plan,
    required this.feeCents,
    required this.firstPaymentCents,
    this.notes = const [],
  });

  final String title;
  final PayoffPlan plan;

  /// Transfer or origination fee.
  final int feeCents;

  /// What it takes in the first month (at least every minimum).
  final int firstPaymentCents;
  final List<String> notes;

  int get interestCents => plan.totalInterestCents;
  int get costCents => interestCents + feeCents;
  bool get finished => plan.finished;
  Month? get debtFree => plan.debtFree;
  int get months => plan.months.length;
}

class Comparison {
  const Comparison({
    required this.current,
    required this.transfer,
    required this.loan,
    required this.totalCents,
    required this.monthlyCents,
  });

  final PayoffOption current;
  final PayoffOption transfer;
  final PayoffOption loan;

  /// Owed on the chosen debts.
  final int totalCents;

  /// What every option pays each month: the amount asked for, or more when
  /// one of them needs it (new minimums, the loan payment), so they're
  /// compared like for like.
  final int monthlyCents;

  List<PayoffOption> get all => [current, transfer, loan];

  /// The one with the lowest interest plus fees among those that pay off;
  /// null when none does.
  PayoffOption? get cheapest {
    final done = all.where((o) => o.finished).toList();
    if (done.isEmpty) return null;
    return done.reduce((a, b) => b.costCents < a.costCents ? b : a);
  }

  /// Interest and fees saved against keeping things as they are; negative
  /// when it costs more.
  int savingsOf(PayoffOption o) => current.costCents - o.costCents;
}

/// The monthly payment on a loan of [principal] at [apr] over [months],
/// rounded up to the cent.
int loanPaymentCents(int principal, double apr, int months) {
  if (months <= 0) return principal;
  final r = apr / 1200;
  if (r == 0) return (principal / months).ceil();
  return (principal * r / (1 - math.pow(1 + r, -months))).ceil();
}

/// Paying [debts] off as they are, with a balance transfer, and with a
/// consolidation loan, all with the same amount each month: [monthlyCents],
/// or more when one of them needs it.
Comparison compareConsolidation(
  List<Debt> debts, {
  required Month start,
  required int monthlyCents,
  TransferOffer transfer = const TransferOffer(),
  LoanOffer loan = const LoanOffer(),
  Strategy strategy = Strategy.avalanche,
}) {
  final total = debts.fold(0, (s, d) => s + d.balanceCents);
  int firstPay(PayoffPlan p) => p.first?.paidCents ?? 0;
  String dollars(int c) => formatCents(c, showCents: false);
  int minimums(List<Debt> ds) => ds.fold(0, (s, d) => s + math.min(d.minCents, d.balanceCents));

  // Balance transfer: the highest rates move first, as much as the limit
  // allows once the fee is added.
  final rate = transfer.feePercent / 100;
  final room = transfer.limitCents == null ? total : (transfer.limitCents! / (1 + rate)).floor();
  var toMove = math.min(total, room);
  int feeOn(int moved) => moved <= 0 ? 0 : math.max(transfer.minFeeCents, (moved * rate).round());
  if (transfer.limitCents != null && toMove + feeOn(toMove) > transfer.limitCents!) {
    toMove = math.max(0, transfer.limitCents! - transfer.minFeeCents);
  }
  final left = <Debt>[];
  var moved = 0;
  for (final d in [...debts]..sort((a, b) => b.apr.compareTo(a.apr))) {
    final take = math.min(d.balanceCents, toMove - moved);
    moved += take;
    if (take < d.balanceCents) left.add(d.copyWith(balanceCents: d.balanceCents - take));
  }
  final fee = feeOn(moved);
  final promoEnds = start.plus(transfer.promoMonths - 1);
  final card = Debt(
    id: 'transfer',
    name: 'Balance transfer card',
    isCard: true,
    balanceCents: moved + fee,
    apr: transfer.aprAfter,
    minCents: estimatedMinCents(moved + fee, ((moved + fee) * transfer.promoApr / 1200).round()),
    promoApr: transfer.promoMonths > 0 ? transfer.promoApr : null,
    promoEnds: transfer.promoMonths > 0 ? promoEnds : null,
    limitCents: transfer.limitCents,
  );
  final transferDebts = [if (moved > 0) card, ...left];
  // Consolidation loan, big enough that the payout covers every balance.
  final principal = loan.feePercent >= 100 ? total : (total / (1 - loan.feePercent / 100)).ceil();
  final loanFee = principal - total;
  final payment = loanPaymentCents(principal, loan.apr, loan.termMonths);
  final loanDebt = Debt(
    id: 'loan',
    name: 'Consolidation loan',
    isCard: false,
    balanceCents: principal,
    apr: loan.apr,
    minCents: payment,
  );

  final monthly = [monthlyCents, minimums(debts), minimums(transferDebts), payment].reduce(math.max);
  PayoffPlan run(List<Debt> ds) => simulate(ds, start: start, monthlyCents: monthly, strategy: strategy);
  final current = run(debts);
  final transferPlan = run(transferDebts);
  final loanPlan = run([loanDebt]);

  final transferNotes = <String>[
    if (moved < total) 'The limit fits ${dollars(moved)} with the fee; ${dollars(total - moved)} stays where it is.',
    if (moved > 0 && transfer.promoMonths > 0)
      'To clear it before the ${transfer.promoApr == 0 ? '0%' : '${transfer.promoApr}%'} rate ends: '
          '${dollars(((moved + fee) / transfer.promoMonths).ceil())}/month.',
  ];
  if (moved > 0 && transfer.promoMonths > 0) {
    final atEnd = transferPlan.months.where((m) => m.month == promoEnds).firstOrNull?.pays['transfer'];
    final owed = atEnd?.balanceAfterCents ?? (transferPlan.months.length < transfer.promoMonths ? 0 : null);
    if (owed != null && owed > 0) {
      transferNotes.add(
        'At this amount ${dollars(owed)} is still on it when the promo ends, then charged '
        '${transfer.aprAfter.toStringAsFixed(transfer.aprAfter % 1 == 0 ? 0 : 1)}%.',
      );
    }
  }
  transferNotes.add('New purchases on that card usually don\'t get the promo rate. Keep it for the transfer only.');

  final loanNotes = <String>[
    'Pays ${dollars(payment)}/month for ${loan.termMonths} months'
        '${monthly > payment ? '; anything more pays it off sooner (check for a prepayment fee)' : ''}.',
    if (payment > monthlyCents) '${dollars(payment - monthlyCents)} a month more than you put toward these now.',
    if (debts.any((d) => d.isCard))
      'The cards stay open with \$0 on them. Using them again is how consolidation goes wrong.',
  ];

  return Comparison(
    totalCents: total,
    monthlyCents: monthly,
    current: PayoffOption(
      title: 'Keep paying as planned',
      plan: current,
      feeCents: 0,
      firstPaymentCents: firstPay(current),
    ),
    transfer: PayoffOption(
      title: 'Balance transfer',
      plan: transferPlan,
      feeCents: fee,
      firstPaymentCents: firstPay(transferPlan),
      notes: transferNotes,
    ),
    loan: PayoffOption(
      title: 'Consolidation loan',
      plan: loanPlan,
      feeCents: loanFee,
      firstPaymentCents: firstPay(loanPlan),
      notes: loanNotes,
    ),
  );
}
