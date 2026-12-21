import 'dart:async';

import '../logic/default_categories.dart';
import '../models/account.dart';
import '../models/bill.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../models/credit_score.dart';
import '../models/connection.dart';
import '../models/income_override.dart';
import '../models/net_worth.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';

/// Where one person's accounts and categories live. Firestore in the app; an
/// in-memory copy in tests.
abstract class FinanceRepository {
  Stream<List<Account>> watchAccounts();
  Future<void> saveAccount(Account account);
  Future<void> deleteAccount(String id);

  Stream<List<Category>> watchCategories();
  Future<void> saveCategory(Category category);
  Future<void> deleteCategory(String id);

  /// Gives a new user the starting categories. Does nothing if they have any.
  Future<void> ensureDefaultCategories();

  /// Linked-account activity, newest first. Written only by the server.
  Stream<List<Txn>> watchTransactions();

  /// Linked bank logins. Written only by the server.
  Stream<List<Connection>> watchConnections();

  /// The person's categorizing rules.
  Stream<List<Rule>> watchRules();
  Future<void> saveRule(Rule rule);
  Future<void> deleteRule(String id);

  /// Saves several rules' order at once.
  Future<void> reorderRules(List<Rule> rules);

  /// The person's changes to single transactions, by transaction id.
  Stream<Map<String, TxnEdit>> watchEdits();

  /// Saves an edit, or deletes it when it no longer changes anything.
  Future<void> saveEdit(TxnEdit edit);

  /// The person's corrections to income sources, by source key.
  Stream<Map<String, IncomeOverride>> watchIncomeOverrides();

  /// Saves a correction, or deletes it when it changes nothing.
  Future<void> saveIncomeOverride(IncomeOverride o);

  /// The person's changes to bills, and bills added by hand, by key.
  Stream<Map<String, BillOverride>> watchBills();

  /// Saves a change, or deletes it when it changes nothing.
  Future<void> saveBill(BillOverride bill);
  Future<void> deleteBill(String key);

  /// What was owned and owed each month, by month ("2026-12").
  Stream<Map<String, NetWorthSnapshot>> watchNetWorth();
  Future<void> saveNetWorth(NetWorthSnapshot s);

  /// Credit scores typed in, by month ("2026-12").
  Stream<Map<String, CreditScore>> watchCreditScores();
  Future<void> saveCreditScore(CreditScore s);
  Future<void> deleteCreditScore(String id);

  /// Budgets, by category id.
  Stream<Map<String, Budget>> watchBudgets();
  Future<void> saveBudget(Budget budget);
  Future<void> deleteBudget(String categoryId);

  Stream<UserPrefs> watchPrefs();
  Future<void> savePrefs(UserPrefs prefs);

  /// Remembers this phone's notification address, for budget alerts.
  Future<void> saveDevice(String token);

  /// A new, unused document id.
  String newId();
}

/// Newest first; on the same day, pending first.
int compareTxns(Txn a, Txn b) {
  final d = b.date.compareTo(a.date);
  if (d != 0) return d;
  if (a.pending != b.pending) return a.pending ? -1 : 1;
  return a.id.compareTo(b.id);
}

