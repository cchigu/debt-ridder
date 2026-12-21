import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/account.dart';
import '../models/category.dart';
import '../logic/categorize.dart';
import '../logic/income.dart';
import '../logic/monthly.dart';
import '../models/connection.dart';
import '../models/income_override.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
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

  Categorizer? _categorizer;

  /// Month-by-month spending and income as of [today].
  MonthlyReport report(DateTime today) => MonthlyReport.of(categorizer, transactions ?? const [], today);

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
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
