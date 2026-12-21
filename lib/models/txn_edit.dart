/// The person's changes to one transaction. Kept apart from the transaction
/// itself (which the server rewrites from the bank) so syncing never undoes
/// them. Stored at users/{uid}/txnEdits/{transaction id}.
class TxnEdit {
  const TxnEdit({required this.txnId, this.categoryId, this.rename, this.splits = const []});

  final String txnId;

  /// Chosen by hand; beats rules and the automatic category.
  final String? categoryId;

  /// Chosen by hand; beats a rule's rename.
  final String? rename;

  /// Two or more parts that add up to the transaction's amount. When set,
  /// they replace [categoryId].
  final List<TxnSplit> splits;

  bool get isSplit => splits.length > 1;
  bool get isEmpty => categoryId == null && rename == null && splits.isEmpty;

  TxnEdit copyWith({
    String? categoryId,
    bool clearCategory = false,
    String? rename,
    bool clearRename = false,
    List<TxnSplit>? splits,
  }) => TxnEdit(
    txnId: txnId,
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    rename: clearRename ? null : (rename ?? this.rename),
    splits: splits ?? this.splits,
  );

  Map<String, Object?> toMap() => {
    'categoryId': categoryId,
    'rename': rename,
    'splits': [for (final s in splits) s.toMap()],
  };

  factory TxnEdit.fromMap(String id, Map<String, Object?> m) => TxnEdit(
    txnId: id,
    categoryId: m['categoryId'] as String?,
    rename: _nonEmpty(m['rename']),
    splits: [
      for (final s in (m['splits'] as List?) ?? const [])
        if (s is Map) TxnSplit.fromMap(Map<String, Object?>.from(s)),
    ],
  );
}

/// One part of a split transaction. [amountCents] has the transaction's
/// sign (positive = money out).
class TxnSplit {
  const TxnSplit(this.categoryId, this.amountCents);

  final String categoryId;
  final int amountCents;

  Map<String, Object?> toMap() => {'categoryId': categoryId, 'amountCents': amountCents};

  factory TxnSplit.fromMap(Map<String, Object?> m) =>
      TxnSplit((m['categoryId'] as String?) ?? 'uncategorized', (m['amountCents'] as num?)?.toInt() ?? 0);

  @override
  bool operator ==(Object other) =>
      other is TxnSplit && other.categoryId == categoryId && other.amountCents == amountCents;

  @override
  int get hashCode => Object.hash(categoryId, amountCents);

  @override
  String toString() => 'TxnSplit($categoryId, $amountCents)';
}

String? _nonEmpty(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
