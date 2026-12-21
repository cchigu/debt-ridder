import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/bills.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/debt_plan.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/forecast.dart';
import 'package:debt_ridder/logic/income.dart';
import 'package:debt_ridder/logic/monthly.dart';
import 'package:debt_ridder/logic/net_worth.dart';
import 'package:debt_ridder/logic/reminders.dart';
import 'package:debt_ridder/logic/summary.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/bill.dart';
import 'package:debt_ridder/models/budget.dart';
import 'package:debt_ridder/models/income_override.dart';
import 'package:debt_ridder/models/net_worth.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/screens/forecast_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/screens/net_worth_screen.dart';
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
  String account = 'chk',
  String pfc = 'FOOD_AND_DRINK',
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

Txn pay(DateTime d, {String account = 'chk'}) =>
    txn(d, -200000, 'ACME CORP DES:PAYROLL', account: account, pfc: 'INCOME', detail: 'INCOME_WAGES');

/// Every other Friday, $2,000; the last one Dec 18, so the next is Jan 1.
List<Txn> paychecks({String account = 'chk'}) => [
  for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i), account: account),
];

/// $30 a day of groceries on the debit card, Sep 22 – Dec 20 (90 days).
final groceries = [for (var i = 1; i <= 90; i++) txn(today.subtract(Duration(days: i)), 3000, 'SAFEWAY')];

/// A card payment from checking: the debt plan covers these instead.
final cardPayment = txn(
  DateTime(2026, 11, 28),
  30000,
  'CHASE CARD PAYMENT',
  pfc: 'LOAN_PAYMENTS',
  detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT',
);

/// $1,000 in checking, $50 of it pending.
const checking = Account(
  id: 'chk',
  name: 'Checking',
  type: AccountType.checking,
  balanceCents: 100000,
  availableCents: 95000,
);
const visa = Account(
  id: 'visa',
  name: 'Visa',
  type: AccountType.creditCard,
  balanceCents: 50000,
  apr: 25,
  minPaymentCents: 4000,
  dueDay: 28,
);

final rent = BillOverride(
  key: 'manual_rent',
  manual: true,
  name: 'Rent',
  amountCents: 150000,
  cycle: BillCycle.monthly,
  nextDue: DateTime(2026, 12, 28),
  categoryId: 'housing',
);

final txns = [...paychecks(), ...groceries, cardPayment];

CashForecast forecast({
  List<Account> accounts = const [checking, visa],
  List<Txn>? list,
  Map<String, BillOverride>? bills,
  int days = 30,
}) {
  final all = list ?? txns;
  return forecastCash(
    accounts: accounts,
    txns: all,
    cz: cz,
    income: detectIncome(cz, all, today),
    bills: detectBills(cz, all, today, overrides: bills ?? {rent.key: rent}),
    debts: DebtPlan.of(accounts: accounts, txns: all, cz: cz, prefs: const UserPrefs(), today: today),
    today: today,
    days: days,
  );
}

class FakeReminders implements ReminderService {
  final calls = <List<Reminder>>[];

