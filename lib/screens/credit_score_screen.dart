import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/credit_score.dart';
import '../logic/monthly.dart';
import '../logic/summary.dart';
import '../models/credit_score.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

Future<void> openCreditScoreScreen(BuildContext context) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(data: data, child: const CreditScoreScreen()),
    ),
  );
}

String _monthName(Month m) => DateFormat('MMMM y').format(m.start);

/// Where scores usually come from; the field takes anything.
const scoreSources = [
  'Experian FICO 8',
  'Equifax VantageScore 3.0',
  'TransUnion VantageScore 3.0',
  'Credit Karma',
  'Card statement FICO',
];

/// The score typed in each month, how it's moving, and credit used next
/// to it.
class CreditScoreScreen extends StatelessWidget {
  const CreditScoreScreen({super.key, this.today});

  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final now = today ?? DateTime.now();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final history = data.scoreHistory;
    final latest = history.latest;
    final active = (data.accounts ?? const []).where((a) => !a.archived).toList();
    final utilization = Summary.of(active, now).utilization;

    return Scaffold(
      appBar: AppBar(title: const Text('Credit score')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addScore'),
        onPressed: () => editScore(context, now, utilization),
        icon: const Icon(Icons.add),
        label: Text(history.dueFor(now) ? 'Add ${DateFormat('MMMM').format(now)}\'s score' : 'Add a score'),
      ),
      body: data.creditScores == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                if (latest == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Type in your credit score once a month to see how paying down cards moves it. Most card '
                      'apps and Credit Karma show one for free; checking it yourself never lowers it.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_monthName(latest.month)}${latest.source.isEmpty ? '' : ' · ${latest.source}'}',
                            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '${latest.score}',
                                key: const Key('latestScore'),
                                style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(width: 12),
                              Text(ScoreBand.of(latest.score).label, style: theme.textTheme.titleMedium),
                            ],
                          ),
                          if (history.change != null || history.yearChange != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              [
                                if (history.change != null)
                                  '${_points(history.change!)} since ${_short(history.previous!.month)}',
                                if (history.yearChange != null && history.entries.length > 2)
                                  '${_points(history.yearChange!)} in a year',
                              ].join(' · '),
                              key: const Key('scoreChange'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: (history.change ?? 0) >= 0 ? scheme.positive : scheme.negative,
                              ),
                            ),
                          ],
                          if (ScoreBand.of(latest.score).next case final next?) ...[
                            const SizedBox(height: 4),
                            Text(
                              '${next.from - latest.score} points to ${next.label} (${next.from})',
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                          if (history.entries.length > 1) ...[
                            const SizedBox(height: 16),
                            ScoreChart(points: [for (final e in history.entries) (e.month.start, e.score)]),
                          ],
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('Credit used now', style: theme.textTheme.titleMedium)),
                            if (utilization != null)
                              Text(
                                percent(utilization),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: utilizationColor(scheme, utilization),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        if (utilization != null) ...[
                          const SizedBox(height: 10),
                          UtilizationBar(utilization, height: 8),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          ScoreHistory.tip(utilization),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                if (history.entries.isNotEmpty) ...[
                  const SectionHeader('History'),
                  Card(
                    child: Column(
                      children: [
                        for (final (i, e) in history.entries.reversed.indexed)
                          ListTile(
                            key: Key('score_${e.id}'),
                            title: Text(_monthName(e.month)),
                            subtitle: Text(
                              [
                                if (e.source.isNotEmpty) e.source,
                                if (e.utilization != null) '${percent(e.utilization!)} credit used',
                              ].join(' · '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (i + 1 < history.entries.length)
                                  _Delta(e.score - history.entries[history.entries.length - i - 2].score),
                                const SizedBox(width: 12),
                                Text('${e.score}', style: theme.textTheme.titleMedium),
                              ],
                            ),
                            onTap: () => editScore(context, now, utilization, existing: e),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  static String _short(Month m) => DateFormat('MMM').format(m.start);
}

String _points(int d) =>
    '${d > 0
        ? '+'
        : d < 0
        ? '−'
        : '±'}${d.abs()} ${d.abs() == 1 ? 'point' : 'points'}';

class _Delta extends StatelessWidget {
  const _Delta(this.points);

  final int points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      points == 0 ? '±0' : '${points > 0 ? '+' : '−'}${points.abs()}',
      style: TextStyle(color: points >= 0 ? scheme.positive : scheme.negative),
    );
  }
}

/// Adds or changes a month's score; [utilization] is saved with a new one.
Future<void> editScore(BuildContext context, DateTime today, double? utilization, {CreditScore? existing}) async {
  final data = AppScope.of(context);
  final last = data.scoreHistory.latest;
  var month = existing?.month ?? Month.of(today);
  final result = await showDialog<CreditScore?>(
    context: context,
    builder: (_) => FieldsDialog(
      initial: [existing == null ? '' : '${existing.score}', existing?.source ?? last?.source ?? ''],
      builder: (d, f) => StatefulBuilder(
        builder: (d, setState) {
          final score = parseScore(f[0].text);
          return AlertDialog(
            title: Text(existing == null ? 'Add a credit score' : 'Credit score'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const Key('scorePrevMonth'),
                        onPressed: existing != null ? null : () => setState(() => month = month.plus(-1)),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(child: Text(_monthName(month), textAlign: TextAlign.center)),
                      IconButton(
                        onPressed: existing != null || month == Month.of(today)
                            ? null
                            : () => setState(() => month = month.plus(1)),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  TextField(
                    key: const Key('scoreField'),
                    controller: f[0],
                    autofocus: existing == null,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Score (300–850)',
                      errorText: f[0].text.isNotEmpty && score == null ? 'Between 300 and 850' : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Autocomplete<String>(
                    initialValue: f[1].value,
                    optionsBuilder: (v) => scoreSources.where((s) => s.toLowerCase().contains(v.text.toLowerCase())),
                    onSelected: (s) => f[1].text = s,
                    fieldViewBuilder: (context, controller, focus, submit) => TextField(
                      key: const Key('scoreSource'),
                      controller: controller,
                      focusNode: focus,
                      decoration: const InputDecoration(labelText: 'From (optional)', hintText: 'e.g. Experian FICO 8'),
                      onChanged: (s) => f[1].text = s,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (existing != null)
                TextButton(
                  onPressed: () {
                    unawaited(data.repo.deleteCreditScore(existing.id));
                    Navigator.pop(d);
                  },
                  child: const Text('Delete'),
                ),
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
              FilledButton(
                key: const Key('saveScore'),
                onPressed: score == null
                    ? null
                    : () => Navigator.pop(
                        d,
                        CreditScore(
                          month: month,
                          score: score,
                          source: f[1].text.trim(),
                          utilization: existing != null ? existing.utilization : utilization,
                          enteredAt: DateTime.now(),
                        ),
                      ),
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    ),
  );
  if (result != null) await data.repo.saveCreditScore(result);
}
