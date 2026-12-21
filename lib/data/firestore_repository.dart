import 'package:cloud_firestore/cloud_firestore.dart';

import '../logic/default_categories.dart';
import '../models/account.dart';
import '../models/bill.dart';
import '../models/net_worth.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../models/credit_score.dart';
import '../models/connection.dart';
import '../models/income_override.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
import 'repository.dart';

/// users/{uid}/accounts and users/{uid}/categories. Firestore keeps a copy on
/// the phone, so the app opens and edits offline and syncs when it can.
class FirestoreRepository implements FinanceRepository {
  FirestoreRepository(this.uid, [FirebaseFirestore? firestore]) : _fs = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _fs;

  DocumentReference<Map<String, dynamic>> get _user => _fs.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> get _accounts => _user.collection('accounts');
  CollectionReference<Map<String, dynamic>> get _categories => _user.collection('categories');

  @override
  Stream<List<Account>> watchAccounts() => _accounts.snapshots().map(
    (s) => [for (final d in s.docs) Account.fromMap(d.id, d.data())]..sort(compareAccounts),
  );

  @override
  Future<void> saveAccount(Account account) {
    final data = account.toMap()..['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    // Merge, so fields only the server writes (itemId, plaidFields, ...) stay.
    return _accounts.doc(account.id).set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteAccount(String id) => _accounts.doc(id).delete();

  @override
  Stream<List<Category>> watchCategories() => _categories.snapshots().map(
    (s) => [for (final d in s.docs) Category.fromMap(d.id, d.data())]..sort(compareCategories),
  );

  @override
  Future<void> saveCategory(Category category) => _categories.doc(category.id).set(category.toMap());

  @override
  Future<void> deleteCategory(String id) => _categories.doc(id).delete();

  @override
  Future<void> ensureDefaultCategories() async {
    final existing = await _categories.limit(1).get();
    if (existing.docs.isNotEmpty) return;
    final batch = _fs.batch();
    for (final c in defaultCategories) {
      batch.set(_categories.doc(c.id), c.toMap());
    }
    await batch.commit();
  }

  @override
  Stream<List<Txn>> watchTransactions() => _user
      .collection('transactions')
      .orderBy('date', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) Txn.fromMap(d.id, d.data())]..sort(compareTxns));

  @override
  Stream<List<Connection>> watchConnections() => _user
      .collection('items')
      .snapshots()
      .map(
        (s) =>
            [for (final d in s.docs) Connection.fromMap(d.id, d.data())]
              ..sort((a, b) => a.institutionName.toLowerCase().compareTo(b.institutionName.toLowerCase())),
      );

  CollectionReference<Map<String, dynamic>> get _rules => _user.collection('rules');
  CollectionReference<Map<String, dynamic>> get _edits => _user.collection('txnEdits');

  @override
  Stream<List<Rule>> watchRules() => _rules.snapshots().map(
    (s) => [for (final d in s.docs) Rule.fromMap(d.id, d.data())]..sort((a, b) => a.order.compareTo(b.order)),
  );

  @override
  Future<void> saveRule(Rule rule) => _rules.doc(rule.id).set(rule.toMap());

  @override
  Future<void> deleteRule(String id) => _rules.doc(id).delete();

  @override
  Future<void> reorderRules(List<Rule> rules) {
    final batch = _fs.batch();
    for (final (i, r) in rules.indexed) {
      batch.update(_rules.doc(r.id), {'order': i});
    }
    return batch.commit();
  }

  @override
  Stream<Map<String, TxnEdit>> watchEdits() =>
      _edits.snapshots().map((s) => {for (final d in s.docs) d.id: TxnEdit.fromMap(d.id, d.data())});

  @override
  Future<void> saveEdit(TxnEdit edit) =>
      edit.isEmpty ? _edits.doc(edit.txnId).delete() : _edits.doc(edit.txnId).set(edit.toMap());

  CollectionReference<Map<String, dynamic>> get _income => _user.collection('incomeSources');

  @override
  Stream<Map<String, IncomeOverride>> watchIncomeOverrides() =>
      _income.snapshots().map((s) => {for (final d in s.docs) d.id: IncomeOverride.fromMap(d.id, d.data())});

  @override
  Future<void> saveIncomeOverride(IncomeOverride o) =>
      o.isEmpty ? _income.doc(o.key).delete() : _income.doc(o.key).set(o.toMap());

  CollectionReference<Map<String, dynamic>> get _bills => _user.collection('bills');

  @override
  Stream<Map<String, BillOverride>> watchBills() =>
      _bills.snapshots().map((s) => {for (final d in s.docs) d.id: BillOverride.fromMap(d.id, d.data())});

  @override
  Future<void> saveBill(BillOverride b) => b.isEmpty ? _bills.doc(b.key).delete() : _bills.doc(b.key).set(b.toMap());

  @override
  Future<void> deleteBill(String key) => _bills.doc(key).delete();

  CollectionReference<Map<String, dynamic>> get _netWorth => _user.collection('netWorth');

  @override
  Stream<Map<String, NetWorthSnapshot>> watchNetWorth() =>
      _netWorth.snapshots().map((s) => {for (final d in s.docs) d.id: ?NetWorthSnapshot.fromMap(d.id, d.data())});

  @override
  Future<void> saveNetWorth(NetWorthSnapshot s) => _netWorth.doc(s.id).set(s.toMap());

  CollectionReference<Map<String, dynamic>> get _scores => _user.collection('creditScores');

  @override
  Stream<Map<String, CreditScore>> watchCreditScores() =>
      _scores.snapshots().map((s) => {for (final d in s.docs) d.id: ?CreditScore.fromMap(d.id, d.data())});

  @override
  Future<void> saveCreditScore(CreditScore s) => _scores.doc(s.id).set(s.toMap());

  @override
  Future<void> deleteCreditScore(String id) => _scores.doc(id).delete();

  CollectionReference<Map<String, dynamic>> get _budgets => _user.collection('budgets');

  @override
  Stream<Map<String, Budget>> watchBudgets() =>
      _budgets.snapshots().map((s) => {for (final d in s.docs) d.id: Budget.fromMap(d.id, d.data())});

  @override
  Future<void> saveBudget(Budget budget) => _budgets.doc(budget.categoryId).set(budget.toMap());

  @override
  Future<void> deleteBudget(String categoryId) => _budgets.doc(categoryId).delete();

  @override
  Stream<UserPrefs> watchPrefs() =>
      _user.snapshots().map((s) => UserPrefs.fromMap((s.data()?['prefs'] as Map?)?.cast<String, Object?>()));

  @override
  Future<void> savePrefs(UserPrefs prefs) => _user.set({'prefs': prefs.toMap()}, SetOptions(merge: true));

  @override
  Future<void> saveDevice(String token) =>
      _user.collection('devices').doc(token).set({'platform': 'android', 'updatedAt': FieldValue.serverTimestamp()});

  @override
  String newId() => _accounts.doc().id;
}
