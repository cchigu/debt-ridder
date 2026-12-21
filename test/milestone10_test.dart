import 'dart:io';

import 'package:debt_ridder/data/finance_data.dart';
import 'package:debt_ridder/data/repository.dart';
import 'package:debt_ridder/data/settings.dart';
import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/widget_summary.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/bill.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:debt_ridder/services/home_widget.dart';
import 'package:debt_ridder/theme.dart';
import 'package:debt_ridder/widgets/app_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final now = DateTime(2026, 12, 21, 10);
var _n = 0;

Txn pay(DateTime d) => Txn(
  id: 'w${_n++}',
  accountId: 'chk',
  amountCents: -200000,
  date: d,
  name: 'ACME CORP DES:PAYROLL',
  pfcPrimary: 'INCOME',
  pfcDetailed: 'INCOME_WAGES',
);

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

/// Every other Friday, the last Dec 18: next payday Jan 1.
final paychecks = [for (var i = 0; i < 6; i++) pay(DateTime(2026, 12, 18 - 14 * i))];

MemoryRepository repo({List<Account> accounts = const [checking, visa]}) =>
    MemoryRepository(accounts: accounts, categories: defaultCategories, transactions: paychecks, bills: [rent]);

class FakeWidget implements WidgetService {
  final shown = <WidgetSummary>[];

  @override
  Future<void> show(WidgetSummary s) async => shown.add(s);
}

class FakeAuthenticator implements Authenticator {
  bool pass = true;
  bool supported = true;
  int asked = 0;

  @override
  Future<bool> available() async => supported;

  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return pass;
  }
}

Future<Settings> settings({bool lock = false}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final s = await Settings.load();
  if (lock) await s.setAppLock(true);
  return s;
}

void main() {
  group('home-screen widget', () {
    test('safe to spend, the next bill and an overdraft warning', () async {
      final data = FinanceData(repo(), clock: () => now);
      addTearDown(data.dispose);
      await pumpEventQueue();
      final s = data.widgetSummary(now);
      expect(s.title, 'Safe to spend until payday, Fri, Jan 1');
      expect(s.amount, r'-$540', reason: r'$1,000 − $40 Visa minimum − $1,500 rent');
      expect(s.negative, isTrue);
      expect(s.perDay, '');
      expect(s.nextBill, contains('Mon, Dec 28'));
      expect(s.warning, r'Checking may go below $0 on Mon, Dec 28');
      expect(s.updated.replaceAll('\u202f', ' '), 'Updated 10:00 AM', reason: 'intl puts a narrow space before AM');
      expect(s.toMap()['negative'], '1');
    });

    test('without checking: no safe-to-spend, still the next bill', () async {
      final data = FinanceData(repo(accounts: const [visa]), clock: () => now);
      addTearDown(data.dispose);
      await pumpEventQueue();
      final s = data.widgetSummary(now);
      expect(s.amount, 'Add a checking account');
      expect(s.warning, '');
      expect(s.nextBill, startsWith('Next: '));
    });

    testWidgets('redrawn when the data changes, not otherwise', (tester) async {
      final w = FakeWidget();
      final r = repo();
      final data = FinanceData(r, homeWidget: w, clock: () => now);
      addTearDown(data.dispose);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(w.shown.length, 1);
      await r.saveAccount(checking.copyWith(balanceCents: 400000));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(w.shown.length, 2);
      expect(w.shown.last.amount, r'$2,460');
      expect(w.shown.last.negative, isFalse);
      data.notifyListeners();
      await tester.pump(const Duration(seconds: 3));
      expect(w.shown.length, 2);
    });
  });

  group('fingerprint lock', () {
    Future<(FakeAuthenticator, DateTime Function(), void Function(Duration))> pumpLock(
      WidgetTester tester,
      Settings s,
    ) async {
      final auth = FakeAuthenticator();
      var t = now;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          builder: (context, child) => AppLock(settings: s, authenticator: auth, clock: () => t, child: child!),
          home: const Scaffold(body: Text('Balances')),
        ),
      );
      await tester.pumpAndSettle();
      return (auth, () => t, (Duration d) => t = t.add(d));
    }

    void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
      for (final s in states) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    testWidgets('off: nothing in the way', (tester) async {
      final (auth, _, _) = await pumpLock(tester, await settings());
      expect(find.byKey(const Key('lockCover')), findsNothing);
      expect(auth.asked, 0);
    });

    testWidgets('on: asks at start; unlocks only when it passes', (tester) async {
      final s = await settings(lock: true);
      final auth = FakeAuthenticator()..pass = false;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AppLock(settings: s, authenticator: auth, child: child!),
          home: const Scaffold(body: Text('Balances')),
        ),
      );
      await tester.pumpAndSettle();
      expect(auth.asked, 1);
      expect(find.text('Debt Ridder is locked'), findsOneWidget);
      auth.pass = true;
      await tester.tap(find.byKey(const Key('unlock')));
      await tester.pumpAndSettle();
      expect(auth.asked, 2);
      expect(find.byKey(const Key('lockCover')), findsNothing);
    });

    testWidgets('hidden in the background; locks again only after a minute away', (tester) async {
      final s = await settings(lock: true);
      final (auth, _, advance) = await pumpLock(tester, s);
      expect(find.byKey(const Key('lockCover')), findsNothing, reason: 'passed at start');

      lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      await tester.pump();
      expect(find.byKey(const Key('lockCover')), findsOneWidget, reason: 'no numbers in recent apps');
      expect(find.byKey(const Key('unlock')), findsNothing);
      advance(const Duration(seconds: 30));
      lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lockCover')), findsNothing);
      expect(auth.asked, 1);

      lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      advance(const Duration(minutes: 2));
      lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pumpAndSettle();
      expect(auth.asked, 2);
      expect(find.byKey(const Key('lockCover')), findsNothing, reason: 'the fake passes');
    });

    testWidgets('turning it off removes the cover', (tester) async {
      final s = await settings(lock: true);
      final auth = FakeAuthenticator()..pass = false;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AppLock(settings: s, authenticator: auth, child: child!),
          home: const Scaffold(body: Text('Balances')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lockCover')), findsOneWidget);
      await s.setAppLock(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lockCover')), findsNothing);
    });

    test('the setting is kept on the phone', () async {
      final s = await settings();
      expect(s.appLock, isFalse);
      await s.setAppLock(true);
      final again = await Settings.load();
      expect(again.appLock, isTrue);
    });
  });

  test('app icon: adaptive icon and every density', () {
    const res = 'android/app/src/main/res';
    expect(File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync(), contains('ic_launcher_foreground'));
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('$res/mipmap-$d/ic_launcher.png').existsSync(), isTrue, reason: d);
      expect(File('$res/mipmap-$d/ic_launcher_foreground.png').existsSync(), isTrue, reason: d);
    }
    expect(File('$res/drawable/ic_stat_money.xml').existsSync(), isTrue);
  });
}
