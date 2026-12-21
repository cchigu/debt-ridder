import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/bill_calendar.dart';
import 'package:debt_ridder/logic/bills.dart';
import 'package:debt_ridder/logic/budget.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/debt_plan.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/income.dart';
import 'package:debt_ridder/logic/reminders.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/bill.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/screens/bills_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/services/reminders.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Monday.
final today = DateTime(2026, 12, 21);
final cats = defaultCategories;
final cz = Categorizer(categories: cats, rules: const [], edits: const {});
var _n = 0;

Txn txn(
  DateTime date,
  int cents,
  String name, {
  String account = 'visa',
  String pfc = 'ENTERTAINMENT',
  String? detail,
  bool pending = false,
}) => Txn(
  id: 't${_n++}',
  accountId: account,
  amountCents: cents,
  date: date,
  name: name,
  pfcPrimary: pfc,
  pfcDetailed: detail,
  pending: pending,
);

/// Aug–Nov at $15.49, December at $17.99, on the 5th.
final netflix = [
  for (var m = 8; m <= 11; m++) txn(DateTime(2026, m, 5), 1549, 'NETFLIX.COM CA'),
  txn(DateTime(2026, 12, 5), 1799, 'NETFLIX.COM CA'),
];

/// Changing amounts on the 15th, from checking.
final power = [
  for (final (m, c) in [(8, 9000), (9, 12000), (10, 10500), (11, 8000), (12, 14000)])
    txn(
      DateTime(2026, m, 15),
      c,
      'CITY POWER & LIGHT',
      account: 'chk',
      pfc: 'RENT_AND_UTILITIES',
      detail: 'RENT_AND_UTILITIES_GAS_AND_ELECTRICITY',
    ),
];

/// Coffee every Monday, different amounts.
final coffee = [
  for (final (i, c) in [450, 1230, 680, 990, 515].indexed)
    txn(DateTime(2026, 11, 16 + i * 7), c, 'BLUE BOTTLE', pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_COFFEE'),
];

/// Stopped after October.
final spotify = [for (var m = 7; m <= 10; m++) txn(DateTime(2026, m, 20), 1199, 'SPOTIFY USA')];

/// Still charging on the 10th.
final gym = [for (var m = 9; m <= 12; m++) txn(DateTime(2026, m, 10), 2499, 'PLANET FITNESS', pfc: 'PERSONAL_CARE')];

final all = [...netflix, ...power, ...coffee, ...spotify, ...gym];

final rent = BillOverride(
  key: 'manual_rent',
  manual: true,
  name: 'Rent',
  amountCents: 150000,
  cycle: BillCycle.monthly,
  nextDue: DateTime(2026, 9, 28),
  categoryId: 'housing',
);

final cancelOverrides = {
  'spotify': BillOverride(key: 'spotify', toCancel: true, cancelSince: DateTime(2026, 11, 1)),
  'planet_fitness': BillOverride(key: 'planet_fitness', toCancel: true, cancelSince: DateTime(2026, 12, 1)),
};

const visa = Account(
  id: 'visa',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 50000,
  apr: 25,
  minPaymentCents: 4000,
  dueDay: 28,
);
const checking = Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 400000);

class FakeReminders implements ReminderService {
  final calls = <List<Reminder>>[];
  bool allow = true;