int compareAccounts(Account a, Account b) {
  final k = a.kind.index.compareTo(b.kind.index);
  if (k != 0) return k;
  // Bigger debts and balances first within a group.
  final bal = b.balanceCents.compareTo(a.balanceCents);
  if (bal != 0) return bal;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

int compareCategories(Category a, Category b) {
  final g = a.group.index.compareTo(b.group.index);
  if (g != 0) return g;
  final o = a.order.compareTo(b.order);
  if (o != 0) return o;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// Keeps everything in memory. Used by tests.
class MemoryRepository implements FinanceRepository {
  MemoryRepository({
    List<Account> accounts = const [],
    List<Category> categories = const [],
    this.transactions = const [],
    this.connections = const [],
    List<Rule> rules = const [],
    List<TxnEdit> edits = const [],
    List<IncomeOverride> incomeOverrides = const [],
    List<Budget> budgets = const [],
    List<BillOverride> bills = const [],
    List<NetWorthSnapshot> netWorth = const [],
    List<CreditScore> creditScores = const [],
    this.prefs = const UserPrefs(),
  }) {
    for (final c in creditScores) {
      _scores[c.id] = c;
    }
    for (final n in netWorth) {
      _netWorth[n.id] = n;
    }
    for (final b in bills) {
      _bills[b.key] = b;
    }
    for (final b in budgets) {
      _budgets[b.categoryId] = b;
    }
    for (final o in incomeOverrides) {
      _income[o.key] = o;
    }
    for (final r in rules) {
      _rules[r.id] = r;
    }
    for (final e in edits) {
      _edits[e.txnId] = e;
    }
    for (final a in accounts) {
      _accounts[a.id] = a;
    }
    for (final c in categories) {
      _categories[c.id] = c;
    }
  }

  final List<Txn> transactions;
  final List<Connection> connections;
  final _accounts = <String, Account>{};
  final _categories = <String, Category>{};
  final _budgets = <String, Budget>{};
  final _budgetsCtl = StreamController<Map<String, Budget>>.broadcast();
  final _prefsCtl = StreamController<UserPrefs>.broadcast();
  UserPrefs prefs;
  final devices = <String>[];
  final _income = <String, IncomeOverride>{};
  final _incomeCtl = StreamController<Map<String, IncomeOverride>>.broadcast();
  final _rules = <String, Rule>{};
  final _edits = <String, TxnEdit>{};
  final _rulesCtl = StreamController<List<Rule>>.broadcast();
  final _editsCtl = StreamController<Map<String, TxnEdit>>.broadcast();
  final _accountsCtl = StreamController<List<Account>>.broadcast();
  final _categoriesCtl = StreamController<List<Category>>.broadcast();
  var _next = 0;

  List<Account> get accounts => _accounts.values.toList()..sort(compareAccounts);
  List<Category> get categories => _categories.values.toList()..sort(compareCategories);

  @override
  Stream<List<Account>> watchAccounts() async* {
    yield accounts;
    yield* _accountsCtl.stream;
  }

  @override
  Future<void> saveAccount(Account account) async {
    _accounts[account.id] = account;
    _accountsCtl.add(accounts);
  }

  @override
  Future<void> deleteAccount(String id) async {
    _accounts.remove(id);
    _accountsCtl.add(accounts);
  }

  @override
  Stream<List<Category>> watchCategories() async* {
    yield categories;
    yield* _categoriesCtl.stream;
  }

  @override
  Future<void> saveCategory(Category category) async {
    _categories[category.id] = category;
    _categoriesCtl.add(categories);
  }

  @override
  Future<void> deleteCategory(String id) async {
    _categories.remove(id);
    _categoriesCtl.add(categories);
  }

  @override
  Future<void> ensureDefaultCategories() async {
    if (_categories.isNotEmpty) return;
    for (final c in defaultCategories) {
      _categories[c.id] = c;
    }
    _categoriesCtl.add(categories);
  }

  @override
  Stream<List<Txn>> watchTransactions() => Stream.value([...transactions]..sort(compareTxns));

  @override
  Stream<List<Connection>> watchConnections() => Stream.value(connections);

  List<Rule> get rules => _rules.values.toList()..sort((a, b) => a.order.compareTo(b.order));
  Map<String, TxnEdit> get edits => Map.of(_edits);

  @override
  Stream<List<Rule>> watchRules() async* {
    yield rules;
    yield* _rulesCtl.stream;
  }

  @override
  Future<void> saveRule(Rule rule) async {
    _rules[rule.id] = rule;
    _rulesCtl.add(rules);
  }

  @override
  Future<void> deleteRule(String id) async {
    _rules.remove(id);
    _rulesCtl.add(rules);
  }

  @override
  Future<void> reorderRules(List<Rule> rules) async {
    for (final (i, r) in rules.indexed) {
      _rules[r.id] = r.copyWith(order: i);
    }
    _rulesCtl.add(this.rules);
  }

  @override
  Stream<Map<String, TxnEdit>> watchEdits() async* {
    yield edits;
    yield* _editsCtl.stream;
  }

  @override
  Future<void> saveEdit(TxnEdit edit) async {
    if (edit.isEmpty) {
      _edits.remove(edit.txnId);
    } else {
      _edits[edit.txnId] = edit;
    }
    _editsCtl.add(edits);
  }

  final _bills = <String, BillOverride>{};
  final _billsCtl = StreamController<Map<String, BillOverride>>.broadcast();
  Map<String, BillOverride> get bills => Map.of(_bills);

  @override
  Stream<Map<String, BillOverride>> watchBills() async* {
    yield bills;
    yield* _billsCtl.stream;
  }

  @override
  Future<void> saveBill(BillOverride b) async {
    if (b.isEmpty) {
      _bills.remove(b.key);
    } else {
      _bills[b.key] = b;
    }
    _billsCtl.add(bills);
  }

  @override
  Future<void> deleteBill(String key) async {
    _bills.remove(key);
    _billsCtl.add(bills);
  }

  final _netWorth = <String, NetWorthSnapshot>{};
  final _netWorthCtl = StreamController<Map<String, NetWorthSnapshot>>.broadcast();
  Map<String, NetWorthSnapshot> get netWorth => Map.of(_netWorth);

  @override
  Stream<Map<String, NetWorthSnapshot>> watchNetWorth() async* {
    yield netWorth;
    yield* _netWorthCtl.stream;
  }

  @override
  Future<void> saveNetWorth(NetWorthSnapshot s) async {
    _netWorth[s.id] = s;
    _netWorthCtl.add(netWorth);
  }

  final _scores = <String, CreditScore>{};
  final _scoresCtl = StreamController<Map<String, CreditScore>>.broadcast();
  Map<String, CreditScore> get creditScores => Map.of(_scores);

  @override
  Stream<Map<String, CreditScore>> watchCreditScores() async* {
    yield creditScores;
    yield* _scoresCtl.stream;
  }

  @override
  Future<void> saveCreditScore(CreditScore s) async {
    _scores[s.id] = s;
    _scoresCtl.add(creditScores);
  }

  @override
  Future<void> deleteCreditScore(String id) async {
    _scores.remove(id);
    _scoresCtl.add(creditScores);
  }

  Map<String, Budget> get budgets => Map.of(_budgets);

  @override
  Stream<Map<String, Budget>> watchBudgets() async* {
    yield budgets;
    yield* _budgetsCtl.stream;
  }

  @override
  Future<void> saveBudget(Budget budget) async {
    _budgets[budget.categoryId] = budget;
    _budgetsCtl.add(budgets);
  }

  @override
  Future<void> deleteBudget(String categoryId) async {
    _budgets.remove(categoryId);
    _budgetsCtl.add(budgets);
  }

  @override
  Stream<UserPrefs> watchPrefs() async* {
    yield prefs;
    yield* _prefsCtl.stream;
  }

  @override
  Future<void> savePrefs(UserPrefs p) async {
    prefs = p;
    _prefsCtl.add(p);
  }

  @override
  Future<void> saveDevice(String token) async => devices.add(token);

  Map<String, IncomeOverride> get incomeOverrides => Map.of(_income);

  @override
  Stream<Map<String, IncomeOverride>> watchIncomeOverrides() async* {
    yield incomeOverrides;
    yield* _incomeCtl.stream;
  }

  @override
  Future<void> saveIncomeOverride(IncomeOverride o) async {
    if (o.isEmpty) {
      _income.remove(o.key);
    } else {
      _income[o.key] = o;
    }
    _incomeCtl.add(incomeOverrides);
  }

  @override
  String newId() => 'id${_next++}';
}
