import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/consolidation.dart';
import 'package:debt_ridder/logic/credit_score.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/logic/payoff.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/credit_score.dart';
import 'package:debt_ridder/screens/consolidation_screen.dart';
import 'package:debt_ridder/screens/credit_score_screen.dart';
import 'package:debt_ridder/screens/debt_plan_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 21);
final jan = Month(2027, 1);

Debt card(String id, int dollars, double apr, {int min = 30000}) =>
    Debt(id: id, name: id, isCard: true, balanceCents: dollars * 100, apr: apr, minCents: min);

const visa = Account(
  id: 'visa',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 400000,
  creditLimitCents: 1000000,
  apr: 27.99,
  minPaymentCents: 12000,
  dueDay: 28,
);
const amex = Account(
  id: 'amex',
  name: 'Amex',
  type: AccountType.creditCard,
  balanceCents: 600000,
  creditLimitCents: 1000000,
  apr: 19.99,
  minPaymentCents: 15000,
  dueDay: 15,
);
const car = Account(
  id: 'car',
  name: 'Car loan',
  type: AccountType.autoLoan,
  balanceCents: 1500000,
  apr: 6.5,
  minPaymentCents: 40000,
  dueDay: 5,
);

CreditScore score(int year, int month, int s, {String source = 'Experian FICO 8'}) =>
    CreditScore(month: Month(year, month), score: s, source: source);

Future<(FinanceData, MemoryRepository)> pump(
  WidgetTester tester,
  Widget screen, {
  List<CreditScore> scores = const [],
}) async {
  tester.view.physicalSize = const Size(1440, 3088);
  tester.view.devicePixelRatio = 3.5;
  addTearDown(tester.view.reset);
  final repo = MemoryRepository(accounts: const [visa, amex, car], categories: defaultCategories, creditScores: scores);
  final data = FinanceData(repo, clock: () => today);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(data: data, child: screen),
    ),
  );
  await tester.pumpAndSettle();
  return (data, repo);
}

