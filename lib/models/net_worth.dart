import '../logic/monthly.dart';

/// What the person had and owed in one month, as last seen by the app that
/// month. Saved in `users/{uid}/netWorth/{YYYY-MM}`.
class NetWorthSnapshot {
  const NetWorthSnapshot({
    required this.month,
    required this.cashCents,
    required this.assetCents,
    required this.cardCents,
    required this.loanCents,
    this.updatedAt,
  });

  final Month month;

  /// Checking and savings.
  final int cashCents;

  /// Investments and property.
  final int assetCents;
  final int cardCents;
  final int loanCents;
  final DateTime? updatedAt;

  int get ownedCents => cashCents + assetCents;
  int get owedCents => cardCents + loanCents;
  int get netCents => ownedCents - owedCents;

  /// Same amounts (the date doesn't matter).
  bool sameAs(NetWorthSnapshot o) =>
      o.month == month &&
      o.cashCents == cashCents &&
      o.assetCents == assetCents &&
      o.cardCents == cardCents &&
      o.loanCents == loanCents;

  String get id => month.toString();

  Map<String, Object?> toMap() => {
    'cashCents': cashCents,
    'assetCents': assetCents,
    'cardCents': cardCents,
    'loanCents': loanCents,
    'updatedAt': updatedAt?.millisecondsSinceEpoch,
  };

  /// Null when [id] isn't a "YYYY-MM" month.
  static NetWorthSnapshot? fromMap(String id, Map<String, Object?> m) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(id);
    if (match == null) return null;
    int c(String k) => (m[k] as num?)?.toInt() ?? 0;
    final at = (m['updatedAt'] as num?)?.toInt();
    return NetWorthSnapshot(
      month: Month(int.parse(match.group(1)!), int.parse(match.group(2)!)),
      cashCents: c('cashCents'),
      assetCents: c('assetCents'),
      cardCents: c('cardCents'),
      loanCents: c('loanCents'),
      updatedAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}
