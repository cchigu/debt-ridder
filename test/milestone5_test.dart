import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/budget.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/income.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/screens/budget_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/services/notifications.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Monday.
final today = DateTime(2026, 12, 21);
final cats = defaultCategories;
var _n = 0;

Txn txn(DateTime date, int cents, {String name = 'Thing', String? pfc, String? detail, String account = 'chk'}) => Txn(
  id: 'x${_n++}',
  accountId: account,
  amountCents: cents,
  date: date,
  name: name,
  pfcPrimary: pfc,
  pfcDetailed: detail,
);

Txn grocery(DateTime d, int cents) =>
    txn(d, cents, name: 'Kroger', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_GROCERIES');
Txn dining(DateTime d, int cents) =>
    txn(d, cents, name: 'Chipotle', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_RESTAURANT');
Txn pay(DateTime d, int cents) => txn(d, -cents, name: 'ACME PAYROLL', pfc: 'INCOME', detail: 'INCOME_WAGES');

final cz = Categorizer(categories: cats, rules: const [], edits: const {});
MonthlyReport report(List<Txn> t) => MonthlyReport.of(cz, t, today);

final history = [
  grocery(DateTime(2026, 9, 1), 30000),
  grocery(DateTime(2026, 10, 5), 30000),
  grocery(DateTime(2026, 11, 5), 45000),
  grocery(DateTime(2026, 12, 2), 20000),
  grocery(DateTime(2026, 12, 3), -1000),
  dining(DateTime(2026, 11, 8), 9000),
  dining(DateTime(2026, 12, 8), 9000),
];

const checking = Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 300000);
const card = Account(
  id: 'card',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 50000,
  minPaymentCents: 3500,
  dueDay: 28,
);
const card2 = Account(
  id: 'card2',
  name: 'Amex',
  type: AccountType.creditCard,
  balanceCents: 10000,
  minPaymentCents: 4000,
  dueDay: 10,
);

class FakeNotifications implements NotificationService {
  FakeNotifications({required this.allow});
  final bool allow;
  int registered = 0;

  @override
  Future<bool> enable(FinanceRepository repo) async {
    if (allow) registered++;
    return allow;
  }

  @override
  Future<void> register(FinanceRepository repo) async => registered++;

  @override
  Future<int> sendTest() async => 1;
}

Future<FinanceData> pump(WidgetTester tester, MemoryRepository repo, Widget screen, {NotificationService? n}) async {
  tester.view.physicalSize = const Size(1440, 3088);
  tester.view.devicePixelRatio = 3.5;
  addTearDown(tester.view.reset);
  final data = FinanceData(repo, notifications: n);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: AppScope(data: data, child: screen),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return data;
}

void main() {
  group('budget math', () {
    test('levels at 80% and 100%', () {
      expect(budgetLevel(0, 40000), BudgetLevel.ok);
      expect(budgetLevel(31999, 40000), BudgetLevel.ok);
      expect(budgetLevel(32000, 40000), BudgetLevel.near);
      expect(budgetLevel(40000, 40000), BudgetLevel.over);
      expect(budgetLevel(100, 0), BudgetLevel.over);
      expect(budgetLevel(-500, 40000), BudgetLevel.ok);
    });

    test('this month, with and without rollover (same numbers as the server test)', () {
      final r = report(history);
      final plain = budgetStatus(const Budget(categoryId: 'groceries', limitCents: 40000), r);
      expect(plain.spentCents, 19000);
      expect(plain.carryCents, 0);
      expect(plain.leftCents, 21000);

      final rolled = budgetStatus(
        Budget(categoryId: 'groceries', limitCents: 40000, rollover: true, since: Month(2026, 10), carryInCents: 500),
        r,
      );
      expect(rolled.carryCents, 500 + 10000 - 5000);
      expect(rolled.availableCents, 45500);
      expect(rolled.level, BudgetLevel.ok);
    });

    test('changing a rollover budget keeps what carried over and starts fresh this month', () {
      final r = report(history);
      final old = Budget(categoryId: 'groceries', limitCents: 40000, rollover: true, since: Month(2026, 10));
      final changed = updatedBudget(old: old, categoryId: 'groceries', limitCents: 50000, rollover: true, report: r);
      expect(changed.since, Month(2026, 12));
      expect(changed.carryInCents, 10000 - 5000);
      expect(budgetStatus(changed, r).availableCents, 55000);
      expect(
        updatedBudget(old: old, categoryId: 'groceries', limitCents: 50000, rollover: false, report: r).carryInCents,
        0,
      );
      expect(
        updatedBudget(old: null, categoryId: 'dining', limitCents: 100, rollover: true, report: r).carryInCents,
        0,
      );
    });

    test('suggested limit rounds the usual spending up to \$10', () {
      final r = report(history);
      expect(suggestedLimit(r.stats('groceries')), 35000); // avg (300+300+450)/3 = 350
      expect(suggestedLimit(r.stats('dining')), 3000); // 90/3 = 30
      expect(suggestedLimit(r.stats('travel')), 0);
    });

    test('savings is tracked so it can be budgeted, but is not spending', () {
      final r = report([txn(DateTime(2026, 12, 1), 20000, pfc: 'TRANSFER_OUT', detail: 'TRANSFER_OUT_SAVINGS')]);
      expect(r.inMonth('savings', r.thisMonth), 20000);
      expect(r.spentIn(r.thisMonth), 0);
    });

    test('every dollar: expected income minus what is budgeted', () {
      final txns = [for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i), 200000)];
      final r = report(txns);
      final plan = detectIncome(cz, txns, today);
      final a = Assignment.of(const [Budget(categoryId: 'groceries', limitCents: 40000)], plan, r);
      expect(a.incomeCents, (200000 * 26 / 12).round());
      expect(a.incomeIsExpected, isTrue);
      expect(a.toAssignCents, a.incomeCents - 40000);
    });

    test('safe to spend until payday', () {
      final txns = [
        for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i), 200000),
        grocery(DateTime(2026, 12, 2), 10000),
      ];
      final r = report(txns);
      final s = SafeToSpend.of(
        accounts: const [checking, card, card2],
        budgets: [
          budgetStatus(const Budget(categoryId: 'groceries', limitCents: 40000), r),
          budgetStatus(const Budget(categoryId: 'dining', limitCents: 20000), r), // lifestyle: not reserved
        ],
        cz: cz,
        plan: detectIncome(cz, txns, today),
        today: today,
      );
      expect(s.untilPayday, isTrue);
      expect(s.until, DateTime(2027, 1, 1));
      expect(s.bills.map((b) => b.account.id), ['card']); // Amex is due Jan 10, after payday
      expect(s.safeCents, 300000 - 3500 - 30000);
      expect(s.days, 11);
      expect(s.perDayCents, (300000 - 3500 - 30000) ~/ 11);

      final noPay = SafeToSpend.of(
        accounts: const [checking],
        budgets: const [],
        cz: cz,
        plan: const IncomePlan([]),
        today: today,
      );
      expect(noPay.until, DateTime(2027, 1, 1));
      expect(noPay.untilPayday, isFalse);
    });

    test('what can have a budget', () {
      bool ok(String id) => budgetable(cats.firstWhere((c) => c.id == id), cz);
      expect([
        for (final id in ['groceries', 'dining', 'interest_fees', 'savings', 'uncategorized']) ok(id),
      ], everyElement(isTrue));
      expect([
        for (final id in ['paycheck', 'card_payment', 'transfer', 'loan_payment']) ok(id),
      ], everyElement(isFalse));
    });

    test('storage round trips', () {
      final b = Budget(categoryId: 'g', limitCents: 100, rollover: true, since: Month(2026, 3), carryInCents: -50);
      final back = Budget.fromMap('g', b.toMap());
      expect([back.limitCents, back.rollover, back.since, back.carryInCents], [100, true, Month(2026, 3), -50]);
      expect(parseMonth('2026-13x'), isNull);
      final p = UserPrefs.fromMap(
        const UserPrefs(everyDollar: true, budgetAlerts: true, utcOffsetMinutes: -300).toMap(),
      );
      expect([p.everyDollar, p.budgetAlerts, p.utcOffsetMinutes], [true, true, -300]);
      expect(UserPrefs.fromMap(null).budgetAlerts, isFalse);
    });
  });

  testWidgets('budget tab: start from usual spending, see what is left, edit one', (tester) async {
    final repo = MemoryRepository(categories: cats, transactions: history);
    await pump(tester, repo, BudgetView(today: today));

    await tester.tap(find.byKey(const Key('startFromAverages')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sets 2 budgets'), findsOneWidget);
    await tester.tap(find.text('Set budgets'));
    await tester.pumpAndSettle();
    expect(repo.budgets.keys.toSet(), {'groceries', 'dining'});
    expect(repo.budgets['groceries']!.limitCents, 35000);

    // Dining: $90 of $30 → over.
    expect(
      find.descendant(of: find.byKey(const Key('budget_dining')), matching: find.text(r'$60 over')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('budget_groceries')), matching: find.text(r'$160 left')),
      findsOneWidget,
    );
    expect(find.text('1 budget at 80% or more'), findsOneWidget);

    await tester.tap(find.byKey(const Key('budget_dining')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('budgetAmount')), '120');
    await tester.tap(find.byKey(const Key('budgetRollover')));
    await tester.tap(find.byKey(const Key('saveBudget')));
    await tester.pumpAndSettle();
    final d = repo.budgets['dining']!;
    expect([d.limitCents, d.rollover, d.since], [12000, true, Month(2026, 12)]);
    expect(
      find.descendant(of: find.byKey(const Key('budget_dining')), matching: find.text(r'$30 left')),
      findsOneWidget,
    );
  });

  testWidgets('add a budget for a category without history; amount is required', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: history,
      budgets: const [Budget(categoryId: 'groceries', limitCents: 40000)],
    );
    await pump(tester, repo, BudgetView(today: today));
    await tester.tap(find.byKey(const Key('addBudget')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveBudget')));
    await tester.pump();
    expect(find.text('Choose a category'), findsOneWidget);

    await tester.tap(find.byKey(const Key('budgetCategory')));
    await tester.pumpAndSettle();
    Finder inPicker(String t) => find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.text(t));
    expect(inPicker('Paycheck'), findsNothing); // income can't be budgeted
    expect(inPicker('Groceries'), findsNothing); // already has a budget
    expect(inPicker('Dining out'), findsOneWidget);
    await tester.scrollUntilVisible(inPicker('Travel'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(inPicker('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveBudget')));
    await tester.pump();
    expect(find.text('Enter a monthly amount'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('budgetAmount')), '250');
    await tester.tap(find.byKey(const Key('saveBudget')));
    await tester.pumpAndSettle();
    expect(repo.budgets['travel']!.limitCents, 25000);
    // Dining has spending this month but no budget.
    expect(find.text('Spent without a budget'), findsOneWidget);
  });

  testWidgets('every dollar mode and alerts switch', (tester) async {
    final txns = [...history, for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i), 200000)];
    final repo = MemoryRepository(
      categories: cats,
      transactions: txns,
      budgets: const [Budget(categoryId: 'groceries', limitCents: 40000)],
    );
    final denied = FakeNotifications(allow: false);
    await pump(tester, repo, BudgetView(today: today), n: denied);

    expect(find.byKey(const Key('assignCard')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('everyDollar')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('everyDollar')));
    await tester.pumpAndSettle();
    expect(repo.prefs.everyDollar, isTrue);
    await tester.scrollUntilVisible(
      find.byKey(const Key('assignCard')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(r'$3,933 left to give a job'), findsOneWidget); // 4,333 expected − 400

    await tester.scrollUntilVisible(
      find.byKey(const Key('budgetAlerts')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('budgetAlerts')));
    await tester.pumpAndSettle();
    expect(repo.prefs.budgetAlerts, isFalse); // the person said no
    expect(find.textContaining('Notifications are off'), findsOneWidget);
  });

  testWidgets('alerts on: permission asked and the phone registered', (tester) async {
    final repo = MemoryRepository(categories: cats);
    final allowed = FakeNotifications(allow: true);
    final data = await pump(tester, repo, BudgetView(today: today), n: allowed);
    expect(await data.setBudgetAlerts(true), isTrue);
    await tester.pumpAndSettle();
    expect(repo.prefs.budgetAlerts, isTrue);
    expect(repo.prefs.utcOffsetMinutes, DateTime.now().timeZoneOffset.inMinutes);
    expect(allowed.registered, 1);
  });

  testWidgets('home: safe to spend with what it leaves room for, and budget warnings', (tester) async {
    final txns = [...history, for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i), 200000)];
    final repo = MemoryRepository(
      accounts: const [checking, card],
      categories: cats,
      transactions: txns,
      budgets: const [
        Budget(categoryId: 'groceries', limitCents: 40000),
        Budget(categoryId: 'dining', limitCents: 10000),
      ],
    );
    await pump(tester, repo, HomeScreen(today: today));
    final card0 = find.byKey(const Key('safeToSpend'));
    expect(find.descendant(of: card0, matching: find.text('Safe to spend until payday, Fri, Jan 1')), findsOneWidget);
    // 3,000 − 35 (Visa due 28th) − 210 left for groceries.
    expect(find.descendant(of: card0, matching: find.text(r'$2,755')), findsOneWidget);
    expect(find.descendant(of: card0, matching: find.text(r'about $250/day')), findsOneWidget);
    expect(
      find.descendant(of: card0, matching: find.textContaining('Dining out: \$10 left (90% used)')),
      findsOneWidget,
    );
  });
}
