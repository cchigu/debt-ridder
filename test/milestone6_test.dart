import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/debt_plan.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/logic/payoff.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/screens/debt_plan_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Monday.
final today = DateTime(2026, 12, 21);
final dec = Month(2026, 12);
final cats = defaultCategories;
final cz = Categorizer(categories: cats, rules: const [], edits: const {});
var _n = 0;

Debt debt(
  String id,
  int balance,
  double apr,
  int min, {
  bool card = true,
  double? promoApr,
  Month? promoEnds,
  int? promoBalance,
  bool deferred = false,
  bool penalty = false,
  int? limit,
}) => Debt(
  id: id,
  name: id,
  isCard: card,
  balanceCents: balance,
  apr: apr,
  minCents: min,
  promoApr: promoApr,
  promoEnds: promoEnds,
  promoBalanceCents: promoBalance,
  deferredInterest: deferred,
  penalty: penalty,
  limitCents: limit,
);

Txn txn(String account, DateTime date, int cents, {String? pfc, String? detail, String name = 'Thing'}) => Txn(
  id: 'x${_n++}',
  accountId: account,
  amountCents: cents,
  date: date,
  name: name,
  pfcPrimary: pfc,
  pfcDetailed: detail,
);

Txn cardPayment(String account, DateTime d, int cents) => txn(
  account,
  d,
  -cents,
  pfc: 'LOAN_PAYMENTS',
  detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT',
  name: 'PAYMENT THANK YOU',
);

const visa = Account(
  id: 'visa',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 500000,
  apr: 25,
  minPaymentCents: 10000,
  dueDay: 28,
  statementCloseDay: 24,
  creditLimitCents: 600000,
  lastStatementBalanceCents: 480000,
);
const store = Account(
  id: 'store',
  name: 'Store card',
  type: AccountType.creditCard,
  balanceCents: 100000,
  apr: 10,
  minPaymentCents: 5000,
  dueDay: 10,
);
final checking = const Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 300000);

Future<FinanceData> pump(WidgetTester tester, MemoryRepository repo, Widget screen) async {
  tester.view.physicalSize = const Size(1440, 3088);
  tester.view.devicePixelRatio = 3.5;
  addTearDown(tester.view.reset);
  final data = FinanceData(repo);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(data: data, child: screen),
    ),
  );
  await tester.pumpAndSettle();
  return data;
}

