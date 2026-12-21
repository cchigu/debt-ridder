import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/account.dart';
import '../models/category.dart';
import '../models/connection.dart';
import '../models/transaction.dart';
import '../services/bank.dart';
import 'repository.dart';

/// The signed-in person's latest accounts and categories, watched once and
/// shared by every screen.
class FinanceData extends ChangeNotifier {
  FinanceData(this.repo, {this.bank}) {
    _subs = [
      repo.watchAccounts().listen((v) {
        accounts = v;
        notifyListeners();
      }, onError: _failed),
      repo.watchCategories().listen((v) {
        categories = v;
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
  Object? error;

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
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
