import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/activity_filter.dart';
import 'package:debt_ridder/logic/categorize.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/models/rule.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/models/txn_edit.dart';
import 'package:debt_ridder/screens/activity_screen.dart';
import 'package:debt_ridder/screens/rules_screen.dart';
import 'package:debt_ridder/screens/split_editor.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 21);
final cats = defaultCategories;

Txn txn(
  String id,
  int cents, {
  String account = 'card',
  String name = 'Thing',
  String? merchant,
  String? pfc,
  String? detail,
  String? pendingId,
  DateTime? date,
}) => Txn(
  id: id,
  accountId: account,
  amountCents: cents,
  date: date ?? DateTime(2026, 12, 20),
  name: name,
  merchantName: merchant,
  pfcPrimary: pfc,
  pfcDetailed: detail,
  pendingTransactionId: pendingId,
);

Categorizer cz({List<Rule> rules = const [], List<TxnEdit> edits = const []}) =>
    Categorizer(categories: cats, rules: rules, edits: {for (final e in edits) e.txnId: e});

Future<FinanceData> pump(WidgetTester tester, MemoryRepository repo, Widget screen) async {
  // A phone-sized screen (about the S23 Ultra's).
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
  group('automatic category', () {
    test('maps Plaid categories onto built-ins', () {
      expect(automaticCategory('FOOD_AND_DRINK', 'FOOD_AND_DRINK_GROCERIES'), 'groceries');
      expect(automaticCategory('FOOD_AND_DRINK', 'FOOD_AND_DRINK_COFFEE'), 'coffee');
      expect(automaticCategory('FOOD_AND_DRINK', 'FOOD_AND_DRINK_RESTAURANT'), 'dining');
      expect(automaticCategory('INCOME', 'INCOME_WAGES'), 'paycheck');
      expect(automaticCategory('INCOME', 'INCOME_DIVIDENDS'), 'other_income');
      expect(automaticCategory('LOAN_PAYMENTS', 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'), 'card_payment');
      expect(automaticCategory('LOAN_PAYMENTS', 'LOAN_PAYMENTS_CAR_PAYMENT'), 'loan_payment');
      expect(automaticCategory('TRANSFER_OUT', 'TRANSFER_OUT_SAVINGS'), 'savings');
      expect(automaticCategory('TRANSFER_IN', 'TRANSFER_IN_ACCOUNT_TRANSFER'), 'transfer');
      expect(automaticCategory('RENT_AND_UTILITIES', 'RENT_AND_UTILITIES_RENT'), 'housing');
      expect(automaticCategory('RENT_AND_UTILITIES', 'RENT_AND_UTILITIES_INTERNET_AND_CABLE'), 'phone_internet');
      expect(automaticCategory('TRANSPORTATION', 'TRANSPORTATION_GAS'), 'gas');
      expect(automaticCategory('BANK_FEES', 'BANK_FEES_INTEREST_CHARGE'), 'interest_fees');
      expect(automaticCategory(null, null), 'uncategorized');
      expect(automaticCategory(null, null, outflow: false), 'other_income');
    });

    test('every automatic id is a built-in category', () {
      final ids = {for (final c in cats) c.id};
      const primaries = [
        'INCOME',
        'TRANSFER_IN',
        'TRANSFER_OUT',
        'LOAN_PAYMENTS',
        'BANK_FEES',
        'ENTERTAINMENT',
        'FOOD_AND_DRINK',
        'GENERAL_MERCHANDISE',
        'HOME_IMPROVEMENT',
        'MEDICAL',
        'PERSONAL_CARE',
        'GENERAL_SERVICES',
        'GOVERNMENT_AND_NON_PROFIT',
        'TRANSPORTATION',
        'TRAVEL',
        'RENT_AND_UTILITIES',
        'LOAN_DISBURSEMENTS',
      ];
      for (final p in primaries) {
        expect(ids, contains(automaticCategory(p, null)), reason: p);
      }
    });
  });

  group('categorizer', () {
    final amazon = txn('a', 3000, name: 'AMZN Mktp US*2K4', pfc: 'GENERAL_MERCHANDISE');
    final rule = Rule(id: 'r', pattern: 'amzn mktp', renameTo: 'Amazon', categoryId: 'gifts');

    test('automatic, then rule, then hand edit', () {
      expect(cz().of(amazon).categoryId, 'shopping');
      expect(cz().of(amazon).source, CategorySource.automatic);

      final byRule = cz(rules: [rule]).of(amazon);
      expect(byRule.categoryId, 'gifts');
      expect(byRule.title, 'Amazon');
      expect(byRule.source, CategorySource.rule);

      final byHand = cz(
        rules: [rule],
        edits: [const TxnEdit(txnId: 'a', categoryId: 'groceries', rename: 'Groceries run')],
      ).of(amazon);
      expect(byHand.categoryId, 'groceries');
      expect(byHand.title, 'Groceries run');
      expect(byHand.source, CategorySource.manual);
      expect(byHand.rule, rule);
    });

    test('first rule in order wins; account-only rules; match modes', () {
      final broad = Rule(id: 'b', pattern: 'amzn', categoryId: 'shopping', order: 1);
      final narrow = Rule(id: 'n', pattern: 'AMZN Mktp', categoryId: 'gifts', order: 0);
      expect(cz(rules: [broad, narrow]).of(amazon).categoryId, 'gifts');

      final otherAccount = Rule(id: 'o', pattern: 'amzn', categoryId: 'travel', accountId: 'chk');
      expect(cz(rules: [otherAccount]).of(amazon).categoryId, 'shopping');

      expect(Rule(id: 'x', pattern: 'amzn', mode: MatchMode.startsWith, categoryId: 'gifts').matches(amazon), isTrue);
      expect(Rule(id: 'x', pattern: 'mktp', mode: MatchMode.startsWith, categoryId: 'gifts').matches(amazon), isFalse);
      expect(Rule(id: 'x', pattern: 'amzn mktp', mode: MatchMode.equals, categoryId: 'gifts').matches(amazon), isFalse);
      // Matches Plaid's merchant name too.
      expect(
        Rule(
          id: 'x',
          pattern: 'starbucks',
          categoryId: 'coffee',
        ).matches(txn('s', 5, name: 'SQ *SBUX 123', merchant: 'Starbucks')),
        isTrue,
      );
      // A rule that does nothing is ignored.
      expect(
        cz(
          rules: [const Rule(id: 'z', pattern: 'amzn')],
        ).of(amazon).source,
        CategorySource.automatic,
      );
    });

    test('an edit made while pending carries over to the posted transaction', () {
      final posted = txn('posted', 3000, name: 'AMZN Mktp', pendingId: 'pend');
      final c = cz(
        edits: [const TxnEdit(txnId: 'pend', categoryId: 'travel')],
      );
      expect(c.of(posted).categoryId, 'travel');
      expect(c.of(posted).edit?.txnId, 'pend');
    });

    test('unknown or deleted category falls back to Uncategorized', () {
      expect(
        cz(
          edits: [const TxnEdit(txnId: 'a', categoryId: 'gone')],
        ).of(amazon).categoryId,
        'uncategorized',
      );
    });

    test('splits, and totals leave out transfers and card payments', () {
      final target = txn('t', 10000, merchant: 'Target', pfc: 'GENERAL_MERCHANDISE');
      final paycheck = txn('p', -250000, pfc: 'INCOME', detail: 'INCOME_WAGES', account: 'chk');
      final cardPay = txn(
        'cp',
        50000,
        pfc: 'LOAN_PAYMENTS',
        detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT',
        account: 'chk',
      );
      final cardPayIn = txn('cpi', -50000, pfc: 'LOAN_PAYMENTS', detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT');
      final interest = txn('i', 1234, pfc: 'BANK_FEES', detail: 'BANK_FEES_INTEREST_CHARGE');
      final refund = txn('rf', -2000, pfc: 'GENERAL_MERCHANDISE');
      final split = TxnEdit(txnId: 't', splits: const [TxnSplit('groceries', 6000), TxnSplit('shopping', 4000)]);

      final c = cz(edits: [split]);
      expect(c.of(target).isSplit, isTrue);
      final all = [target, paycheck, cardPay, cardPayIn, interest, refund];
      final t = c.totals(all);
      expect(t.spentCents, 10000 + 1234 - 2000);
      expect(t.incomeCents, 250000);
      expect(t.notCountedCents, 0);
      expect(c.spendingByCategory(all), {
        'groceries': 6000,
        'shopping': 4000 - 2000,
        'paycheck': -250000,
        'interest_fees': 1234,
      });
    });
  });

  group('filter with categories', () {
    final list = [
      txn('g', 5000, pfc: 'FOOD_AND_DRINK', detail: 'FOOD_AND_DRINK_GROCERIES'),
      txn('p', -100000, pfc: 'INCOME', detail: 'INCOME_WAGES'),
      txn('cp', 20000, pfc: 'LOAN_PAYMENTS', detail: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'),
      txn('sp', 9000, name: 'Costco'),
    ];
    final c = cz(
      rules: [const Rule(id: 'r', pattern: 'costco', renameTo: 'Costco Wholesale')],
      edits: [
        const TxnEdit(txnId: 'sp', splits: [TxnSplit('groceries', 6000), TxnSplit('savings', 3000)]),
      ],
    );
    List<String> ids(ActivityFilter f) => [for (final t in f.apply(list, today, cz: c)) t.id];

    test('spending / income / transfers go by category', () {
      expect(ids(const ActivityFilter(flow: MoneyFlow.spending)), ['g', 'sp']);
      expect(ids(const ActivityFilter(flow: MoneyFlow.income)), ['p']);
      expect(ids(const ActivityFilter(flow: MoneyFlow.notCounted)), ['cp', 'sp']);
    });

    test('by category, including split parts; search finds new names and category names', () {
      expect(ids(const ActivityFilter(categoryIds: {'groceries'})), ['g', 'sp']);
      expect(ids(const ActivityFilter(categoryIds: {'card_payment', 'paycheck'})), ['p', 'cp']);
      expect(ids(const ActivityFilter(query: 'wholesale')), ['sp']);
      expect(ids(const ActivityFilter(query: 'credit card payment')), ['cp']);
    });
  });

  group('storage', () {
    test('rule and edit survive a round trip', () {
      const r = Rule(
        id: 'r',
        pattern: 'Uber',
        mode: MatchMode.startsWith,
        accountId: 'card',
        renameTo: 'Uber',
        categoryId: 'car',
        order: 3,
      );
      final back = Rule.fromMap('r', r.toMap());
      expect(
        [back.pattern, back.mode, back.accountId, back.renameTo, back.categoryId, back.order],
        ['Uber', MatchMode.startsWith, 'card', 'Uber', 'car', 3],
      );
      expect(Rule.fromMap('r', {'pattern': 'x', 'renameTo': '  '}).renameTo, isNull);

      const e = TxnEdit(txnId: 't', rename: 'Lunch', splits: [TxnSplit('dining', 700), TxnSplit('coffee', 300)]);
      final eb = TxnEdit.fromMap('t', e.toMap());
      expect(eb.rename, 'Lunch');
      expect(eb.splits, e.splits);
      expect(const TxnEdit(txnId: 't').isEmpty, isTrue);
    });

    test('saving an empty edit removes it; rules reorder', () async {
      final repo = MemoryRepository();
      await repo.saveEdit(const TxnEdit(txnId: 't', categoryId: 'gifts'));
      expect(repo.edits.keys, ['t']);
      await repo.saveEdit(const TxnEdit(txnId: 't'));
      expect(repo.edits, isEmpty);

      await repo.saveRule(const Rule(id: 'a', pattern: 'a', categoryId: 'gifts', order: 0));
      await repo.saveRule(const Rule(id: 'b', pattern: 'b', categoryId: 'gifts', order: 1));
      await repo.reorderRules([repo.rules[1], repo.rules[0]]);
      expect([for (final r in repo.rules) r.id], ['b', 'a']);
    });
  });

  testWidgets('change a category: "every time" makes a rule that sorts the others too', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: [
        txn(
          's1',
          589,
          name: 'SQ *SBUX',
          merchant: 'Starbucks',
          pfc: 'FOOD_AND_DRINK',
          detail: 'FOOD_AND_DRINK_RESTAURANT',
        ),
        txn(
          's2',
          650,
          name: 'SQ *SBUX',
          merchant: 'Starbucks',
          pfc: 'FOOD_AND_DRINK',
          detail: 'FOOD_AND_DRINK_RESTAURANT',
          date: DateTime(2026, 12, 19),
        ),
      ],
    );
    await pump(tester, repo, ActivityScreen(today: today));
    expect(find.text('Dining out'), findsNWidgets(2));

    await tester.tap(find.text('Starbucks').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('categoryRow')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Coffee & snacks'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Coffee & snacks'));
    await tester.pumpAndSettle();
    expect(find.text('Just this one'), findsOneWidget);
    await tester.tap(find.text('Every time'));
    await tester.pumpAndSettle();

    expect(repo.rules.single.pattern, 'Starbucks');
    expect(repo.rules.single.categoryId, 'coffee');
    expect(repo.edits, isEmpty);
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();
    expect(find.text('Coffee & snacks'), findsNWidgets(2));
    expect(find.text('Dining out'), findsNothing);
  });

  testWidgets('change a category for just one transaction', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: [txn('s1', 589, merchant: 'Starbucks', pfc: 'FOOD_AND_DRINK')],
    );
    await pump(tester, repo, ActivityScreen(today: today));
    await tester.tap(find.text('Starbucks'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('categoryRow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Just this one'));
    await tester.pumpAndSettle();
    expect(repo.edits['s1']?.categoryId, 'groceries');
    expect(repo.rules, isEmpty);
    expect(find.text('Chosen by you'), findsOneWidget);
  });

  testWidgets('split editor only saves when the parts add up', (tester) async {
    final t = txn('t', 10000, merchant: 'Target', pfc: 'GENERAL_MERCHANDISE');
    final repo = MemoryRepository(categories: cats, transactions: [t]);
    final data = await pump(tester, repo, const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          data: data,
          child: Builder(
            builder: (context) => TextButton(onPressed: () => openSplitEditor(context, t), child: const Text('open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('splitAmount0')), '60');
    await tester.enterText(find.byKey(const Key('splitAmount1')), '30');
    await tester.pump();
    expect(find.text(r'$10.00 left'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(repo.edits, isEmpty);

    await tester.enterText(find.byKey(const Key('splitAmount1')), '40');
    await tester.pump();
    expect(find.text('All assigned'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.edits['t']?.splits, const [TxnSplit('shopping', 6000), TxnSplit('uncategorized', 4000)]);
  });

  testWidgets('rule editor shows matches and needs an action', (tester) async {
    final repo = MemoryRepository(
      categories: cats,
      transactions: [
        txn('a', 3000, name: 'AMZN Mktp US'),
        txn('b', 2000, name: 'AMZN Mktp CA'),
        txn('c', 100, name: 'Shell'),
      ],
    );
    await pump(tester, repo, const RuleEditor());
    await tester.enterText(find.byKey(const Key('rulePattern')), 'amzn');
    await tester.pump();
    expect(find.text('2 transactions match'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Choose a category or a new name'), findsOneWidget);
    expect(repo.rules, isEmpty);

    await tester.enterText(find.byKey(const Key('ruleRename')), 'Amazon');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.rules.single.renameTo, 'Amazon');
    expect(repo.rules.single.categoryId, isNull);
  });
}