  @override
  Future<bool> enable() async => allow;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async => calls.add(reminders);
}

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
  group('detection', () {
    test('cycles and price changes', () {
      List<DateTime> monthly(int n) => [for (var i = n - 1; i >= 0; i--) DateTime(2026, 7 + i, 5)];
      expect(detectCycle(monthly(4)), BillCycle.monthly);
      expect(detectCycle(monthly(2)), isNull);
      expect(detectCycle([DateTime(2026, 12, 1), DateTime(2025, 12, 3)]), BillCycle.yearly);
      expect(priceChange([1799, 1549, 1549, 1549]), (from: 1549, to: 1799));
      expect(priceChange([1549, 1549, 1549]), isNull);
      expect(priceChange([14000, 8000, 10500, 12000]), isNull); // not a steady price
      expect(merchantKey('NETFLIX.COM 866-579 CA'), merchantKey('Netflix'));
    });

    test('finds subscriptions and bills, skips everyday spending', () {
      final plan = detectBills(cz, all, today);
      final n = plan.byKey('netflix')!;
      expect([n.cycle, n.subscription, n.variable, n.active], [BillCycle.monthly, true, false, true]);
      expect(n.amountCents, 1799);
      expect(n.nextDue, DateTime(2027, 1, 5));
      expect(n.priceChange!.fromCents, 1549);
      expect(n.priceChange!.isIncrease, isTrue);
      expect(n.monthlyCents, 1799);
      expect(n.yearlyCents, 1799 * 12);
      expect(n.accountId, 'visa');

      final p = plan.byKey('city_power')!;
      expect([p.subscription, p.variable, p.categoryId], [false, true, 'utilities']);
      expect(p.amountCents, 10500); // median of the last three
      expect(p.nextDue, DateTime(2027, 1, 15));
      expect(p.priceChange, isNull);

      expect(plan.byKey('blue_bottle'), isNull);
      expect(plan.byKey('spotify')!.active, isFalse);
      expect(plan.stopped.map((b) => b.key), ['spotify']);
      expect(plan.increasesSince(DateTime(2026, 11, 1)).map((b) => b.key), ['netflix']);
      expect(plan.monthlyCents, 1799 + 10500 + 2499);
    });

    test('pending charges wait; same-day charges add up', () {
      final plan = detectBills(cz, [
        ...netflix.take(4),
        txn(DateTime(2026, 12, 5), 1799, 'NETFLIX', pending: true),
        txn(DateTime(2026, 11, 5), 100, 'NETFLIX'),
      ], today);
      final n = plan.byKey('netflix')!;
      expect(n.charges.first.date, DateTime(2026, 11, 5));
      expect(n.charges.first.cents, 1649);
      expect(n.charges.first.txnIds.length, 2);
    });

    test('a charge a few days late still shows as expected', () {
      final plan = detectBills(cz, netflix.take(4), DateTime(2026, 12, 7));
      final n = plan.byKey('netflix')!;
      expect(n.nextDue, DateTime(2026, 12, 5));
      expect(n.isLate(DateTime(2026, 12, 7)), isTrue);
    });

    test('the person\'s changes: not a bill, schedule, name, manual bills', () {
      final plan = detectBills(
        cz,
        [...all, ...coffee],
        today,
        overrides: {
          'netflix': const BillOverride(key: 'netflix', ignored: true),
          'city_power': const BillOverride(key: 'city_power', name: 'Electric', amountCents: 11000),
          'manual_rent': rent,
        },
      );
      expect(plan.byKey('netflix'), isNull);
      final p = plan.byKey('city_power')!;
      expect([p.name, p.amountCents], ['Electric', 11000]);
      final r = plan.byKey('manual_rent')!;
      expect([r.manual, r.active, r.nextDue], [true, true, DateTime(2026, 12, 28)]);
      expect(r.dueBetween(DateTime(2026, 12, 1), DateTime(2027, 2, 28)), [
        DateTime(2026, 12, 28),
        DateTime(2027, 1, 28),
        DateTime(2027, 2, 28),
      ]);
    });

    test('cancel list: canceled, or still charging', () {
      final plan = detectBills(cz, all, today, overrides: cancelOverrides);
      final s = plan.byKey('spotify')!;
      expect([s.toCancel, s.looksCanceled, s.chargedSinceCancel], [true, true, false]);
      final g = plan.byKey('planet_fitness')!;
      expect([g.looksCanceled, g.chargedSinceCancel], [false, true]);
      expect(plan.cancelList.length, 2);
      expect(cancelLink(plan.byKey('netflix')!).host, 'www.netflix.com');
      expect(cancelLink(g).host, 'www.planetfitness.com');
      final own = Bill(
        key: 'x',
        name: 'Gadget Club',
        categoryId: 'subscriptions',
        charges: const [],
        cycle: BillCycle.monthly,
        amountCents: 100,
        variable: false,
        active: true,
        nextDue: today,
        subscription: true,
        override: const BillOverride(key: 'x', cancelUrl: 'gadget.example/cancel'),
      );
      expect(cancelLink(own).toString(), 'https://gadget.example/cancel');
      final search = cancelLink(
        Bill(
          key: 'y',
          name: 'Gadget Club',
          categoryId: 'subscriptions',
          charges: const [],
          cycle: BillCycle.monthly,
          amountCents: 100,
          variable: false,
          active: true,
          nextDue: today,
          subscription: true,
        ),
      );
      expect(search.queryParameters['q'], 'how to cancel Gadget Club');
    });

    test('storage round trip', () {
      final o = BillOverride.fromMap('manual_rent', rent.copyWith(toCancel: true, cancelSince: today).toMap());
      expect(
        [o.manual, o.name, o.amountCents, o.cycle, o.nextDue, o.categoryId, o.toCancel, o.cancelSince],
        [true, 'Rent', 150000, BillCycle.monthly, DateTime(2026, 9, 28), 'housing', true, today],
      );
      expect(const BillOverride(key: 'k').isEmpty, isTrue);
      expect(
        const BillOverride(key: 'k').copyWith(toCancel: true, cancelSince: today).copyWith(toCancel: false).cancelSince,
        isNull,
      );
      final prefs = UserPrefs.fromMap(const UserPrefs(billReminders: true, reminderDays: 3, priceAlerts: true).toMap());
      expect([prefs.billReminders, prefs.reminderDays, prefs.priceAlerts], [true, 3, true]);
    });
  });

  test('calendar: charges, expected bills and card payments', () {
    final bills = detectBills(cz, all, today, overrides: {'manual_rent': rent});
    final debts = DebtPlan.of(
      accounts: const [visa, checking],
      txns: all,
      cz: cz,
      prefs: const UserPrefs(),
      today: today,
    );
    final items = calendarItems(bills: bills, debts: debts, from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 31));
    String show(CalendarItem i) => '${i.date.day} ${i.name} ${i.cents} ${i.paid ? 'paid' : 'due'}';
    expect(items.map(show), [
      '5 NETFLIX.COM CA 1799 paid',
      '10 PLANET FITNESS 2499 paid',
      '15 CITY POWER & LIGHT 14000 paid',
      '28 Rent 150000 due',
      '28 Visa 4000 due',
    ]);
    expect(items.firstWhere((i) => i.name == 'Visa').kind, DueKind.debt);
  });

  test('reminders: N days before at 9 AM, unpaid card payments too', () {
    final bills = detectBills(cz, all, today, overrides: {'manual_rent': rent});
    final debts = DebtPlan.of(
      accounts: const [visa, checking],
      txns: all,
      cz: cz,
      prefs: const UserPrefs(),
      today: today,
    );
    final now = DateTime(2026, 12, 21, 8);
    final list = buildReminders(bills: bills, debts: debts, now: now, daysBefore: 2, days: 30);
    expect(list.map((r) => '${r.at.month}/${r.at.day} ${r.at.hour}h ${r.title}'), [
      '12/26 9h Rent is due in 2 days',
      '12/26 9h Pay \$40.00 on Visa in 2 days',
      '1/3 9h NETFLIX.COM CA is due in 2 days',
      '1/8 9h PLANET FITNESS is due in 2 days',
      '1/13 9h CITY POWER & LIGHT is due in 2 days',
    ]);
    expect(list.firstWhere((r) => r.title.startsWith('CITY')).body, r'about $105.00 will be charged.');
    // Same bill and date → same id, so rescheduling replaces it.
    final again = buildReminders(bills: bills, debts: debts, now: now, daysBefore: 2, days: 30);
    expect(again.map((r) => r.id), list.map((r) => r.id));
    expect(list.map((r) => r.id).toSet().length, list.length);
    // On the day; one that would already have gone off is skipped.
    final late = buildReminders(bills: bills, debts: debts, now: DateTime(2026, 12, 28, 10), daysBefore: 0, days: 30);
    expect(late.first.title, startsWith('NETFLIX'));
    // Turned off for one bill.
    final quiet = detectBills(
      cz,
      all,
      today,
      overrides: {
        'manual_rent': rent,
        'netflix': const BillOverride(key: 'netflix', remind: false),
      },
    );
    expect(
      buildReminders(bills: quiet, debts: null, now: now, days: 30).map((r) => r.title),
      isNot(contains(startsWith('NETFLIX'))),
    );
  });

  test('safe to spend leaves room for bills paid from checking', () {
    final bills = detectBills(cz, all, today, overrides: {'manual_rent': rent});
    final safe = SafeToSpend.of(
      accounts: const [checking, visa],
      budgets: const [],
      cz: cz,
      plan: const IncomePlan([]),
      today: today,
      recurringBills: bills,
    );
    // Until January 1: rent (by hand) counts; Netflix is on the card.
    expect(safe.recurring.map((r) => r.bill.key), ['manual_rent']);
    expect(safe.safeCents, 400000 - 4000 - 150000);
  });

  test('reminders are rescheduled when data changes, and cleared when off', () async {
    final fake = FakeReminders();
    final repo = MemoryRepository(
      accounts: const [visa, checking],
      categories: cats,
      transactions: all,
      bills: [rent],
      prefs: const UserPrefs(billReminders: true),
    );
    final data = FinanceData(repo, reminders: fake, clock: () => DateTime(2026, 12, 21, 8));
    addTearDown(data.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(fake.calls.length, 1);
    expect(fake.calls.single.first.title, 'Rent is due in 2 days');
    // Nothing changed: no new schedule.
    await repo.saveBill(rent.copyWith(name: 'Rent'));
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(fake.calls.length, 1);
    await repo.savePrefs(repo.prefs.copyWith(billReminders: false));
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(fake.calls.last, isEmpty);
    fake.allow = false;
    expect(await data.setBillReminders(true), isFalse);
    expect(repo.prefs.billReminders, isFalse);
  });

  testWidgets('bills screen: totals, price increase, cancel list and not-a-bill', (tester) async {
    final repo = MemoryRepository(accounts: const [visa, checking], categories: cats, transactions: all, bills: [rent]);
    await pump(tester, repo, BillsScreen(today: today));
    expect(find.text(r'$17,798'), findsNothing);
    expect(find.byKey(const Key('increase_netflix')), findsOneWidget);
    expect(find.textContaining(r'went up $2.50'), findsOneWidget);
    expect(find.textContaining(r'$30 more a year'), findsOneWidget);
    expect(find.text('Next 30 days'), findsOneWidget);
    expect(find.text('Rent'), findsWidgets);

    final scroll = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('bill_netflix')), 200, scrollable: scroll);
    await tester.ensureVisible(find.byKey(const Key('bill_netflix')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill_netflix')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('toggleCancel')));
    await tester.pumpAndSettle();
    expect(repo.bills['netflix']!.toCancel, isTrue);
    expect(repo.bills['netflix']!.cancelSince, today);
    await tester.tap(find.byKey(const Key('notABill')));
    await tester.pumpAndSettle();
    expect(repo.bills['netflix']!.ignored, isTrue);
    expect(find.byKey(const Key('bill_netflix')), findsNothing);

    // Cancel list.
    await repo.saveBill(repo.bills['netflix']!.copyWith(ignored: false));
    await tester.tap(find.text('Cancel list'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cancel_netflix')), findsOneWidget);
    expect(find.textContaining('Next charge'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byKey(const Key('candidate_planet_fitness')), matching: find.text('Add')),
    );
    await tester.pumpAndSettle();
    expect(repo.bills['planet_fitness']!.toCancel, isTrue);
    await tester.tap(find.descendant(of: find.byKey(const Key('cancel_netflix')), matching: find.text('Keep it')));
    await tester.pumpAndSettle();
    expect(repo.bills['netflix']?.toCancel ?? false, isFalse); // nothing left to keep: deleted
  });

  testWidgets('calendar and adding a bill by hand', (tester) async {
    final repo = MemoryRepository(accounts: const [visa, checking], categories: cats, transactions: all);
    await pump(tester, repo, BillsScreen(today: today));
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('day_15')), matching: find.text(r'$140')), findsOneWidget);
    await tester.tap(find.byKey(const Key('day_28')));
    await tester.pumpAndSettle();
    expect(find.text('Visa'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nextMonth')));
    await tester.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('day_5')), matching: find.text(r'$18')), findsOneWidget);

    await tester.tap(find.byKey(const Key('addBill')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('billName')), 'Rent');
    await tester.enterText(find.byKey(const Key('billAmount')), '1500');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = repo.bills.values.single;
    expect(
      [saved.manual, saved.name, saved.amountCents, saved.cycle, saved.nextDue],
      [true, 'Rent', 150000, BillCycle.monthly, today],
    );
  });

  testWidgets('home shows bills this week', (tester) async {
    final repo = MemoryRepository(
      accounts: const [visa, checking],
      categories: cats,
      transactions: all,
      bills: [rent.copyWith(nextDue: DateTime(2026, 12, 23))],
    );
    await pump(tester, repo, HomeScreen(today: today));
    final card = find.byKey(const Key('homeBills'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(card);
    expect(find.descendant(of: card, matching: find.text(r'Bills this week: $1,500')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('Rent · Wed')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('NETFLIX.COM CA went up')), findsOneWidget);
    final safe = find.byKey(const Key('safeToSpend'));
    expect(find.descendant(of: safe, matching: find.textContaining('Bills from checking by then (1)')), findsOneWidget);
  });
}
