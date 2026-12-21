import '../logic/monthly.dart';

/// The credit score the person typed in for one month. Saved in
/// `users/{uid}/creditScores/{YYYY-MM}`; a second entry in the same month
/// replaces the first.
class CreditScore {
  const CreditScore({required this.month, required this.score, this.source = '', this.utilization, this.enteredAt});

  final Month month;

  /// 300–850.
  final int score;

  /// Where it came from, e.g. "Experian FICO 8" (scores differ by bureau
  /// and model, so it's worth comparing like with like).
  final String source;

  /// Share of card limits in use when it was entered (0.25 = 25%), to
  /// show next to the score.
  final double? utilization;
  final DateTime? enteredAt;

  String get id => month.toString();

  static const lowest = 300, highest = 850;

  Map<String, Object?> toMap() => {
    'score': score,
    'source': source,
    'utilization': utilization,
    'enteredAt': enteredAt?.millisecondsSinceEpoch,
  };

  /// Null when [id] isn't a "YYYY-MM" month or there's no score.
  static CreditScore? fromMap(String id, Map<String, Object?> m) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(id);
    final score = (m['score'] as num?)?.toInt();
    if (match == null || score == null) return null;
    final at = (m['enteredAt'] as num?)?.toInt();
    return CreditScore(
      month: Month(int.parse(match.group(1)!), int.parse(match.group(2)!)),
      score: score,
      source: m['source'] as String? ?? '',
      utilization: (m['utilization'] as num?)?.toDouble(),
      enteredAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}