void main() {
  group('credit score', () {
    test('bands', () {
      expect(ScoreBand.of(579), ScoreBand.poor);
      expect(ScoreBand.of(580), ScoreBand.fair);
      expect(ScoreBand.of(669), ScoreBand.fair);
      expect(ScoreBand.of(670), ScoreBand.good);
      expect(ScoreBand.of(740), ScoreBand.veryGood);
      expect(ScoreBand.of(850), ScoreBand.exceptional);
      expect(ScoreBand.good.next, ScoreBand.veryGood);
      expect(ScoreBand.exceptional.next, isNull);
    });

    test('history: change, a year\'s change, and whether this month is due', () {
      final h = ScoreHistory([score(2026, 12, 702), score(2025, 11, 650), score(2026, 6, 680), score(2026, 11, 690)]);
      expect(h.latest!.score, 702);
      expect(h.change, 12);
      expect(
        h.yearChange,
        22,
        reason: 'Dec 2026 against Nov 2025 isn\'t in the year; Jun 2026 (680) is the oldest in it',
      );
      expect(h.dueFor(today), isFalse);
      expect(h.dueFor(DateTime(2027, 1, 2)), isTrue);
      expect(ScoreHistory([score(2026, 12, 700)]).change, isNull);
      expect(ScoreHistory([]).dueFor(today), isTrue);
    });

    test('typed scores and saving', () {
      expect(parseScore(' 742 '), 742);
      expect(parseScore('299'), isNull);
      expect(parseScore('851'), isNull);
      expect(parseScore('abc'), isNull);
      final s = CreditScore(month: Month(2026, 12), score: 742, source: 'Credit Karma', utilization: 0.34);
      final back = CreditScore.fromMap(s.id, s.toMap())!;
      expect((back.month, back.score, back.source, back.utilization), (Month(2026, 12), 742, 'Credit Karma', 0.34));
      expect(CreditScore.fromMap('nope', s.toMap()), isNull);
    });

    test('tip follows credit used', () {
      expect(ScoreHistory.tip(0.45), contains('over 30%'));
      expect(ScoreHistory.tip(0.2), contains('under 30%'));
      expect(ScoreHistory.tip(0.05), contains('under 10%'));
      expect(ScoreHistory.tip(null), contains('card limits'));
    });

    testWidgets('adding this month\'s score saves it with credit used', (tester) async {
      final (_, repo) = await pump(tester, CreditScoreScreen(today: today), scores: [score(2026, 11, 700)]);
      expect(find.text('Add December\'s score'), findsOneWidget);
      await tester.tap(find.byKey(const Key('addScore')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('scoreField')), '1000');
      await tester.pump();
      expect(find.text('Between 300 and 850'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('scoreField')), '712');
      await tester.pump();
      await tester.tap(find.byKey(const Key('saveScore')));
      await tester.pumpAndSettle();

      final saved = repo.creditScores['2026-12']!;
      expect(saved.score, 712);
      expect(saved.source, 'Experian FICO 8', reason: 'the last source is offered again');
      expect(saved.utilization, 0.5, reason: r'$10,000 of $20,000 in card limits');
      expect(find.byKey(const Key('latestScore')), findsOneWidget);
      expect(find.text('712'), findsWidgets);
      expect(find.text('+12 points since Nov'), findsOneWidget);
      expect(find.text('28 points to Very good (740)'), findsOneWidget);
      expect(find.text('Add a score'), findsOneWidget);
    });

    testWidgets('an entry can be deleted', (tester) async {
      final (_, repo) = await pump(tester, CreditScoreScreen(today: today), scores: [score(2026, 12, 700)]);
      await tester.tap(find.byKey(const Key('score_2026-12')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(repo.creditScores, isEmpty);
    });

    testWidgets('Home asks for this month\'s score, then shows it', (tester) async {
      final (_, repo) = await pump(tester, HomeScreen(today: today));
      final tile = find.byKey(const Key('homeCreditScore'));
      await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: tile, matching: find.text('Add December\'s score')), findsOneWidget);
      await repo.saveCreditScore(score(2026, 11, 690));
      await repo.saveCreditScore(score(2026, 12, 701));
      await tester.pumpAndSettle();
      expect(find.descendant(of: tile, matching: find.text('701')), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.text('Good · +11 since last')), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(CreditScoreScreen), findsOneWidget);
    });
  });

  group('balance transfer and consolidation', () {
    test('loan payments', () {
      expect(loanPaymentCents(1000000, 12, 36), 33215);
      expect(loanPaymentCents(360000, 0, 36), 10000);
    });

    test('a 0% transfer beats a 24% card; the loan sits between', () {
      final c = compareConsolidation([card('visa', 10000, 24)], start: jan, monthlyCents: 50000);
      expect(c.totalCents, 1000000);
      expect(c.transfer.feeCents, 30000, reason: '3% of \$10,000');
      expect(c.loan.feeCents, 1030928 - 1000000, reason: 'a loan of \$10,309.28 pays out \$10,000 after 3%');
      expect(c.current.finished && c.transfer.finished && c.loan.finished, isTrue);
      expect(c.cheapest, same(c.transfer));
      expect(c.transfer.costCents, lessThan(c.loan.costCents));
      expect(c.loan.costCents, lessThan(c.current.costCents));
      expect(c.savingsOf(c.transfer), greaterThan(0));
      expect(c.transfer.notes.join(' '), contains('To clear it before the 0% rate ends'));
      expect(
        c.transfer.notes.join(' '),
        contains('still on it when the promo ends'),
        reason: r'$500 × 18 months is less than $10,300',
      );
      expect(c.loan.notes.first, startsWith(r'Pays $342/month for 36 months'));
      expect(c.loan.debtFree!.compareTo(jan.plus(35)), lessThan(0), reason: r'$500 a month pays it off early');
    });

    test('paying enough clears the transfer before the promo ends', () {
      final c = compareConsolidation([card('visa', 9000, 24)], start: jan, monthlyCents: 60000);
      expect(c.transfer.interestCents, 0);
      expect(c.transfer.notes.join(' '), isNot(contains('still on it')));
    });

    test('every option pays the same each month, raised to what any of them needs', () {
      final c = compareConsolidation(
        [card('visa', 4000, 27.99, min: 12000), card('amex', 6000, 19.99, min: 15000)],
        start: jan,
        monthlyCents: 27000,
        transfer: const TransferOffer(promoApr: 30),
      );
      expect(c.monthlyCents, greaterThan(27000), reason: 'the new card\'s minimum is more than the two minimums');
      for (final o in c.all) {
        expect(o.firstPaymentCents, c.monthlyCents, reason: o.title);
      }
      expect(c.transfer.costCents, greaterThan(c.current.costCents), reason: 'a 30% "promo" can\'t win');
    });

    test('a limit moves the highest rates first and leaves the rest', () {
      final c = compareConsolidation(
        [card('a', 4000, 29), card('b', 6000, 19)],
        start: jan,
        monthlyCents: 80000,
        transfer: const TransferOffer(limitCents: 515000),
      );
      expect(c.transfer.feeCents, 15000);
      final first = c.transfer.plan.first!.pays;
      expect(first.keys.toSet(), {'transfer', 'b'}, reason: 'card a moved whole, b in part');
      expect(c.transfer.notes.first, contains(r'$5,000 stays where it is'));
    });

    test('a loan payment above what goes to these debts is pointed out', () {
      final c = compareConsolidation(
        [card('visa', 10000, 24)],
        start: jan,
        monthlyCents: 30000,
        loan: const LoanOffer(apr: 10, termMonths: 24, feePercent: 0),
      );
      expect(c.loan.feeCents, 0);
      expect(c.loan.notes.join(' '), contains('a month more than you put toward these now'));
    });

    testWidgets('the calculator opens from the plan and follows the inputs', (tester) async {
      await pump(tester, DebtPlanScreen(today: today));
      await tester.tap(find.byKey(const Key('openConsolidation')));
      await tester.pumpAndSettle();
      expect(find.byType(ConsolidationScreen), findsOneWidget);

      // Cards are chosen to start with; the car loan isn't.
      final carBox = tester.widget<CheckboxListTile>(find.byKey(const Key('choose_car')));
      expect(carBox.value, isFalse);
      final list = find.byType(Scrollable).first;
      final results = find.text(r'Paying off $10,000');
      await tester.scrollUntilVisible(results, 300, scrollable: list);
      expect(results, findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const Key('option_Consolidation loan')), 300, scrollable: list);
      expect(find.text('Cheapest'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('promoApr')), -300, scrollable: list);
      await tester.enterText(find.byKey(const Key('promoApr')), '30');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('savings_Balance transfer')), 300, scrollable: list);
      expect(
        tester.widget<Text>(find.byKey(const Key('savings_Balance transfer'))).data,
        startsWith('Costs'),
        reason: 'a 30% "promo" plus a fee costs more',
      );

      await tester.scrollUntilVisible(find.byKey(const Key('choose_visa')), -300, scrollable: list);
      await tester.tap(find.byKey(const Key('choose_visa')));
      await tester.tap(find.byKey(const Key('choose_amex')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Paying off'), findsNothing);
    });
  });
}
