import '../models/credit_score.dart';

/// One line of text read from a picture, with its height in pixels (the
/// score is usually the biggest number on the screen).
class OcrLine {
  const OcrLine(this.text, this.height);

  final String text;
  final double height;
}

/// What was found in a screenshot.
class ScoreReading {
  const ScoreReading({this.scores = const [], this.source});

  /// Likely scores, best first (some apps show two, e.g. TransUnion and
  /// Equifax).
  final List<int> scores;

  /// e.g. "TransUnion VantageScore 3.0"; null when it doesn't say.
  final String? source;

  bool get found => scores.isNotEmpty;
}

final _alone = RegExp(r'^[^\d$€£.,%:/-]{0,3}(\d{3})[^\d.,%:/-]{0,3}$');
final _named = RegExp(r'(?:score|fico|vantage).{0,24}?(?<![\d$,.])(\d{3})(?![\d,.%])', caseSensitive: false);

/// Picks the credit score out of [lines]: a number from 300 to 850 on a
/// line by itself, the taller the better, else one right after "score" or
/// "FICO". The 300 and 850 at the ends of a gauge are left out.
ScoreReading readScore(List<OcrLine> lines) {
  final weights = <int, double>{};
  void add(int n, double w) {
    if (n < CreditScore.lowest || n > CreditScore.highest) return;
    if (w > (weights[n] ?? 0)) weights[n] = w;
  }

  for (final l in lines) {
    final t = l.text.trim();
    final alone = _alone.firstMatch(t);
    if (alone != null) add(int.parse(alone.group(1)!), l.height);
    for (final m in _named.allMatches(t)) {
      add(int.parse(m.group(1)!), l.height * 0.5);
    }
  }
  if (weights.containsKey(300) && weights.containsKey(850)) {
    weights
      ..remove(300)
      ..remove(850);
  }
  final ranked = weights.keys.toList()..sort((a, b) => weights[b]!.compareTo(weights[a]!));
  // Only numbers about as big as the biggest; small ones are labels.
  final top = ranked.isEmpty ? 0.0 : weights[ranked.first]!;
  final scores = ranked.where((n) => weights[n]! >= top * 0.6).take(3).toList();
  return ScoreReading(scores: scores, source: scoreSource(lines.map((l) => l.text).join('\n')));
}

/// The bureau and model named in [text], e.g. "Experian FICO 8".
String? scoreSource(String text) {
  final t = text.toLowerCase();
  String? first(Map<String, String> names) {
    String? best;
    var at = -1;
    for (final e in names.entries) {
      final i = t.indexOf(e.key);
      if (i >= 0 && (at < 0 || i < at)) (best, at) = (e.value, i);
    }
    return best;
  }

  final bureau = first(const {'experian': 'Experian', 'equifax': 'Equifax', 'transunion': 'TransUnion'});
  final model = t.contains('fico')
      ? (RegExp(r'fico\W{0,3}(?:score\s*)?8\b').hasMatch(t) ? 'FICO 8' : 'FICO')
      : t.contains('vantagescore') || t.contains('vantage score')
      ? (t.contains('3.0') ? 'VantageScore 3.0' : 'VantageScore')
      : null;
  final parts = [?bureau, ?model];
  if (parts.isNotEmpty) return parts.join(' ');
  return first(const {'credit karma': 'Credit Karma', 'creditwise': 'CreditWise'});
}
