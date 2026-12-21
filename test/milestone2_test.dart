import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/activity_filter.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/connection.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/screens/account_editor.dart';
import 'package:debt_ridder/screens/accounts_screen.dart';
import 'package:debt_ridder/screens/activity_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 21);

Txn txn(
  String id,
  int cents,
  DateTime date, {
  String account = 'card',
  String name = 'Thing',
  String? merchant,
  String? pfc,
  bool pending = false,
}) => Txn(
  id: id,
  accountId: account,
  amountCents: cents,
  date: date,
  name: name,
  merchantName: merchant,
  pfcPrimary: pfc,
  pending: pending,
);

final txns = [
  txn('t1', 589, DateTime(2026, 12, 21), merchant: 'Starbucks', pfc: 'FOOD_AND_DRINK', pending: true),
  txn('t2', 8940, DateTime(2026, 12, 18), merchant: 'SparkFun', pfc: 'GENERAL_MERCHANDISE'),
  txn('t3', -250000, DateTime(2026, 12, 15), account: 'chk', name: 'ACME PAYROLL', pfc: 'INCOME'),
  txn('t4', 1200, DateTime(2026, 11, 28), merchant: 'Netflix', pfc: 'ENTERTAINMENT'),
  txn('t5', 4500, DateTime(2025, 6, 1), merchant: 'Old Navy', pfc: 'GENERAL_MERCHANDISE'),
];

const card = Account(
  id: 'card',
  name: 'Plaid Credit Card',
  type: AccountType.creditCard,
  balanceCents: 41000,
  institution: 'First Platypus Bank',
  mask: '3333',
  creditLimitCents: 200000,
  apr: 12.5,
  minPaymentCents: 2000,
  dueDay: 28,
  source: AccountSource.plaid,
  itemId: 'item1',
  plaidFields: {'balanceCents', 'creditLimitCents', 'apr', 'minPaymentCents', 'dueDay'},
);

const checking = Account(
  id: 'chk',
  name: 'Plaid Checking',
  type: AccountType.checking,
  balanceCents: 11000,
  institution: 'First Platypus Bank',
  mask: '0000',
  source: AccountSource.plaid,
  itemId: 'item1',
  plaidFields: {'balanceCents'},
);

