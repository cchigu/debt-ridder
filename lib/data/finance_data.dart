import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/account.dart';
import '../models/bill.dart';
import '../models/category.dart';
import '../models/credit_score.dart';
import '../logic/bills.dart';
import '../logic/categorize.dart';
import '../logic/debt_plan.dart';
import '../logic/bill_calendar.dart';
import '../logic/credit_score.dart';
import '../logic/budget.dart';
import '../logic/forecast.dart';
import '../logic/income.dart';
import '../logic/net_worth.dart';
import '../logic/monthly.dart';
import '../models/budget.dart';
import '../models/connection.dart';
import '../services/notifications.dart';
import '../services/reminders.dart';
import '../logic/reminders.dart';
import '../logic/widget_summary.dart';
import '../services/home_widget.dart';
import '../models/income_override.dart';
import '../models/net_worth.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
import '../services/bank.dart';
import 'repository.dart';

/// The signed-in person's latest accounts and categories, watched once and
/// shared by every screen.
class FinanceData extends ChangeNotifier {
  FinanceData(
    this.repo, {
    this.bank,
    this.notifications,
    this.reminders,
    this.recordNetWorth = false,
    this.homeWidget,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    addListener(_scheduleReminders);
    addListener(_scheduleWidget);
    addListener(_saveNetWorth);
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
      repo.watchNetWorth().listen((v) {
        netWorthSnapshots = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchCreditScores().listen((v) {
        creditScores = v;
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

  /// Saved months of net worth, by "2026-12".
  Map<String, NetWorthSnapshot>? netWorthSnapshots;

  /// Typed-in credit scores, by "2026-12".
  Map<String, CreditScore>? creditScores;
  ScoreHistory get scoreHistory => ScoreHistory((creditScores ?? const {}).values);

  /// Saves this month's net worth whenever it changes, so the history
  /// keeps real numbers. Off in tests.
  final bool recordNetWorth;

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
  bool get _loaded =>
      accounts != null &&
      transactions != null &&
      categories != null &&
      billOverrides != null &&
      incomeOverrides != null &&
      edits != null &&
      rules != null;

  /// The home-screen widget. Null in tests.
  final WidgetService? homeWidget;
  Timer? _widgetTimer;
  String? _widgetSignature;

  /// Redraws the widget a moment after data stops changing.
  void _scheduleWidget() {
    final w = homeWidget;
    if (w == null || !_loaded || budgets == null) return;
    _widgetTimer?.cancel();
    _widgetTimer = Timer(const Duration(seconds: 2), () {
      final s = widgetSummary(_clock());
      if (s.signature == _widgetSignature) return;
      _widgetSignature = s.signature;
      unawaited(w.show(s).catchError((Object _) {}));
    });
  }

  /// What the home-screen widget shows as of [now].
  WidgetSummary widgetSummary(DateTime now) {
    final hasChecking = (accounts ?? const []).any((a) => !a.archived && a.type == AccountType.checking);
    final today = DateTime(now.year, now.month, now.day);
    return WidgetSummary.of(
      safe: hasChecking ? safeToSpend(now) : null,
      items: calendarItems(
        bills: bills(today),
        debts: debtPlan(today),
        from: today,
        to: today.add(const Duration(days: 45)),
      ),
      forecast: hasChecking ? forecast(now) : null,
      now: now,
    );
  }

  /// How each budget stands this month.
  List<BudgetStatus> budgetStatuses(DateTime today) {
    final r = report(today);
    return [
      for (final b in (budgets ?? const <String, Budget>{}).values)
        if (categorizer.category(b.categoryId) != null) budgetStatus(b, r),
    ];
  }

  /// What can be spent before payday, as of [today].
  SafeToSpend safeToSpend(DateTime today) => SafeToSpend.of(
    accounts: accounts ?? const [],
    budgets: budgetStatuses(today),
    cz: categorizer,
    plan: income(today),
    today: today,
    recurringBills: bills(today),
  );

  NetWorthSnapshot? _savingNetWorth;

  void _saveNetWorth() {
    final list = accounts, saved = netWorthSnapshots;
    if (!recordNetWorth || list == null || saved == null || list.every((a) => a.archived)) return;
    final now = currentNetWorth(list, _clock());
    final old = saved[now.id];
    if ((old != null && old.sameAs(now)) || (_savingNetWorth?.sameAs(now) ?? false)) return;
    _savingNetWorth = now;
    unawaited(repo.saveNetWorth(now).catchError((Object _) {}));
  }

  /// Reschedules reminders a moment after data stops changing.
  void _scheduleReminders() {
    final r = reminders;
    if (r == null || !_loaded) return;
    _reminderTimer?.cancel();
    _reminderTimer = Timer(const Duration(seconds: 2), () {
      final now = _clock();
      final list = [
        if (prefs.billReminders)
          ...buildReminders(bills: bills(now), debts: debtPlan(now), now: now, daysBefore: prefs.reminderDays),
        if (prefs.overdraftAlerts) ?overdraftReminder(forecast(now), now),
        if (prefs.scoreReminderDay case final day? when creditScores != null)
          ...scoreReminders(history: scoreHistory, now: now, day: day),
      ];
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

  /// Turns the overdraft heads-up on (asking the phone's permission) or
  /// off. False if the person said no to notifications.
  Future<bool> setOverdraftAlerts(bool on) async {
    if (on && reminders != null && !await reminders!.enable()) return false;
    await repo.savePrefs(prefs.copyWith(overdraftAlerts: on));
    return true;
  }

  /// Sets the day of the month for the credit score reminder (asking the
  /// phone's permission), or turns it off with null. False if the person
  /// said no to notifications.
  Future<bool> setScoreReminder(int? day) async {
    if (day != null && reminders != null && !await reminders!.enable()) return false;
    await repo.savePrefs(prefs.copyWith(scoreReminderDay: day, clearScoreReminder: day == null));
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

  /// Checking day by day for the next [days] days, as of [today].
  CashForecast forecast(DateTime today, {int days = 30}) => forecastCash(
    accounts: accounts ?? const [],
    txns: transactions ?? const [],
    cz: categorizer,
    income: income(today),
    bills: bills(today),
    debts: debtPlan(today),
    today: today,
    days: days,
  );

  /// Net worth month by month, ending now.
  NetWorthHistory netWorth(DateTime today) => netWorthHistory(
    accounts: accounts ?? const [],
    txns: transactions ?? const [],
    snapshots: netWorthSnapshots ?? const {},
    today: today,
  );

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
    _widgetTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
