import 'transaction.dart';

enum MatchMode {
  contains('contains'),
  startsWith('starts with'),
  equals('is exactly');

  const MatchMode(this.label);
  final String label;

  static MatchMode fromName(String? s) => values.firstWhere((m) => m.name == s, orElse: () => contains);
}

/// "When a transaction's description contains AMZN MKTP, rename it Amazon
/// and put it in Shopping." Rules are tried in [order]; the first match wins.
class Rule {
  const Rule({
    required this.id,
    required this.pattern,
    this.mode = MatchMode.contains,
    this.accountId,
    this.renameTo,
    this.categoryId,
    this.order = 0,
  });

  final String id;

  /// Compared, ignoring case, with both the bank's description and Plaid's
  /// merchant name.
  final String pattern;
  final MatchMode mode;

  /// Only this account's transactions; null = any account.
  final String? accountId;

  /// What to call matching transactions; null = leave the name.
  final String? renameTo;

  /// Category for matching transactions; null = leave it.
  final String? categoryId;
  final int order;

  bool get isValid => pattern.trim().isNotEmpty && (renameTo != null || categoryId != null);

  bool matches(Txn t) {
    if (accountId != null && t.accountId != accountId) return false;
    final p = pattern.trim().toLowerCase();
    if (p.isEmpty) return false;
    bool test(String? s) {
      if (s == null || s.isEmpty) return false;
      final v = s.toLowerCase();
      return switch (mode) {
        MatchMode.contains => v.contains(p),
        MatchMode.startsWith => v.startsWith(p),
        MatchMode.equals => v.trim() == p,
      };
    }

    return test(t.name) || test(t.merchantName);
  }

  Rule copyWith({int? order}) => Rule(
    id: id,
    pattern: pattern,
    mode: mode,
    accountId: accountId,
    renameTo: renameTo,
    categoryId: categoryId,
    order: order ?? this.order,
  );

  Map<String, Object?> toMap() => {
    'pattern': pattern,
    'mode': mode.name,
    'accountId': accountId,
    'renameTo': renameTo,
    'categoryId': categoryId,
    'order': order,
  };

  factory Rule.fromMap(String id, Map<String, Object?> m) => Rule(
    id: id,
    pattern: (m['pattern'] as String?) ?? '',
    mode: MatchMode.fromName(m['mode'] as String?),
    accountId: m['accountId'] as String?,
    renameTo: _nonEmpty(m['renameTo']),
    categoryId: _nonEmpty(m['categoryId']),
    order: (m['order'] as num?)?.toInt() ?? 0,
  );
}

String? _nonEmpty(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