Future<void> pump(WidgetTester tester, MemoryRepository repo, Widget screen) async {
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
  group('activity filter', () {
    List<String> ids(ActivityFilter f) => [for (final t in f.apply(txns, today)) t.id];

    test('periods', () {
      expect(ids(const ActivityFilter(period: Period.days30)), ['t1', 't2', 't3', 't4']);
      expect(ids(const ActivityFilter(period: Period.thisMonth)), ['t1', 't2', 't3']);
      expect(ids(const ActivityFilter(period: Period.lastMonth)), ['t4']);
      expect(ids(const ActivityFilter(period: Period.all)), ['t1', 't2', 't3', 't4', 't5']);
    });

    test('last month across a year boundary', () {
      final (from, to) = Period.lastMonth.range(DateTime(2027, 1, 10));
      expect(from, DateTime(2026, 12, 1));
      expect(to, DateTime(2027, 1, 1));
    });

    test('money in / out', () {
      expect(ids(const ActivityFilter(period: Period.all, flow: MoneyFlow.income)), ['t3']);
      expect(ids(const ActivityFilter(period: Period.all, flow: MoneyFlow.spending)), ['t1', 't2', 't4', 't5']);
    });

    test('accounts', () {
      expect(ids(const ActivityFilter(period: Period.all, accountIds: {'chk'})), ['t3']);
    });

    test('search matches merchant, raw name, category, account and amount', () {
      List<String> q(String s) => [
        for (final t in ActivityFilter(
          period: Period.all,
          query: s,
        ).apply(txns, today, accountName: (id) => id == 'chk' ? 'Plaid Checking' : 'Freedom'))
          t.id,
      ];
      expect(q('spark'), ['t2']);
      expect(q('payroll'), ['t3']);
      expect(q('entertain'), ['t4']);
      expect(q('plaid checking'), ['t3']);
      expect(q(r'$89.40'), ['t2']);
      expect(q('2500'), ['t3']);
    });

    test('totals', () {
      expect(totals(txns), (589 + 8940 + 1200 + 4500, 250000));
    });
  });

  group('models', () {
    test('linked account reads server fields', () {
      final a = Account.fromMap('card', {
        'name': 'Card',
        'type': 'creditCard',
        'balanceCents': 100,
        'source': 'plaid',
        'itemId': 'item1',
        'plaidFields': ['balanceCents', 'apr'],
        'lastStatementBalanceCents': 170877,
      });
      expect(a.isLinked, isTrue);
      expect(a.fromBank('apr'), isTrue);
      expect(a.fromBank('promoApr'), isFalse);
      expect(a.lastStatementBalanceCents, 170877);
      // The app never writes server-only fields back.
      expect(a.toMap().containsKey('itemId'), isFalse);
      expect(a.toMap().containsKey('plaidFields'), isFalse);
    });

    test('transaction parsing and labels', () {
      final t = Txn.fromMap('x', {
        'accountId': 'card',
        'amountCents': -1999,
        'date': '2026-12-03',
        'name': 'REFUND',
        'pfcPrimary': 'GENERAL_MERCHANDISE',
      });
      expect(t.date, DateTime(2026, 12, 3));
      expect(t.isOutflow, isFalse);
      expect(t.title, 'REFUND');
      expect(t.categoryLabel, 'General merchandise');
    });

    test('connection status', () {
      final c = Connection.fromMap('i', {'institutionName': 'Chase', 'status': 'login_required'});
      expect(c.status, ConnectionStatus.loginRequired);
      expect(c.needsAttention, isTrue);
      expect(c.status.fixedBySignIn, isTrue);
      expect(Connection.fromMap('i', {'status': 'ok', 'newAccountsAvailable': true}).needsAttention, isTrue);
      expect(Connection.fromMap('i', {}).needsAttention, isFalse);
    });
  });

  testWidgets('activity: one feed across accounts, grouped by day, filterable', (tester) async {
    final repo = MemoryRepository(accounts: const [card, checking], transactions: txns);
    await pump(tester, repo, ActivityScreen(today: today));

    expect(find.text('Starbucks'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('SparkFun'), findsOneWidget);
    expect(find.text('ACME PAYROLL'), findsOneWidget);
    expect(find.text(r'+$2,500.00'), findsOneWidget);
    expect(find.text(r'-$89.40'), findsOneWidget);
    expect(find.text('Old Navy'), findsNothing); // older than 30 days

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search')), 'spark');
    await tester.pumpAndSettle();
    expect(find.text('SparkFun'), findsOneWidget);
    expect(find.text('Starbucks'), findsNothing);

    await tester.tap(find.text('SparkFun'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('categoryRow')), findsOneWidget);
  });

  testWidgets('activity: empty state before any bank is linked', (tester) async {
    await pump(tester, MemoryRepository(), ActivityScreen(today: today));
    expect(find.text('Link a bank to see your purchases'), findsOneWidget);
  });

  testWidgets('accounts: linked banks listed; linked account fields from the bank are locked', (tester) async {
    final repo = MemoryRepository(
      accounts: const [card, checking],
      connections: [Connection(id: 'item1', institutionName: 'First Platypus Bank', lastSyncedAt: DateTime.now())],
    );
    await pump(tester, repo, const AccountsScreen());
    expect(find.text('Linked banks'), findsOneWidget);
    expect(find.text('First Platypus Bank'), findsOneWidget);

    await tester.tap(find.text('Plaid Credit Card ··3333'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountEditor), findsOneWidget);
    expect(find.text('Linked to First Platypus Bank'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsNothing);

    TextField field(String key) =>
        tester.widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)));
    expect(field('balance').enabled, isFalse);
    expect(field('apr').enabled, isFalse);
    expect(field('due').enabled, isFalse);
    // Plaid never sends this one, so it stays editable.
    await tester.scrollUntilVisible(
      find.text('Promo rate'),
      200,
      scrollable: find.descendant(of: find.byType(AccountEditor), matching: find.byType(Scrollable)).first,
    );
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Promo rate')).onChanged, isNotNull);
  });
}
