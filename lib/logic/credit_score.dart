import '../models/credit_score.dart';
import 'monthly.dart';

/// FICO's ranges.
enum ScoreBand {
  poor('Poor', 300),
  fair('Fair', 580),
  good('Good', 670),
  veryGood('Very good', 740),
  exceptional('Exceptional', 800);

  const ScoreBand(this.label, this.from);
  final String label;

  /// The lowest score in the band.
  final int from;

  static ScoreBand of(int score) => values.lastWhere((b) => score >= b.from, orElse: () => poor);

  /// The next band up; null at the top.
  ScoreBand? get next => index + 1 < values.length ? values[index + 1] : null;
}

/// Every score entered, oldest first.
class ScoreHistory {
  ScoreHistory(Iterable<CreditScore> scores) : entries = [...scores]..sort((a, b) => a.month.compareTo(b.month));

  final List<CreditScore> entries;

  bool get isEmpty => entries.isEmpty;
  CreditScore? get latest => entries.isEmpty ? null : entries.last;
  CreditScore? get previous => entries.length < 2 ? null : entries[entries.length - 2];

  /// Points since the entry before the latest; null with fewer than two.
  int? get change => previous == null ? null : latest!.score - previous!.score;

  /// Points over the last 12 months (latest against the oldest entry in
  /// that time); null without two entries in it.
  int? get yearChange {
    final last = latest;
    if (last == null) return null;
    final from = last.month.plus(-12);
    final first = entries.firstWhere((e) => e.month.compareTo(from) >= 0);
    return identical(first, last) ? null : last.score - first.score;
  }

  /// Whether [today]'s month still needs a score.
  bool dueFor(DateTime today) => !entries.any((e) => e.month == Month.of(today));

  /// One sentence on what tends to move the score, from what the app knows.
  static String tip(double? utilization) {
    if (utilization == null) {
      return 'Paying on time every month matters most. Add your card limits in Accounts to see credit used.';
    }
    if (utilization >= 0.3) {
      return 'Credit used is over 30%. Paying cards down before the statement closes usually lifts the score '
          'within a month or two.';
    }
    if (utilization >= 0.1) {
      return 'Credit used is under 30%. Under 10% is best; on-time payments matter most.';
    }
    return 'Credit used is under 10%, which is best. Keep paying on time and keep old cards open.';
  }
}

/// Parses a typed score; null unless it's 300–850.
int? parseScore(String s) {
  final n = int.tryParse(s.trim());
  return n == null || n < CreditScore.lowest || n > CreditScore.highest ? null : n;
}