void main() {
  group('payoff simulation', () {
    test('one debt: interest each month, then paid off', () {
      final p = simulate([debt('a', 100000, 12, 10000)], start: dec, monthlyCents: 0);
      expect(p.finished, isTrue);
      final first = p.months.first.pays['a']!;
      expect(first.interestCents, 1000); // 1% of $1,000
      expect(first.cents, 10000);
      expect(first.balanceAfterCents, 91000);
      expect(p.totalPaidCents, 100000 + p.totalInterestCents);
      expect(p.months.last.pays['a']!.paidOff, isTrue);
      expect(p.paidOffIn['a'], p.debtFree);
      expect(p.months.length, 11);
    });

    test('avalanche pays the highest rate first and costs less than snowball', () {
      final debts = [debt('high', 500000, 25, 10000), debt('small', 100000, 10, 5000)];
      final av = simulate(debts, start: dec, monthlyCents: 50000);
      final sb = simulate(debts, start: dec, monthlyCents: 50000, strategy: Strategy.snowball);
      expect(av.first!.pays['high']!.cents, 45000);
      expect(av.first!.pays['small']!.cents, 5000);
      expect(av.first!.pays['high']!.reason, PayReason.extra);
      expect(av.first!.pays['small']!.reason, PayReason.minimum);
      expect(sb.first!.pays['small']!.cents, 40000);
      expect(sb.paidOffIn['small']!.compareTo(av.paidOffIn['small']!), lessThan(0));
      expect(av.totalInterestCents, lessThan(sb.totalInterestCents));
      // Every month pays exactly the budget until the last.
      for (final m in av.months.take(av.months.length - 1)) {
        expect(m.paidCents, 50000);
      }
    });

    test('minimums always paid, even when the monthly amount is lower', () {
      final p = simulate([debt('a', 100000, 20, 4000), debt('b', 50000, 20, 3000)], start: dec, monthlyCents: 1000);
      expect(p.monthlyCents, 7000);
      expect(p.minimumsCents, 7000);
      expect(p.first!.paidCents, 7000);
    });

    test('minimums only: freed minimums do not roll over; costs more', () {
      final debts = [debt('a', 100000, 20, 10000), debt('b', 300000, 20, 10000)];
      final rolled = simulate(debts, start: dec, monthlyCents: 20000);
      final only = simulate(debts, start: dec, monthlyCents: 20000, minimumsOnly: true);
      expect(only.totalInterestCents, greaterThan(rolled.totalInterestCents));
      expect(only.months.length, greaterThan(rolled.months.length));
    });

    test('a 0% promo is cleared before it ends', () {
      final ends = dec.plus(5); // six payments: Dec..May
      final p = simulate(
        [debt('promo', 120000, 22, 2500, promoApr: 0, promoEnds: ends), debt('other', 100000, 20, 2500)],
        start: dec,
        monthlyCents: 40000,
      );
      expect(p.first!.pays['promo']!.reason, PayReason.promo);
      expect(p.first!.pays['promo']!.interestCents, 0);
      expect(p.paidOffIn['promo']!.compareTo(ends), lessThanOrEqualTo(0));
      // Avalanche alone would have put everything on the 20% card first.
      expect(p.first!.pays['other']!.cents, greaterThan(2500));
    });

    test('deferred interest comes first, and missing it charges the back interest', () {
      final ends = dec.plus(3);
      final deferred = debt('store', 100000, 26, 2500, promoApr: 0, promoEnds: ends, deferred: true);
      final plain = debt('store', 100000, 26, 2500, promoApr: 0, promoEnds: ends);
      final regular = debt('promo', 100000, 0, 2500, promoApr: 0, promoEnds: dec.plus(1));

      final p = simulate([deferred, regular], start: dec, monthlyCents: 30000);
      expect(p.first!.pays['store']!.cents, greaterThan(p.first!.pays['promo']!.cents - 50000));
      expect(p.first!.pays['store']!.reason, PayReason.promo);

      // Too little to clear it: the deferred card gets the back interest.
      final missedDeferred = simulate([deferred], start: dec, monthlyCents: 0, minimumsOnly: true);
      final missedPlain = simulate([plain], start: dec, monthlyCents: 0, minimumsOnly: true);
      final after = ends.plus(1);
      int interestIn(PayoffPlan x, Month m) => x.months.firstWhere((pm) => pm.month == m).interestCents;
      expect(interestIn(missedDeferred, after), greaterThan(interestIn(missedPlain, after)));
      expect(missedDeferred.totalInterestCents, greaterThan(missedPlain.totalInterestCents));
    });

    test('part of the balance on a promo rate', () {
      final p = simulate(
        [debt('c', 200000, 24, 4000, promoApr: 0, promoEnds: dec.plus(11), promoBalance: 100000)],
        start: dec,
        monthlyCents: 0,
      );
      expect(p.first!.pays['c']!.interestCents, 2000); // 2% of the $1,000 not on promo
    });

    test('loans with a prepayment penalty stay at the minimum while anything else is owed', () {
      final p = simulate(
        [debt('loan', 1000000, 15, 20000, card: false, penalty: true), debt('card', 200000, 10, 5000)],
        start: dec,
        monthlyCents: 80000,
      );
      expect(p.first!.pays['loan']!.cents, 20000);
      expect(p.first!.pays['loan']!.reason, PayReason.penalty);
      expect(p.first!.pays['card']!.cents, 60000);
      final cardDone = p.paidOffIn['card']!;
      final after = p.months.firstWhere((m) => m.month.compareTo(cardDone) > 0);
      expect(after.pays['loan']!.cents, greaterThan(20000));
    });

    test('credit-score mode brings high-utilization cards under 30% first', () {
      final debts = [debt('maxed', 450000, 10, 5000, limit: 500000), debt('pricey', 100000, 29, 3000, limit: 1000000)];
      final normal = simulate(debts, start: dec, monthlyCents: 100000);
      final score = simulate(debts, start: dec, monthlyCents: 100000, creditScore: true);
      expect(normal.first!.pays['pricey']!.reason, PayReason.extra);
      expect(score.first!.pays['maxed']!.reason, PayReason.utilization);
      expect(score.first!.pays['maxed']!.cents, greaterThan(normal.first!.pays['maxed']!.cents));
    });

    test('a windfall shortens the plan', () {
      final debts = [debt('a', 500000, 20, 10000)];
      final base = simulate(debts, start: dec, monthlyCents: 20000);
      final more = simulate(
        debts,
        start: dec,
        monthlyCents: 20000,
        windfalls: [Windfall(month: dec.plus(3), cents: 200000)],
      );
      expect(more.months.length, lessThan(base.months.length));
      expect(more.months[3].windfallCents, 200000);
      expect(more.months[3].paidCents, 220000);
    });

    test('payments that never catch up with interest', () {
      final p = simulate([debt('a', 1000000, 30, 10000)], start: dec, monthlyCents: 0);
      expect(p.finished, isFalse);
      expect(p.debtFree, isNull);
    });

    test('missing rate or minimum are assumed and flagged', () {
      const a = Account(id: 'x', name: 'Card', type: AccountType.creditCard, balanceCents: 100000);
      final d = Debt.of(a, today);
      expect([d.apr, d.aprAssumed, d.minAssumed], [assumedCardApr, true, true]);
      expect(d.minCents, 3000); // 1% ($10) + a month's interest at 24% ($20)
    });

    test('windfall storage', () {
      final w = Windfall.fromMap(Windfall(month: Month(2027, 4), cents: 150000, note: 'Tax refund').toMap())!;
      expect([w.month, w.cents, w.note], [Month(2027, 4), 150000, 'Tax refund']);
      expect(Windfall.fromMap({'month': 'soon', 'cents': 5}), isNull);
      final p = UserPrefs.fromMap(
        UserPrefs(
          debtMonthlyCents: 90000,
          debtStrategy: Strategy.snowball,
          creditScoreMode: true,
          windfalls: [w],
        ).toMap(),
      );
      expect(
        [p.debtMonthlyCents, p.debtStrategy, p.creditScoreMode, p.windfalls.length],
        [90000, Strategy.snowball, true, 1],
      );
    });
  });

  group('this cycle', () {
    test('cycle runs from the day after the last due date', () {
      expect(currentCycle(visa, today), (DateTime(2026, 11, 29), DateTime(2026, 12, 28)));
      expect(currentCycle(store, today), (DateTime(2026, 12, 11), DateTime(2027, 1, 10)));
      const noDue = Account(id: 'n', name: 'n', type: AccountType.creditCard, balanceCents: 1);
      expect(currentCycle(noDue, today), (DateTime(2026, 12), null));
      // Due on the 31st, short month before.
      final (from, due) = currentCycle(visa.copyWith().copyWithDue(31), DateTime(2027, 3, 5));
      expect([from, due], [DateTime(2027, 3, 1), DateTime(2027, 3, 31)]);
    });

    test('payments that posted this cycle count; refunds and older payments do not', () {
      final txns = [
        cardPayment('visa', DateTime(2026, 12, 15), 5000),
        cardPayment('visa', DateTime(2026, 11, 20), 9999), // last cycle
        txn('visa', DateTime(2026, 12, 16), -2000, pfc: 'GENERAL_MERCHANDISE'), // refund
        cardPayment('store', DateTime(2026, 12, 15), 7000),
      ];
      expect(paidThisCycle(visa, txns, cz, today), 5000);
      expect(paidThisCycle(store, txns, cz, today), 7000);
      // No transactions: the bank's last payment is used.
      final manual = store.copyWithLastPayment(DateTime(2026, 12, 12), 3000);
      expect(paidThisCycle(manual, const [], cz, today), 3000);
    });

    test('the plan for this month, with payments ticked off and warnings', () {
      final txns = [
        cardPayment('visa', DateTime(2026, 12, 15), 10000),
        txn('visa', DateTime(2026, 12, 18), 4500, pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_RESTAURANT'),
      ];
      final plan = DebtPlan.of(
        accounts: [visa, store, checking],
        txns: txns,
        cz: cz,
        prefs: const UserPrefs(debtMonthlyCents: 50000),
        today: today,
      );
      expect(plan.debts.map((d) => d.id), ['visa', 'store']);
      // The $100 already paid is added back, so the cycle starts at $5,100.
      expect(plan.debts.first.balanceCents, 510000);
      final v = plan.rows.firstWhere((r) => r.account.id == 'visa');
      expect(v.plannedCents, 45000);
      expect(v.paidCents, 10000);
      expect(v.leftCents, 35000);
      expect(v.done, isFalse);
      expect(v.warnings.single, contains('no grace period'));
      final s = plan.rows.firstWhere((r) => r.account.id == 'store');
      expect(s.plannedCents, 5000);
      expect(plan.thisMonthCents, 50000);
      expect(plan.leftThisMonthCents, 40000);
      expect(plan.rows.first.account.id, 'visa'); // due first
      expect(plan.other.totalInterestCents, greaterThan(plan.plan.totalInterestCents));
      expect(plan.warnings, isEmpty);
    });

    test('credit-score mode: pay by the statement close date', () {
      final plan = DebtPlan.of(
        accounts: [visa],
        txns: const [],
        cz: cz,
        prefs: const UserPrefs(creditScoreMode: true),
        today: today,
      );
      expect(plan.rows.single.payBy, DateTime(2026, 12, 24));
    });

    test('warns when the amount is below the minimums', () {
      final plan = DebtPlan.of(
        accounts: [visa, store],
        txns: const [],
        cz: cz,
        prefs: const UserPrefs(debtMonthlyCents: 100),
        today: today,
      );
      expect(plan.warnings.single, contains('less than the minimums'));
    });
  });

  testWidgets('debt plan screen: date, rows, strategy, amount, what-if and windfalls', (tester) async {
    final repo = MemoryRepository(
      accounts: [visa, store, checking],
      categories: cats,
      transactions: [cardPayment('store', DateTime(2026, 12, 12), 5000)],
      prefs: const UserPrefs(debtMonthlyCents: 50000),
    );
    await pump(tester, repo, DebtPlanScreen(today: today));

    expect(find.byKey(const Key('debtFree')), findsOneWidget);
    expect(find.textContaining('Smallest balance first would cost'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('row_store')), matching: find.text('Paid')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('row_visa')), matching: find.textContaining('Due Dec 28, in 7 days')),
      findsOneWidget,
    );
    expect(find.text(r'This month: $500'), findsOneWidget);

    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const Key('strategy')), 200, scrollable: scroll);
    await tester.ensureVisible(find.byKey(const Key('strategy')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byKey(const Key('strategy')), matching: find.text('Smallest balance first')),
    );
    await tester.pumpAndSettle();
    expect(repo.prefs.debtStrategy, Strategy.snowball);

    await tester.scrollUntilVisible(find.byKey(const Key('monthlyAmount')), -200, scrollable: scroll);
    await tester.tap(find.byKey(const Key('monthlyAmount')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('monthlyField')), '800');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.prefs.debtMonthlyCents, 80000);
    expect(repo.prefs.debtStrategy, Strategy.snowball); // kept

    await tester.scrollUntilVisible(find.byKey(const Key('whatIf')), 200, scrollable: scroll);
    await tester.tap(find.byKey(const Key('whatIf'))); // the middle: +$1,000
    await tester.pumpAndSettle();
    final whatIf = tester.widget<Text>(find.byKey(const Key('whatIfResult'))).data!;
    expect(whatIf, startsWith(r'+$1,000/month ($1,800 in all): debt-free'));
    expect(whatIf, contains('sooner'));
    expect(whatIf, contains('less interest'));
    await tester.tap(find.text(r'Use $1,800/month'));
    await tester.pumpAndSettle();
    expect(repo.prefs.debtMonthlyCents, 180000);

    await tester.scrollUntilVisible(find.byKey(const Key('addWindfall')), 200, scrollable: scroll);
    await tester.tap(find.byKey(const Key('addWindfall')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('windfallAmount')), '1500');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(repo.prefs.windfalls.single.cents, 150000);
    expect(repo.prefs.windfalls.single.month, dec);

    await tester.scrollUntilVisible(find.byKey(const Key('openSchedule')), 200, scrollable: scroll);
    await tester.tap(find.byKey(const Key('openSchedule')));
    await tester.pumpAndSettle();
    expect(find.text('Dec 2026'), findsOneWidget);
    expect(find.textContaining('Includes a one-time'), findsOneWidget);
  });

  testWidgets('home shows what to pay this month and the payoff date', (tester) async {
    final repo = MemoryRepository(accounts: [visa, store, checking], categories: cats);
    var opened = false;
    await pump(tester, repo, HomeScreen(today: today, onOpenPlan: () => opened = true));
    final card = find.byKey(const Key('homePlan'));
    expect(find.descendant(of: card, matching: find.text(r'Pay $150 toward debt this month')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('Next: Visa \$100 by Dec 28')), findsOneWidget);
    await tester.tap(card);
    expect(opened, isTrue);
  });
}

extension on Account {
  Account copyWithDue(int day) => Account(id: id, name: name, type: type, balanceCents: balanceCents, dueDay: day);

  Account copyWithLastPayment(DateTime date, int cents) => Account(
    id: id,
    name: name,
    type: type,
    balanceCents: balanceCents,
    dueDay: dueDay,
    lastPaymentDate: date,
    lastPaymentCents: cents,
  );
}