  @override
  Future<bool> enable() async => true;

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

// Net worth: $1,000 checking, $5,000 savings, $10,000 401(k); $500 on the
// Visa and $8,000 on the car.
const savings = Account(id: 'sav', name: 'Savings', type: AccountType.savings, balanceCents: 500000);
const k401 = Account(id: '401k', name: '401(k)', type: AccountType.investment, balanceCents: 1000000);
const car = Account(id: 'car', name: 'Car loan', type: AccountType.autoLoan, balanceCents: 800000);
const closed = Account(id: 'old', name: 'Old card', type: AccountType.creditCard, balanceCents: 99999, archived: true);
const worthAccounts = [checking, savings, k401, visa, car, closed];
final worthTxns = [
  txn(DateTime(2026, 12, 5), 3000, 'SAFEWAY'),
  txn(DateTime(2026, 12, 10), 10000, 'AMAZON', account: 'visa', pfc: 'GENERAL_MERCHANDISE'),
  txn(DateTime(2026, 12, 19), 999, 'PENDING THING', pending: true),
  txn(DateTime(2026, 11, 20), 2000, 'SAFEWAY'),
  txn(DateTime(2026, 10, 15), 5000, 'SAFEWAY'),
  txn(DateTime(2026, 12, 1), 7777, 'OLD CARD', account: 'old'),
];
final september = NetWorthSnapshot(
  month: Month(2026, 9),
  cashCents: 700000,
  assetCents: 900000,
  cardCents: 60000,
  loanCents: 820000,
);

void main() {
  group('cash-flow forecast', () {
    test('paychecks, bills, the plan\'s payments and everyday spending', () {
      final f = forecast();
      expect(f.startCents, 95000, reason: 'pending charges are taken off');
      expect(f.dailySpendCents, 3000, reason: 'card payments and paychecks are left out of everyday spending');
      expect(f.spendingDays, 90);
      expect(
        [for (final e in f.events) (e.date, e.name, e.cents)],
        [
          (DateTime(2026, 12, 28), 'Visa', -4000),
          (DateTime(2026, 12, 28), 'Rent', -150000),
          (DateTime(2027, 1, 1), 'ACME CORP DES:PAYROLL', 200000),
          (DateTime(2027, 1, 15), 'ACME CORP DES:PAYROLL', 200000),
        ],
      );
      expect(f.balances.length, 31);
      expect(f.balanceOn(DateTime(2026, 12, 27)), 95000 - 6 * 3000);
      expect(f.firstShort, DateTime(2026, 12, 28));
      expect(f.balanceOn(DateTime(2026, 12, 28)), 95000 - 7 * 3000 - 154000);
      expect(f.lowest, (date: DateTime(2026, 12, 31), cents: 95000 - 10 * 3000 - 154000));
      expect(f.endCents, 95000 - 30 * 3000 - 154000 + 400000);
      expect(f.incomeCents, 400000);
      expect(f.billsCents, -150000);
      expect(f.debtCents, -4000);
      expect(f.spendingCents, -90000);
    });

    test('later months follow the plan, and a longer forecast sees more', () {
      final f = forecast(days: 90);
      expect(f.events.where((e) => e.name == 'Rent').map((e) => e.date), [
        DateTime(2026, 12, 28),
        DateTime(2027, 1, 28),
        DateTime(2027, 2, 28),
      ]);
      final visaPays = f.events.where((e) => e.name == 'Visa').toList();
      expect(visaPays.map((e) => e.date), [DateTime(2026, 12, 28), DateTime(2027, 1, 28), DateTime(2027, 2, 28)]);
      expect(visaPays.every((e) => e.cents < 0), isTrue);
      expect(f.events.where((e) => e.kind == FlowKind.income).length, 6, reason: 'Jan 1 through Mar 12');
    });

    test('a payment already made this cycle is not counted again', () {
      final paid = txn(
        DateTime(2026, 12, 15),
        -4000,
        'PAYMENT THANK YOU',
        account: 'visa',
        pfc: 'LOAN_PAYMENTS',
        detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT',
      );
      final f = forecast(list: [...txns, paid]);
      expect(f.events.where((e) => e.name == 'Visa'), isEmpty);
    });

    test('pay that goes to savings, and spending on a card, stay out', () {
      final list = [
        ...paychecks(account: 'sav'),
        ...groceries,
        txn(DateTime(2026, 12, 1), 50000, 'BEST BUY', account: 'visa', pfc: 'GENERAL_MERCHANDISE'),
      ];
      final f = forecast(accounts: const [checking, savings, visa], list: list, bills: const {});
      expect(f.incomeCents, 0);
      expect(f.dailySpendCents, 3000);
    });

    test('too little history: no everyday-spending estimate', () {
      final f = forecast(list: [for (var i = 1; i <= 5; i++) txn(today.subtract(Duration(days: i)), 3000, 'X')]);
      expect(f.spendingDays, 0);
      expect(f.dailySpendCents, 0);
    });

    test('no checking account: nothing to forecast', () {
      final f = forecast(accounts: const [visa]);
      expect(f.checkingCount, 0);
      expect(f.startCents, 0);
    });

    test('monthly and twice-monthly paydays roll forward', () {
      final monthly = [for (var m = 7; m <= 12; m++) pay(DateTime(2026, m, 15))];
      final s = detectIncome(cz, monthly, today).sources.single;
      expect(s.schedule, PaySchedule.monthly);
      expect(payDates(s, today, DateTime(2027, 3, 31)), [
        DateTime(2027, 1, 15),
        DateTime(2027, 2, 15),
        DateTime(2027, 3, 15),
      ]);
      final twice = [
        for (var m = 9; m <= 12; m++) ...[pay(DateTime(2026, m, 1)), pay(DateTime(2026, m, 15))],
      ];
      final s2 = detectIncome(cz, twice, today).sources.single;
      expect(s2.schedule, PaySchedule.semimonthly);
      expect(payDates(s2, today, DateTime(2027, 2, 1)), [
        DateTime(2027, 1, 1),
        DateTime(2027, 1, 15),
        DateTime(2027, 2, 1),
      ]);
    });

    test('overdraft heads-up at the next 9 AM, only within a week', () {
      final f = forecast();
      final r = overdraftReminder(f, DateTime(2026, 12, 21, 10))!;
      expect(r.at, DateTime(2026, 12, 22, 9));
      expect(r.title, r'Checking may go below $0 on 12/28');
      expect(r.body, contains(r'-$800.00'));
      expect(overdraftReminder(f, DateTime(2026, 12, 21, 8))!.at, DateTime(2026, 12, 21, 9));
      final later = forecast(bills: {rent.key: rent.copyWith(nextDue: DateTime(2027, 1, 12))});
      expect(later.firstShort, isNull, reason: 'the Jan 1 paycheck comes first');
      final far = forecast(
        accounts: const [checking],
        list: groceries,
        bills: {rent.key: rent.copyWith(nextDue: DateTime(2027, 1, 12), amountCents: 500000)},
      );
      expect(far.firstShort, isNotNull);
      expect(overdraftReminder(far, DateTime(2026, 12, 21, 10)), isNull);
    });
  });

  group('net worth', () {
    test('assets count; archived accounts don\'t', () {
      final s = Summary.of(worthAccounts, today);
      expect(s.assetCents, 1000000);
      expect(s.netCents, 100000 + 500000 + 1000000 - 50000 - 800000);
      final now = currentNetWorth(worthAccounts, today);
      expect(now.ownedCents, 1600000);
      expect(now.owedCents, 850000);
      expect(now.netCents, 750000);
      expect(k401.isDebt, isFalse);
      expect(k401.isAsset, isTrue);
    });

    test('history: saved months as they were, the rest worked back from transactions', () {
      final h = netWorthHistory(
        accounts: worthAccounts,
        txns: worthTxns,
        snapshots: {september.id: september},
        today: today,
      );
      expect(h.points.map((p) => p.month.toString()), ['2026-09', '2026-10', '2026-11', '2026-12']);
      expect(h.points.map((p) => p.estimated), [false, true, true, false]);
      final nov = h.points[2].snapshot;
      expect(nov.cashCents, 103000 + 500000, reason: 'the Dec 5 purchase undone; pending ignored');
      expect(nov.cardCents, 40000, reason: 'the Dec 10 purchase undone');
      expect(nov.assetCents, 1000000);
      expect(nov.loanCents, 800000);
      expect(h.points[1].snapshot.cashCents, 105000 + 500000);
      expect(h.points[0].netCents, 720000);
      expect(h.now.netCents, 750000);
      expect(h.changeSince(1), 750000 - 763000);
      expect(h.changeSince(12), isNull);
      expect(h.last(2).points.map((p) => p.month.toString()), ['2026-11', '2026-12']);
    });

    test('no more than the months asked for', () {
      final h = netWorthHistory(
        accounts: worthAccounts,
        txns: [txn(DateTime(2023, 1, 5), 100, 'OLD')],
        snapshots: const {},
        today: today,
      );
      expect(h.points.length, 24);
      expect(h.points.first.month, Month(2025, 1));
      final none = netWorthHistory(accounts: worthAccounts, txns: const [], snapshots: const {}, today: today);
      expect(none.points.length, 1);
    });

    test('snapshot round-trips, and bad ids are skipped', () {
      final back = NetWorthSnapshot.fromMap('2026-09', september.toMap())!;
      expect(back.sameAs(september), isTrue);
      expect(NetWorthSnapshot.fromMap('junk', const {}), isNull);
    });

    test('the app saves this month when it changes', () async {
      final repo = MemoryRepository(accounts: worthAccounts, categories: cats);
      final data = FinanceData(repo, recordNetWorth: true, clock: () => today);
      addTearDown(data.dispose);
      await pumpEventQueue();
      expect(repo.netWorth['2026-12']?.netCents, 750000);
      await repo.saveAccount(checking.copyWith(balanceCents: 200000));
      await pumpEventQueue();
      expect(repo.netWorth['2026-12']?.cashCents, 700000);

      final off = MemoryRepository(accounts: worthAccounts, categories: cats);
      final quiet = FinanceData(off);
      addTearDown(quiet.dispose);
      await pumpEventQueue();
      expect(off.netWorth, isEmpty);
    });

    test('Plaid account types', () {
      expect(AccountType.fromName('investment'), AccountType.investment);
      expect(AccountType.fromName('property').kind, AccountKind.asset);
    });
  });

  group('screens', () {
    MemoryRepository repo({UserPrefs prefs = const UserPrefs()}) => MemoryRepository(
      accounts: const [checking, visa],
      categories: cats,
      transactions: txns,
      bills: [rent],
      prefs: prefs,
    );

    testWidgets('forecast screen: warning, totals, what\'s coming, range', (tester) async {
      final r = repo();
      await pump(tester, r, ForecastScreen(today: today));
      final head = find.byKey(const Key('forecastHeadline'));
      expect(
        find.descendant(of: head, matching: find.text(r'Checking may go below $0 on Mon, Dec 28')),
        findsOneWidget,
      );
      expect(find.descendant(of: head, matching: find.textContaining(r'Lowest: -$890 on Thu, Dec 31')), findsOneWidget);
      final totals = find.byKey(const Key('forecastTotals'));
      expect(find.descendant(of: totals, matching: find.text('Paychecks (2)')), findsOneWidget);
      expect(find.descendant(of: totals, matching: find.text(r'Everyday spending (about $30/day)')), findsOneWidget);
      expect(find.descendant(of: totals, matching: find.text(r'$2,510')), findsOneWidget);

      await tester.tap(find.byKey(const Key('days90')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: totals, matching: find.text('In 90 days')), findsOneWidget);

      final toggle = find.byKey(const Key('overdraftAlerts'));
      await tester.scrollUntilVisible(toggle, 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(r.prefs.overdraftAlerts, isTrue);
    });

    testWidgets('net worth screen', (tester) async {
      final r = MemoryRepository(
        accounts: worthAccounts,
        categories: cats,
        transactions: worthTxns,
        netWorth: [september],
      );
      await pump(tester, r, NetWorthScreen(today: today));
      final now = find.byKey(const Key('netWorthNow'));
      expect(find.descendant(of: now, matching: find.text(r'$7,500')), findsOneWidget);
      expect(find.descendant(of: now, matching: find.text(r'-$130 since last month')), findsOneWidget);
      final nov = find.byKey(const Key('month_2026-11'));
      await tester.scrollUntilVisible(nov, 300, scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: nov, matching: find.textContaining('Estimated')), findsOneWidget);
      expect(find.byKey(const Key('addAsset')), findsNothing);
    });

    testWidgets('home: cash-flow warning, and net worth opens its screen', (tester) async {
      await pump(tester, repo(), HomeScreen(today: today));
      final card = find.byKey(const Key('homeCashFlow'));
      expect(
        find.descendant(of: card, matching: find.text(r'Checking may go below $0 on Mon, Dec 28')),
        findsOneWidget,
      );
      final worth = find.byKey(const Key('homeNetWorth'));
      await tester.scrollUntilVisible(worth, 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(worth);
      await tester.tap(worth);
      await tester.pumpAndSettle();
      expect(find.byType(NetWorthScreen), findsOneWidget);
      expect(find.byKey(const Key('addAsset')), findsOneWidget);
    });

    testWidgets('overdraft heads-up is scheduled when it\'s on', (tester) async {
      final reminders = FakeReminders();
      final data = FinanceData(
        repo(prefs: const UserPrefs(overdraftAlerts: true)),
        reminders: reminders,
        clock: () => DateTime(2026, 12, 21, 10),
      );
      addTearDown(data.dispose);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(reminders.calls.last.single.title, r'Checking may go below $0 on 12/28');
    });
  });
}
