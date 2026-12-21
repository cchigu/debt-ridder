import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/models/connection.dart';
import 'package:debt_ridder/services/bank.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/bank_actions.dart';
import 'package:debt_ridder/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSession implements LinkSession {
  FakeSession(this.outcome, {this.environment = 'production', this.loginsUsed = 3});

  final LinkOutcome outcome;
  @override
  final String environment;
  @override
  final int loginsUsed;
  int opened = 0;

  @override
  Future<LinkOutcome> open() async {
    opened++;
    return outcome;
  }
}

class FakeBank implements BankService {
  FakeBank(this.session);

  final FakeSession session;
  int cleared = 0;

  @override
  Future<LinkSession> prepare({String? itemId, bool newAccounts = false}) async => session;

  @override
  Future<void> refresh({String? itemId}) async {}

  @override
  Future<void> remove(String itemId) async {}

  @override
  Future<int> clearTestData() async => ++cleared;
}

const chase = Connection(id: 'c1', institutionName: 'Chase', environment: 'production');
const testBank = Connection(id: 't1', institutionName: 'First Platypus Bank', environment: 'sandbox');

Future<void> pumpLinkButton(WidgetTester tester, FakeBank bank) async {
  final data = FinanceData(
    MemoryRepository(categories: defaultCategories, connections: const [chase, testBank]),
    bank: bank,
  );
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppScope(
        data: data,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => linkBank(context), child: const Text('Link')),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Link'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('before linking: slots used and the real banks already linked', (tester) async {
    final bank = FakeBank(FakeSession(const LinkCancelled()));
    await pumpLinkButton(tester, bank);
    expect(find.textContaining('You\'ve linked 3 of 10 bank logins'), findsOneWidget);
    expect(find.text('Already linked: Chase.'), findsOneWidget, reason: 'test banks aren\'t listed');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(bank.session.opened, 1);
  });

  testWidgets('a bank that\'s already linked is stopped; linking anyway is a choice', (tester) async {
    var anyway = 0;
    final bank = FakeBank(
      FakeSession(
        LinkDuplicate('Chase', () async {
          anyway++;
          return const LinkLinked('Chase');
        }),
      ),
    );
    await pumpLinkButton(tester, bank);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Chase is already linked'), findsOneWidget);
    expect(find.textContaining('no slot was used'), findsOneWidget);
    expect(find.textContaining('1 of your 7 remaining slots'), findsOneWidget);

    await tester.tap(find.text('Don\'t link'));
    await tester.pumpAndSettle();
    expect(anyway, 0);

    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linkAnyway')));
    await tester.pumpAndSettle();
    expect(anyway, 1);
    expect(find.textContaining('Linked Chase'), findsOneWidget);
  });

  testWidgets('in test mode the dialog explains the fake banks', (tester) async {
    await pumpLinkButton(tester, FakeBank(FakeSession(const LinkCancelled(), environment: 'sandbox')));
    expect(find.text('Link a test bank'), findsOneWidget);
    expect(find.text('Already linked: First Platypus Bank.'), findsNothing);
  });
}
