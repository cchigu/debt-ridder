import 'package:cloud_firestore/cloud_firestore.dart';

import '../logic/default_categories.dart';
import '../models/account.dart';
import '../models/category.dart';
import '../models/connection.dart';
import '../models/transaction.dart';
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

  @override
  String newId() => _accounts.doc().id;
}
