import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/csv.dart';
import 'package:debt_ridder/logic/debt_plan.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/logic/net_worth.dart';
import 'package:debt_ridder/logic/review.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/models/txn_edit.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/screens/reports_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 21);
final cats = defaultCategories;
var _n = 0;

Txn txn(DateTime date, int cents, String name, {String account = 'chk', required String pfc, String? detail}) => Txn(
  id: 'r${_n++}',
  accountId: account,
  amountCents: cents,
  date: date,
  name: name,
  pfcPrimary: pfc,
  pfcDetailed: detail,
);

Txn pay(DateTime d) => txn(d, -200000, 'ACME PAYROLL', pfc: 'INCOME', detail: 'INCOME_WAGES');
Txn groceries(DateTime d, int c) => txn(d, c, 'KROGER', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_GROCERIES');
Txn dining(DateTime d, int c) => txn(d, c, 'CHIPOTLE', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_RESTAURANT');
Txn shopping(DateTime d, int c) => txn(d, c, 'TARGET', pfc: 'GENERAL_MERCHANDISE');

/// June–December: paid $2,000 on the 1st and 15th; $400 groceries a month;
/// dining $100 a month until November ($350); shopping $300 until
/// November ($50); in November $25 interest on the Visa and a $100 payment.
final txns = <Txn>[
  for (var m = 6; m <= 12; m++) ...[pay(DateTime(2026, m, 1)), pay(DateTime(2026, m, 15))],
  for (var m = 6; m <= 11; m++) groceries(DateTime(2026, m, 10), 40000),
  for (var m = 6; m <= 10; m++) ...[dining(DateTime(2026, m, 12), 10000), shopping(DateTime(2026, m, 20), 30000)],
  dining(DateTime(2026, 11, 12), 35000),
  shopping(DateTime(2026, 11, 20), 5000),
  txn(
    DateTime(2026, 11, 28),
    2500,
    'INTEREST CHARGE',
    account: 'visa',
    pfc: 'BANK_FEES',
    detail: 'BANK_FEES_INTEREST_CHARGE',
  ),
  txn(DateTime(2026, 11, 25), 10000, 'VISA PAYMENT', pfc: 'LOAN_PAYMENTS', detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'),
  txn(
    DateTime(2026, 11, 25),
    -10000,
    'PAYMENT THANK YOU',
    account: 'visa',
    pfc: 'LOAN_PAYMENTS',
    detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT',
  ),
  groceries(DateTime(2026, 12, 10), 12000),
];

const checking = Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 300000, mask: '1234');
const visa = Account(
  id: 'visa',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 50000,
  apr: 25,
  minPaymentCents: 4000,
  dueDay: 28,
);
const accounts = [checking, visa];
final budgets = {
  'dining': const Budget(categoryId: 'dining', limitCents: 30000),
  'groceries': const Budget(categoryId: 'groceries', limitCents: 50000),
};

Categorizer cz([Map<String, TxnEdit> edits = const {}]) => Categorizer(categories: cats, rules: const [], edits: edits);
final report = MonthlyReport.of(cz(), txns, today);
final history = netWorthHistory(accounts: accounts, txns: txns, snapshots: const {}, today: today);
final nov = Month(2026, 11);

class FakeShare {
  final calls = <(String, String)>[];
  Future<void> call(String name, String csv) async => calls.add((name, csv));
}

Future<void> pump(WidgetTester tester, Widget screen, {List<Budget> budgetList = const []}) async {
  tester.view.physicalSize = const Size(1440, 3088);
  tester.view.devicePixelRatio = 3.5;
  addTearDown(tester.view.reset);
  final repo = MemoryRepository(accounts: accounts, categories: cats, transactions: txns, budgets: budgetList);
  final data = FinanceData(repo);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(data: data, child: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('monthly review', () {
    test('totals against the usual month, biggest changes, budgets, debt', () {
      final r = MonthlyReview.of(report: report, cz: cz(), month: nov, budgets: budgets, history: history);
      expect(r.partial, isFalse);
      expect(r.incomeCents, 400000);
      expect(r.spentCents, 40000 + 35000 + 5000 + 2500);
      expect(r.leftCents, 317500);
      expect(r.savingsRate, closeTo(0.79, 0.01));
      expect(r.monthsAveraged, 5, reason: 'June through October');
      expect(r.averageSpentCents, 80000);
      expect(r.averageIncomeCents, 400000);
      expect([for (final c in r.ups) (c.categoryId, c.diffCents)], [('dining', 25000), ('interest_fees', 2500)]);
      expect([for (final c in r.downs) (c.categoryId, c.diffCents)], [('shopping', -25000)]);
      expect(r.topCategories.first, ('groceries', 40000));
      expect([for (final b in r.budgets) (b.categoryId, b.kept)], [('dining', false), ('groceries', true)]);
      expect(r.budgetsKept, 1);
      expect(r.interestCents, 2500);
      expect(r.owedChangeCents, -7500, reason: '\$100 paid, \$25 interest charged');
      expect(r.netWorthChangeCents, isNotNull);
    });

    test('this month is marked as so far; an empty month is empty', () {
      expect(MonthlyReview.of(report: report, cz: cz(), month: Month(2026, 12)).partial, isTrue);
      expect(MonthlyReview.of(report: report, cz: cz(), month: Month(2026, 1)).isEmpty, isTrue);
    });

    test('money flow: both sides add up', () {
      final f = moneyFlow(report, cz(), nov, owedChangeCents: -7500);
      expect([for (final p in f.sources) (p.label, p.cents)], [('Paycheck', 400000)]);
      expect(
        [for (final p in f.uses) (p.label, p.cents)],
        [
          ('Essentials', 40000),
          ('Lifestyle', 40000),
          ('Interest & fees', 2500),
          ('Paid down debt', 7500),
          ('Left over', 310000),
        ],
      );
      expect(f.uses.fold(0, (s, p) => s + p.cents), f.totalCents);

      final short = MonthlyReport.of(cz(), [
        pay(DateTime(2026, 11, 1)),
        shopping(DateTime(2026, 11, 3), 250000),
      ], today);
      final g = moneyFlow(short, cz(), nov);
      expect(
        [for (final p in g.sources) (p.label, p.cents)],
        [('Paycheck', 200000), ('From savings or new debt', 50000)],
      );
      expect(g.uses.single.cents, 250000);
    });

    test('trends', () {
      final totals = monthTotals(report, 7);
      expect(totals.first.month, Month(2026, 6));
      expect(totals.last.spentCents, 12000);
      final t = categoryTrends(report, cz());
      final d = t.firstWhere((x) => x.categoryId == 'dining');
      expect(d.months, [10000, 10000, 10000, 10000, 10000, 35000]);
      expect(d.lastVsAverage, closeTo(2.5, 0.001));
      expect(t.first.categoryId, 'groceries');
      expect(t.any((x) => x.categoryId == 'paycheck'), isFalse);
    });

    test('debt-free countdown', () {
      expect(monthsLeftText(27), '2 years, 3 months');
      expect(monthsLeftText(12), '1 year');
      expect(monthsLeftText(5), '5 months');
      expect(monthsLeftText(1), 'this month');
      expect(monthsLeftText(null), 'not yet on track');
      final plan = DebtPlan.of(
        accounts: accounts,
        txns: txns,
        cz: cz(),
        prefs: const UserPrefs(debtMonthlyCents: 10000),
        today: today,
      );
      final c = DebtCountdown.of(plan, history, today);
      expect(c.owedCents, 50000);
      expect(c.peakOwedCents, 57500);
      expect(c.paidShare, closeTo(7500 / 57500, 0.0001));
      expect(c.debtFree, plan.plan.debtFree);
      expect(c.monthsLeft, Month(2026, 12).monthsUntil(plan.plan.debtFree!) + 1);
    });
  });

  group('CSV', () {
    test('cells, numbers and formulas', () {
      expect(csvDollars(-1250), '-12.50');
      expect(csvDollars(5), '0.05');
      expect(csvCell('Joe\'s, "best"'), '"Joe\'s, ""best"""');
      expect(csvCell('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
      expect(csvCell('-12.50'), '-12.50');
      expect(csvCell('-SAFEWAY'), "'-SAFEWAY");
    });

    test('transactions: one row per split, money in positive', () {
      final split = txns.firstWhere((t) => t.name == 'TARGET' && t.date.month == 11);
      final edits = {
        split.id: TxnEdit(
          txnId: split.id,
          rename: 'Target, run',
          splits: const [TxnSplit('groceries', 3000), TxnSplit('shopping', 2000)],
        ),
      };
      final csv = transactionsCsv(
        txns: txns,
        cz: cz(edits),
        accounts: {for (final a in accounts) a.id: a},
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30),
      );
      final lines = csv.trimRight().split('\r\n');
      expect(lines.first, 'Date,Description,Bank description,Amount,Category,Group,Account,Pending');
      expect(
        lines.length,
        1 + 2 + 1 + 1 + 2 + 3,
        reason: 'header, 2 paychecks, groceries, dining, 2 split rows, 3 card rows',
      );
      expect(lines, contains('2026-11-20,"Target, run",TARGET,-30.00,Groceries,Essentials,Checking ··1234,'));
      expect(lines, contains('2026-11-20,"Target, run",TARGET,-20.00,Shopping,Lifestyle,Checking ··1234,'));
      expect(lines, contains('2026-11-15,ACME PAYROLL,ACME PAYROLL,2000.00,Paycheck,Income,Checking ··1234,'));
      expect(lines[1].startsWith('2026-11-28'), isTrue, reason: 'newest first');
    });

    test('monthly totals', () {
      final csv = monthlyCsv(report: report, cz: cz(), months: [Month(2026, 10), nov]);
      final lines = csv.trimRight().split('\r\n');
      expect(lines.first, 'Category,Group,2026-10,2026-11');
      expect(lines, contains('Dining out,Lifestyle,100.00,350.00'));
      expect(lines, contains('Paycheck,Income,4000.00,4000.00'));
      expect(lines, contains('Total income,,4000.00,4000.00'));
      expect(lines.last, 'Total spending,,800.00,825.00');
    });
  });

  group('screens', () {
    testWidgets('review: last month by default, month picker, export', (tester) async {
      final share = FakeShare();
      await pump(
        tester,
        ReportsScreen(today: today, share: share.call),
        budgetList: budgets.values.toList(),
      );
      expect(find.text('November 2026'), findsOneWidget);
      final summary = find.byKey(const Key('reviewSummary'));
      expect(find.descendant(of: summary, matching: find.text(r'$3,175')), findsOneWidget);
      expect(find.descendant(of: summary, matching: find.textContaining(r'$25 more than usual')), findsOneWidget);
      expect(find.byKey(const Key('countdown')), findsOneWidget);
      final budgetsHeader = find.text('Budgets: kept 1 of 2');
      await tester.scrollUntilVisible(
        budgetsHeader,
        300,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );
      expect(budgetsHeader, findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('prevMonth')),
        -300,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );

      await tester.ensureVisible(find.byKey(const Key('prevMonth')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('prevMonth')));
      await tester.pumpAndSettle();
      expect(find.text('October 2026'), findsOneWidget);

      await tester.tap(find.byKey(const Key('exportCsv')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export_monthly')));
      await tester.pumpAndSettle();
      expect(share.calls.single.$1, 'debt-ridder-monthly-totals-2026-12-21.csv');
      expect(share.calls.single.$2, contains('Dining out'));
    });

    testWidgets('trends and flow tabs', (tester) async {
      await pump(tester, ReportsScreen(today: today, share: FakeShare().call));
      await tester.tap(find.text('Trends'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trend_dining')), findsOneWidget);
      expect(find.byKey(const Key('trendAverages')), findsOneWidget);
      await tester.tap(find.text('Flow'));
      await tester.pumpAndSettle();
      final parts = find.byKey(const Key('flowParts'));
      expect(find.descendant(of: parts, matching: find.text('Paid down debt')), findsOneWidget);
      expect(find.descendant(of: parts, matching: find.text(r'$75')), findsOneWidget);
      expect(find.byKey(const Key('flowChart')), findsOneWidget);
    });

    testWidgets('home: last month\'s review early in the month, and the Reports button', (tester) async {
      await pump(tester, HomeScreen(today: DateTime(2026, 12, 5)));
      final card = find.byKey(const Key('homeReview'));
      expect(find.descendant(of: card, matching: find.text('Your November review')), findsOneWidget);
      expect(find.byKey(const Key('openReports')), findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(ReportsScreen), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
    });

    testWidgets('home: no review card later in the month', (tester) async {
      await pump(tester, HomeScreen(today: today));
      expect(find.byKey(const Key('homeReview')), findsNothing);
    });
  });
}
