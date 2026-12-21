import 'dart:async';

import '../logic/default_categories.dart';
import '../models/account.dart';
import '../models/category.dart';
import '../models/connection.dart';
import '../models/transaction.dart';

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
  }) {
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

  @override
  String newId() => 'id${_next++}';
}
