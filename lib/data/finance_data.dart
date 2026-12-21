import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/account.dart';
import '../models/bill.dart';
import '../models/category.dart';
import '../logic/bills.dart';
import '../logic/categorize.dart';
import '../logic/debt_plan.dart';
import '../logic/income.dart';
import '../logic/monthly.dart';
import '../models/budget.dart';
import '../models/connection.dart';
import '../services/notifications.dart';
import '../services/reminders.dart';
import '../logic/reminders.dart';
import '../models/income_override.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
import '../services/bank.dart';
import 'repository.dart';

/// The signed-in person's latest accounts and categories, watched once and
/// shared by every screen.
class FinanceData extends ChangeNotifier {
  FinanceData(this.repo, {this.bank, this.notifications, this.reminders, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    addListener(_scheduleReminders);
    _subs = [
      repo.watchAccounts().listen((v) {
        accounts = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchCategories().listen((v) {
        categories = v;
        _categorizer = null;
        notifyListeners();
      }, onError: _failed),
      repo.watchTransactions().listen((v) {
        transactions = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchConnections().listen((v) {
        connections = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchRules().listen((v) {
        rules = v;
        _categorizer = null;
        notifyListeners();
      }, onError: _failed),
      repo.watchBudgets().listen((v) {
        budgets = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchPrefs().listen((v) {
        prefs = v;
        if ((v.budgetAlerts || v.priceAlerts) && !_registered) _registerAlerts(v);
        notifyListeners();
      }, onError: _failed),
      repo.watchBills().listen((v) {
        billOverrides = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchIncomeOverrides().listen((v) {
        incomeOverrides = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchEdits().listen((v) {
        edits = v;
        _categorizer = null;
        notifyListeners();
      }, onError: _failed),
    ];
  }

  final FinanceRepository repo;

  /// Linking banks through Plaid. Null in tests that don't need it.
  final BankService? bank;
  late final List<StreamSubscription<Object?>> _subs;

  /// Null until the first load.
  List<Account>? accounts;
  List<Category>? categories;
  List<Txn>? transactions;
  List<Connection>? connections;
  List<Rule>? rules;
  Map<String, TxnEdit>? edits;
  Object? error;

  Map<String, IncomeOverride>? incomeOverrides;
  Map<String, BillOverride>? billOverrides;

  /// By category id.
  Map<String, Budget>? budgets;
  UserPrefs prefs = const UserPrefs();

  /// Null in tests.
  final NotificationService? notifications;

  /// Scheduled bill reminders on this phone. Null in tests.
  final ReminderService? reminders;
  final DateTime Function() _clock;
  Timer? _reminderTimer;
  String? _reminderSignature;

  /// Everything is loaded that reminders depend on.
  bool get _loaded => accounts != null && transactions != null && categories != null && billOverrides != null;

  /// Reschedules reminders a moment after data stops changing.
  void _scheduleReminders() {
    final r = reminders;
    if (r == null || !_loaded) return;
    _reminderTimer?.cancel();
    _reminderTimer = Timer(const Duration(seconds: 2), () {
      final now = _clock();
      final list = prefs.billReminders
          ? buildReminders(bills: bills(now), debts: debtPlan(now), now: now, daysBefore: prefs.reminderDays)
          : const <Reminder>[];
      final sig = list.map((x) => x.signature).join('\n');
      if (sig == _reminderSignature) return;
      _reminderSignature = sig;
      unawaited(r.replaceAll(list).catchError((Object _) {}));
    });
  }

  /// Turns bill reminders on (asking the phone's permission) or off. False
  /// if the person said no to notifications.
  Future<bool> setBillReminders(bool on) async {
    if (on && reminders != null && !await reminders!.enable()) return false;
    await repo.savePrefs(prefs.copyWith(billReminders: on));
    return true;
  }

  /// Turns price-increase alerts on (asking the phone's permission) or off.
  Future<bool> setPriceAlerts(bool on) async {
    if (on && notifications != null && !await notifications!.enable(repo)) return false;
    _registered = on || prefs.budgetAlerts;
    await repo.savePrefs(prefs.copyWith(priceAlerts: on, utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes));
    return true;
  }

  bool _registered = false;

  /// Alerts are on: make sure the server has this phone's address and
  /// time zone.
  void _registerAlerts(UserPrefs p) {
    _registered = true;
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    if (p.utcOffsetMinutes != offset) unawaited(repo.savePrefs(p.copyWith(utcOffsetMinutes: offset)));
    final n = notifications;
    if (n != null) unawaited(n.register(repo).catchError((Object _) {}));
  }

  /// Turns budget alerts on (asking the phone's permission) or off. False
  /// if the person said no to notifications.
  Future<bool> setBudgetAlerts(bool on) async {
    if (on && notifications != null && !await notifications!.enable(repo)) return false;
    _registered = on || prefs.priceAlerts;
    await repo.savePrefs(prefs.copyWith(budgetAlerts: on, utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes));
    return true;
  }

  Categorizer? _categorizer;

  /// Month-by-month spending and income as of [today].
  MonthlyReport report(DateTime today) => MonthlyReport.of(categorizer, transactions ?? const [], today);

  /// What to pay on each card and loan, and the payoff plan, as of [today].
  DebtPlan debtPlan(DateTime today) => DebtPlan.of(
    accounts: accounts ?? const [],
    txns: transactions ?? const [],
    cz: categorizer,
    prefs: prefs,
    today: today,
  );

  /// Bills and subscriptions as of [today].
  BillPlan bills(DateTime today) =>
      detectBills(categorizer, transactions ?? const [], today, overrides: billOverrides ?? const {});

  /// Income sources and the pay schedule as of [today].
  IncomePlan income(DateTime today) =>
      detectIncome(categorizer, transactions ?? const [], today, overrides: incomeOverrides ?? const {});

  /// Names and categories for transactions, rebuilt when categories, rules
  /// or edits change.
  Categorizer get categorizer => _categorizer ??= Categorizer(
    categories: categories ?? const [],
    rules: rules ?? const [],
    edits: edits ?? const {},
  );

  Account? accountById(String id) {
    for (final a in accounts ?? const <Account>[]) {
      if (a.id == id) return a;
    }
    return null;
  }

  Connection? connectionById(String? id) {
    for (final c in connections ?? const <Connection>[]) {
      if (c.id == id) return c;
    }
    return null;
  }

  void _failed(Object e) {
    error = e;
    notifyListeners();
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
