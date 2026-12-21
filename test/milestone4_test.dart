import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/income.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/models/income_override.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/models/txn_edit.dart';
import 'package:debt_ridder/screens/income_screen.dart';
import 'package:debt_ridder/screens/spending_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Monday.
final today = DateTime(2026, 12, 21);
final cats = defaultCategories;
var _n = 0;

Txn txn(DateTime date, int cents, {String name = 'Thing', String? pfc, String? detail, bool pending = false}) => Txn(
  id: 'x${_n++}',
  accountId: 'chk',
  amountCents: cents,
  date: date,
  name: name,
  pfcPrimary: pfc,
  pfcDetailed: detail,
  pending: pending,
);

Txn grocery(DateTime d, int cents) =>
    txn(d, cents, name: 'Kroger', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_GROCERIES');
Txn dining(DateTime d, int cents) =>
    txn(d, cents, name: 'Chipotle', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_RESTAURANT');
Txn pay(DateTime d, int cents, {String name = 'ACME CORP DES:PAYROLL ID:4471 PPD'}) =>
    txn(d, -cents, name: name, pfc: 'INCOME', detail: 'INCOME_WAGES');

Categorizer cz([List<TxnEdit> edits = const []]) =>
    Categorizer(categories: cats, rules: const [], edits: {for (final e in edits) e.txnId: e});

/// Every other Friday back from Dec 18, 2026.
List<DateTime> biweekly(int count) => [for (var i = 0; i < count; i++) DateTime(2026, 12, 18 - 14 * i)];

Future<void> pump(WidgetTester tester, MemoryRepository repo, Widget screen) async {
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
}

void main() {
  group('months', () {
    test('arithmetic across years', () {
      expect(Month(2026, 1).plus(-1), Month(2025, 12));
      expect(Month(2026, 12).plus(1), Month(2027, 1));
      expect(Month(2025, 11).monthsUntil(Month(2026, 2)), 3);
      expect(Month(2024, 2).daysInMonth, 29);
      expect(Month.of(DateTime(2026, 12, 21)).toString(), '2026-12');
    });
  });

  group('monthly report', () {
    // History starts Aug 20 (partial), so whole months are Sep, Oct, Nov.
    final txns = [
      grocery(DateTime(2026, 8, 20), 9900),
      grocery(DateTime(2026, 9, 5), 30000),
      grocery(DateTime(2026, 10, 5), 20000),
      grocery(DateTime(2026, 11, 5), 40000),
      grocery(DateTime(2026, 11, 20), -1000), // refund
      grocery(DateTime(2026, 12, 2), 12345),
      dining(DateTime(2026, 11, 8), 5000),
      pay(DateTime(2026, 11, 13), 200000),
      txn(DateTime(2026, 11, 14), 50000, pfc: 'LOAN_PAYMENTS', detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'),
    ];

    test('this month, last month, last 3 months and average per category', () {
      final r = MonthlyReport.of(cz(), txns, today);
      expect(r.firstMonth, Month(2026, 8));
      expect(r.firstFullMonth, Month(2026, 9));
      expect(r.fullMonths(), [Month(2026, 11), Month(2026, 10), Month(2026, 9)]);

      final g = r.stats('groceries');
      expect(g.thisMonthCents, 12345);
      expect(g.lastMonthCents, 39000);
      expect(g.last3MonthsCents, 30000 + 20000 + 39000);
      expect(g.monthsInLast3, 3);
      expect(g.averageCents, 29667); // 89000 / 3
      expect(g.monthsAveraged, 3);

      // Months with nothing count as zero in the average.
      final d = r.stats('dining');
      expect(d.averageCents, 1667);
      expect(d.thisMonthCents, 0);
    });

    test('income vs spending leaves out card payments', () {
      final r = MonthlyReport.of(cz(), txns, today);
      expect(r.spentIn(Month(2026, 11)), 39000 + 5000);
      expect(r.incomeIn(Month(2026, 11)), 200000);
      // Card payments are tracked (for budgets) but aren't spending.
      expect(r.inMonth('card_payment', Month(2026, 11)), 50000);
      expect(r.stats('paycheck').lastMonthCents, 200000);
      expect(r.recentMonths(6), [Month(2026, 8), Month(2026, 9), Month(2026, 10), Month(2026, 11), Month(2026, 12)]);
    });

    test('split parts land in their own categories', () {
      final t = grocery(DateTime(2026, 12, 3), 10000);
      final r = MonthlyReport.of(
        cz([
          TxnEdit(txnId: t.id, splits: const [TxnSplit('groceries', 7000), TxnSplit('shopping', 3000)]),
        ]),
        [t],
        today,
      );
      expect(r.stats('groceries').thisMonthCents, 7000);
      expect(r.stats('shopping').thisMonthCents, 3000);
      expect(r.stats('groceries').averageCents, isNull); // no whole month yet
    });
  });

  group('pay schedule', () {
    test('twice a month in windows (1st-8th, 15th-23rd), with a bonus and an expense refund', () {
      final days = [
        DateTime(2026, 12, 18),
        DateTime(2026, 12, 4),
        DateTime(2026, 11, 6),
        DateTime(2026, 10, 23),
        DateTime(2026, 10, 2),
        DateTime(2026, 9, 16),
        DateTime(2026, 9, 8),
        DateTime(2026, 8, 21),
        DateTime(2026, 8, 1),
      ];
      final list = [
        for (final d in days) pay(d, 210000),
        pay(DateTime(2026, 11, 20), 600000), // paycheck plus bonus
        pay(DateTime(2026, 10, 10), 8500), // expense refund
      ];
      final s = detectIncome(cz(), list, today).sources.single;
      expect(s.schedule, PaySchedule.semimonthly);
      expect(s.typicalCents, 210000);
      expect(s.monthlyCents, 420000);
      expect(s.payments.where((p) => p.extra).map((p) => p.cents), [600000, 8500]);
      expect(s.nextPay, DateTime(2027, 1, 6), reason: 'the latest day it has come lately');
      expect(s.nextPayFrom, DateTime(2027, 1, 2));
      final waiting = detectIncome(cz(), list.where((t) => t.date != DateTime(2026, 12, 18)).toList(), today);
      expect(waiting.sources.single.nextPay, DateTime(2026, 12, 23));
      expect(waiting.sources.single.nextPayFrom, today);
    });

    test('detects each schedule', () {
      expect(detectSchedule(biweekly(6)), PaySchedule.biweekly);
      expect(detectSchedule([for (var i = 0; i < 6; i++) DateTime(2026, 12, 18 - 7 * i)]), PaySchedule.weekly);
      // 15th and last day, paid early on weekends.
      expect(
        detectSchedule([
          DateTime(2026, 12, 15),
          DateTime(2026, 11, 30),
          DateTime(2026, 11, 13),
          DateTime(2026, 10, 30),
          DateTime(2026, 10, 15),
          DateTime(2026, 9, 30),
        ]),
        PaySchedule.semimonthly,
      );
      expect(
        detectSchedule([DateTime(2026, 12, 1), DateTime(2026, 10, 30), DateTime(2026, 10, 1), DateTime(2026, 9, 1)]),
        PaySchedule.monthly,
      );
      expect(
        detectSchedule([DateTime(2026, 12, 1), DateTime(2026, 6, 1), DateTime(2026, 5, 20)]),
        PaySchedule.irregular,
      );
      expect(detectSchedule([DateTime(2026, 12, 1), DateTime(2026, 11, 17)]), PaySchedule.irregular);
    });

    test('next payday', () {
      expect(nextPayDate(PaySchedule.biweekly, biweekly(3), today), DateTime(2027, 1, 1));
      expect(nextPayDate(PaySchedule.weekly, [DateTime(2026, 12, 18)], today), DateTime(2026, 12, 25));
      final semi = [DateTime(2026, 12, 15), DateTime(2026, 11, 30), DateTime(2026, 11, 13), DateTime(2026, 10, 30)];
      expect(nextPayDate(PaySchedule.semimonthly, semi, today), DateTime(2026, 12, 31));
      // Paid early on Fri the 13th for the 15th: the 15th isn't expected again.
      expect(
        nextPayDate(PaySchedule.semimonthly, [DateTime(2026, 11, 13), DateTime(2026, 10, 30)], DateTime(2026, 11, 14)),
        DateTime(2026, 11, 30),
      );
      expect(
        nextPayDate(PaySchedule.monthly, [DateTime(2026, 12, 31), DateTime(2026, 11, 30)], today),
        DateTime(2027, 1, 31),
      );
      expect(nextPayDate(PaySchedule.monthly, [DateTime(2027, 1, 31)], DateTime(2027, 2, 1)), DateTime(2027, 2, 28));
      expect(nextPayDate(PaySchedule.irregular, biweekly(3), today), isNull);
    });

    test('source names group together', () {
      expect(incomeKey('ACME CORP DES:PAYROLL ID:4471 PPD'), 'acme');
      expect(incomeKey('Acme Payroll 12/18'), 'acme');
      expect(incomeKey('STATE OF OHIO TAX REFUND'), 'state_of');
      expect(incomeKey('12345', fallback: 'paycheck'), 'paycheck');
    });
  });

  group('income sources', () {
    final paychecks = [
      for (final (i, d) in biweekly(8).indexed)
        pay(d, i == 3 ? 215000 : 200000, name: i.isEven ? 'ACME CORP DES:PAYROLL ID:1 PPD' : 'Acme Payroll'),
    ];
    final refund = txn(
      DateTime(2026, 4, 2),
      -80000,
      name: 'IRS TREAS 310 TAX REF',
      pfc: 'INCOME',
      detail: 'INCOME_TAX_REFUND',
    );
    final oldJob = [for (var i = 0; i < 4; i++) pay(DateTime(2026, 3, 31 - 7 * i), 50000, name: 'Burger Barn')];

    test('finds the job, its schedule, monthly amount and next paycheck', () {
      final plan = detectIncome(cz(), [...paychecks, refund, ...oldJob, grocery(DateTime(2026, 12, 1), 5000)], today);
      final acme = plan.byKey('acme')!;
      expect(acme.payments, hasLength(8));
      expect(acme.schedule, PaySchedule.biweekly);
      expect(acme.typicalCents, 200000);
      expect(acme.active, isTrue);
      expect(acme.nextPay, DateTime(2027, 1, 1));
      expect(acme.monthlyCents, (200000 * 26 / 12).round());
      expect(plan.nextPaycheck, acme);

      final irs = plan.byKey('irs_treas')!;
      expect(irs.counted, isFalse); // one-off
      final burger = plan.byKey('burger_barn')!;
      expect(burger.active, isFalse); // stopped in March
      expect(burger.nextPay, isNull);
      expect(plan.monthlyCents, acme.monthlyCents);
      expect(plan.sources.first, acme);
    });

    test('pending deposits are left out until they post', () {
      final p = txn(DateTime(2026, 12, 21), -200000, name: 'ACME', pfc: 'INCOME', pending: true);
      expect(detectIncome(cz(), [p], today).sources, isEmpty);
    });

    test('the person can correct a source', () {
      final plan = detectIncome(
        cz(),
        [...paychecks, refund],
        today,
        overrides: {
          'acme': const IncomeOverride(
            key: 'acme',
            name: 'Day job',
            schedule: PaySchedule.semimonthly,
            amountCents: 210000,
          ),
          'irs_treas': const IncomeOverride(key: 'irs_treas', ignored: true),
        },
      );
      final acme = plan.byKey('acme')!;
      expect(acme.name, 'Day job');
      expect(acme.detectedSchedule, PaySchedule.biweekly);
      expect(acme.monthlyCents, 420000);
      expect(plan.byKey('irs_treas')!.ignored, isTrue);

      final back = IncomeOverride.fromMap('acme', plan.byKey('acme')!.override!.toMap());
      expect(
        [back.name, back.schedule, back.amountCents, back.ignored],
        ['Day job', PaySchedule.semimonthly, 210000, false],
      );
      expect(const IncomeOverride(key: 'k').isEmpty, isTrue);
    });
  });

  testWidgets('spending tab: per-category figures for each period, and a month-by-month detail', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: [
        grocery(DateTime(2026, 8, 20), 9900),
        grocery(DateTime(2026, 9, 5), 30000),
        grocery(DateTime(2026, 10, 5), 20000),
        grocery(DateTime(2026, 11, 5), 40000),
        grocery(DateTime(2026, 12, 2), 12345),
        dining(DateTime(2026, 11, 8), 5000),
        ...[for (final d in biweekly(8)) pay(d, 200000)],
      ],
    );
    await pump(tester, repo, SpendingScreen(today: today, initialTab: 1));

    expect(find.text('Income vs spending'), findsOneWidget);
    expect(find.textContaining('Expected income'), findsOneWidget);
    Finder inRow(String id, String text) => find.descendant(of: find.byKey(Key('cat_$id')), matching: find.text(text));
    Finder total(String text) => find.descendant(of: find.byKey(const Key('spendTotal')), matching: find.text(text));
    expect(inRow('groceries', r'$123.45'), findsOneWidget); // this month
    expect(inRow('groceries', r'Avg $300/mo'), findsOneWidget); // (300+200+400)/3
    expect(total(r'$123.45'), findsOneWidget);

    await tester.tap(find.text('Last month'));
    await tester.pumpAndSettle();
    expect(inRow('groceries', r'$400.00'), findsOneWidget);
    expect(total(r'$450.00'), findsOneWidget);
    await tester.tap(find.text('Last 3 months'));
    await tester.pumpAndSettle();
    expect(inRow('groceries', r'$900.00'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cat_dining')),
      200,
      scrollable: find.byType(Scrollable).at(1),
    );
    expect(inRow('dining', r'$50.00'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Monthly average'), -200, scrollable: find.byType(Scrollable).at(1));
    await tester.tap(find.text('Monthly average'));
    await tester.pumpAndSettle();
    expect(inRow('groceries', r'$300.00'), findsOneWidget);
    expect(inRow('groceries', r'Last month $400'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cat_dining')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inRow('dining', r'$16.67'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('cat_groceries')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );

    await tester.tap(find.byKey(const Key('cat_groceries')));
    await tester.pumpAndSettle();
    expect(find.text('Monthly average'), findsOneWidget);
    expect(find.text('over 3 months'), findsOneWidget);
    expect(find.text('Dec'), findsOneWidget);
    expect(find.text('Aug'), findsOneWidget);
    expect(find.text('Jul'), findsNothing); // before the history
    await tester.tap(find.byKey(Key('detail_${Month(2026, 10)}')));
    await tester.pumpAndSettle();
    expect(find.text('October: 1 transaction'), findsOneWidget);
    expect(find.text('Kroger'), findsOneWidget);
  });

  testWidgets('income screen: sources, month by month, and correcting a source', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: [
        ...[for (final d in biweekly(8)) pay(d, 200000)],
        txn(DateTime(2026, 4, 2), -80000, name: 'IRS TREAS 310 TAX REF', pfc: 'INCOME'),
        grocery(DateTime(2026, 12, 2), 12345),
      ],
    );
    await pump(tester, repo, IncomeScreen(today: today));

    expect(find.text('ACME CORP DES:PAYROLL ID:4471 PPD'), findsOneWidget);
    expect(find.text('Every 2 weeks · next Fri, Jan 1'), findsOneWidget);
    expect(find.text('Not counted'), findsOneWidget);
    expect(find.text('Month by month'), findsOneWidget);
    expect(find.text('Dec*'), findsOneWidget);

    await tester.tap(find.byKey(const Key('source_acme')));
    await tester.pumpAndSettle();
    expect(find.text('Every 2 weeks (found)'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sourceName')), 'Day job');
    await tester.tap(find.byKey(const Key('sourceSave')));
    await tester.pumpAndSettle();
    final o = repo.incomeOverrides['acme']!;
    expect(o.name, 'Day job');
    expect(o.schedule, isNull); // unchanged, so not stored
    expect(o.amountCents, isNull);
    expect(find.text('Day job'), findsOneWidget);
  });
}
