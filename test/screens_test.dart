import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/screens/accounts_screen.dart';
import 'package:debt_ridder/screens/categories_screen.dart';
import 'package:debt_ridder/screens/home_screen.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<FinanceData> pump(WidgetTester tester, MemoryRepository repo, Widget screen) async {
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
  testWidgets('home: empty state invites adding an account', (tester) async {
    await pump(tester, MemoryRepository(), const HomeScreen());
    expect(find.text('Add your cards and loans'), findsOneWidget);
    expect(find.text('Add an account'), findsOneWidget);
  });

  testWidgets('home: totals, credit used and what is due', (tester) async {
    final repo = MemoryRepository(
      accounts: const [
        Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 200000),
        Account(
          id: 'card',
          name: 'Freedom',
          type: AccountType.creditCard,
          balanceCents: 250000,
          creditLimitCents: 1000000,
          minPaymentCents: 7500,
          dueDay: 28,
        ),
      ],
    );
    await pump(tester, repo, HomeScreen(today: DateTime(2026, 12, 21)));
    await tester.scrollUntilVisible(find.text('25%'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text(r'$2,500'), findsWidgets); // total debt
    expect(find.text('25%'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Due Dec 28'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Coming up'), findsOneWidget);
    expect(find.textContaining('Due Dec 28'), findsOneWidget);
    expect(find.textContaining('in 7 days'), findsOneWidget);
  });

  testWidgets('accounts: add a credit card through the form', (tester) async {
    final repo = MemoryRepository();
    await pump(tester, repo, const AccountsScreen());

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(find.text('Amount owed'), findsOneWidget); // credit card is the default type

    // Saving empty shows what's missing.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Give it a name'), findsOneWidget);
    expect(find.text('Enter an amount'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('name')), 'Freedom');
    await tester.enterText(find.byKey(const Key('balance')), '1,234.56');
    await tester.enterText(find.byKey(const Key('limit')), '5000');
    await tester.enterText(find.byKey(const Key('apr')), '101');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Between 0 and 100'), findsOneWidget);
    expect(repo.accounts, isEmpty);

    await tester.enterText(find.byKey(const Key('apr')), '24.99');
    await tester.enterText(find.byKey(const Key('min')), '35');
    await tester.enterText(find.byKey(const Key('due')), '15');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repo.accounts, hasLength(1));
    final a = repo.accounts.single;
    expect(a.type, AccountType.creditCard);
    expect(a.balanceCents, 123456);
    expect(a.creditLimitCents, 500000);
    expect(a.apr, 24.99);
    expect(a.minPaymentCents, 3500);
    expect(a.dueDay, 15);

    // Back on the list, grouped under Credit cards.
    expect(find.text('Credit cards'), findsOneWidget);
    expect(find.text('Freedom'), findsOneWidget);
    expect(find.textContaining('24.99% APR'), findsOneWidget);
  });

  testWidgets('categories: defaults appear grouped; built-ins can\'t be deleted', (tester) async {
    final repo = MemoryRepository();
    await repo.ensureDefaultCategories();
    await pump(tester, repo, const CategoriesScreen());

    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Paycheck'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);

    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsNothing);
    expect(find.text('Built-in categories can be hidden but not deleted.'), findsOneWidget);
  });

  testWidgets('categories: add a custom one', (tester) async {
    final repo = MemoryRepository();
    await repo.ensureDefaultCategories();
    final before = repo.categories.length;
    await pump(tester, repo, const CategoriesScreen());

    await tester.tap(find.text('Add category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('categoryName')), 'Pets');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repo.categories.length, before + 1);
    expect(repo.categories.where((c) => c.name == 'Pets').single.builtIn, isFalse);
  });
}
