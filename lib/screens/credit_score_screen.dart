import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/credit_score.dart';
import '../logic/monthly.dart';
import '../logic/score_reader.dart';
import '../logic/summary.dart';
import '../models/credit_score.dart';
import '../services/score_scanner.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'accounts_screen.dart' show ordinal;

/// Opens the screen; with [add] the score entry opens right away, filled
/// in from [imagePath] when given (a shared screenshot).
Future<void> openCreditScoreScreen(BuildContext context, {bool add = false, String? imagePath}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(
        data: data,
        child: CreditScoreScreen(add: add, imagePath: imagePath),
      ),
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
class CreditScoreScreen extends StatefulWidget {
  const CreditScoreScreen({
    super.key,
    this.today,
    this.add = false,
    this.imagePath,
    this.scanner = const DeviceScoreScanner(),
  });

  final DateTime? today;

  /// Open the score entry right away.
  final bool add;

  /// A screenshot to read the score from.
  final String? imagePath;
  final ScoreScanner scanner;

  @override
  State<CreditScoreScreen> createState() => _CreditScoreScreenState();
}

class _CreditScoreScreenState extends State<CreditScoreScreen> {
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    if (widget.add) WidgetsBinding.instance.addPostFrameCallback((_) => _addRequested());
  }

  double? _utilization(DateTime now) {
    final active = (AppScope.of(context).accounts ?? const []).where((a) => !a.archived).toList();
    return Summary.of(active, now).utilization;
  }

  Future<void> _addRequested() async {
    if (!mounted) return;
    ScoreReading? reading;
    if (widget.imagePath case final path?) {
      setState(() => _reading = true);
      try {
        reading = await widget.scanner.read(path);
      } catch (_) {
        reading = const ScoreReading();
      }
      if (!mounted) return;
      setState(() => _reading = false);
    }
    final now = widget.today ?? DateTime.now();
    await editScore(context, now, _utilization(now), reading: reading, scanner: widget.scanner);
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final now = widget.today ?? DateTime.now();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final history = data.scoreHistory;
    final latest = history.latest;
    final utilization = _utilization(now);
    final scanner = widget.scanner;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Credit score'),
        bottom: _reading
            ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator())
            : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addScore'),
        onPressed: () => editScore(context, now, utilization, scanner: scanner),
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
                const SizedBox(height: 12),
                _ReminderCard(day: data.prefs.scoreReminderDay),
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

/// The monthly reminder: on/off and which day.
class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.day});

  final int? day;

  Future<void> _set(BuildContext context, int? day) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await AppScope.of(context).setScoreReminder(day)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Allow notifications for Debt Ridder in the phone\'s Settings.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            key: const Key('scoreReminder'),
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Remind me every month'),
            subtitle: Text(
              day == null
                  ? 'A notification to add your score'
                  : 'On the ${ordinal(day!)} at 9 AM, unless that month\'s score is in. Tap it, then share a '
                        'screenshot or type the score.',
            ),
            value: day != null,
            onChanged: (on) => _set(context, on ? 5 : null),
          ),
          if (day != null)
            ListTile(
              title: const Text('Day of the month'),
              trailing: DropdownButton<int>(
                key: const Key('scoreReminderDay'),
                value: day,
                underline: const SizedBox(),
                items: [for (var d = 1; d <= 28; d++) DropdownMenuItem(value: d, child: Text(ordinal(d)))],
                onChanged: (d) => d == null ? null : _set(context, d),
              ),
              subtitleTextStyle: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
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
/// [reading] (from a shared screenshot) fills it in; [scanner] offers
/// "From a screenshot".
Future<void> editScore(
  BuildContext context,
  DateTime today,
  double? utilization, {
  CreditScore? existing,
  ScoreReading? reading,
  ScoreScanner? scanner,
}) async {
  final data = AppScope.of(context);
  final result = await showDialog<CreditScore?>(
    context: context,
    builder: (_) => _ScoreDialog(
      today: today,
      utilization: utilization,
      existing: existing,
      lastSource: data.scoreHistory.latest?.source,
      reading: reading,
      scanner: existing == null ? scanner : null,
      onDelete: existing == null ? null : () => unawaited(data.repo.deleteCreditScore(existing.id)),
    ),
  );
  if (result != null) await data.repo.saveCreditScore(result);
}

class _ScoreDialog extends StatefulWidget {
  const _ScoreDialog({
    required this.today,
    required this.utilization,
    this.existing,
    this.lastSource,
    this.reading,
    this.scanner,
    this.onDelete,
  });

  final DateTime today;
  final double? utilization;
  final CreditScore? existing;
  final String? lastSource;
  final ScoreReading? reading;
  final ScoreScanner? scanner;
  final VoidCallback? onDelete;

  @override
  State<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends State<_ScoreDialog> {
  late final _score = TextEditingController(text: widget.existing == null ? '' : '${widget.existing!.score}');
  late final _source = TextEditingController(text: widget.existing?.source ?? widget.lastSource ?? '');
  final _sourceFocus = FocusNode();
  late Month _month = widget.existing?.month ?? Month.of(widget.today);
  List<int> _found = const [];
  bool _reading = false;

  /// Shown under the score after reading a picture.
  String? _note;

  @override
  void initState() {
    super.initState();
    if (widget.reading case final r?) _apply(r);
  }

  @override
  void dispose() {
    _score.dispose();
    _source.dispose();
    _sourceFocus.dispose();
    super.dispose();
  }

  void _apply(ScoreReading r) {
    _found = r.scores;
    if (r.found) {
      _score.text = '${r.scores.first}';
      if (r.source != null) _source.text = r.source!;
      _note = r.scores.length > 1 ? 'Found more than one: tap the right one.' : 'Read from the picture. Check it.';
    } else {
      _note = 'Couldn\'t find a score in that picture. Type it in.';
    }
  }

  Future<void> _fromImage() async {
    final scanner = widget.scanner!;
    final path = await scanner.pickImage();
    if (path == null || !mounted) return;
    setState(() => _reading = true);
    ScoreReading r;
    try {
      r = await scanner.read(path);
    } catch (_) {
      r = const ScoreReading();
    }
    if (!mounted) return;
    setState(() {
      _reading = false;
      _apply(r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final score = parseScore(_score.text);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(existing == null ? 'Add a credit score' : 'Credit score'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('scorePrevMonth'),
                  onPressed: existing != null ? null : () => setState(() => _month = _month.plus(-1)),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(child: Text(_monthName(_month), textAlign: TextAlign.center)),
                IconButton(
                  onPressed: existing != null || _month == Month.of(widget.today)
                      ? null
                      : () => setState(() => _month = _month.plus(1)),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            if (widget.scanner != null)
              OutlinedButton.icon(
                key: const Key('scoreFromImage'),
                onPressed: _reading ? null : _fromImage,
                icon: _reading
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.image_search),
                label: Text(_reading ? 'Reading…' : 'From a screenshot'),
              ),
            TextField(
              key: const Key('scoreField'),
              controller: _score,
              autofocus: existing == null && widget.reading == null,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Score (300–850)',
                errorText: _score.text.isNotEmpty && score == null ? 'Between 300 and 850' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _note!,
                  key: const Key('scoreNote'),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            if (_found.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  for (final n in _found)
                    ChoiceChip(
                      key: Key('found_$n'),
                      label: Text('$n'),
                      selected: score == n,
                      onSelected: (_) => setState(() => _score.text = '$n'),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Autocomplete<String>(
              textEditingController: _source,
              focusNode: _sourceFocus,
              optionsBuilder: (v) => scoreSources.where((s) => s.toLowerCase().contains(v.text.toLowerCase())),
              fieldViewBuilder: (context, controller, focus, submit) => TextField(
                key: const Key('scoreSource'),
                controller: controller,
                focusNode: focus,
                decoration: const InputDecoration(labelText: 'From (optional)', hintText: 'e.g. Experian FICO 8'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.onDelete != null)
          TextButton(
            onPressed: () {
              widget.onDelete!();
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('saveScore'),
          onPressed: score == null
              ? null
              : () => Navigator.pop(
                  context,
                  CreditScore(
                    month: _month,
                    score: score,
                    source: _source.text.trim(),
                    utilization: existing != null ? existing.utilization : widget.utilization,
                    enteredAt: DateTime.now(),
                  ),
                ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
