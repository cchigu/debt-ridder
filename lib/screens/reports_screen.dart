import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../data/finance_data.dart';
import '../logic/csv.dart';
import '../logic/money.dart';
import '../logic/monthly.dart';
import '../logic/review.dart';
import '../models/account.dart';
import '../models/transaction.dart' show dayKey;
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'spending_screen.dart';

/// Hands a finished CSV to the phone's share sheet (save to Files, Drive,
/// email it to yourself...).
typedef ShareCsv = Future<void> Function(String fileName, String csv);

Future<void> shareCsvFile(String fileName, String csv) => SharePlus.instance.share(
  ShareParams(
    files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv')],
    fileNameOverrides: [fileName],
    subject: fileName,
  ),
);

Future<void> openReportsScreen(BuildContext context, {Month? month, int initialTab = 0}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(
        data: data,
        child: ReportsScreen(initialMonth: month, initialTab: initialTab),
      ),
    ),
  );
}

String _monthName(Month m) => DateFormat('MMMM y').format(m.start);

/// The monthly review, trends, where the money went, and CSV export.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.today, this.initialMonth, this.initialTab = 0, this.share = shareCsvFile});

  /// For tests; the real date otherwise.
  final DateTime? today;

  /// The month to review; last month by default.
  final Month? initialMonth;
  final int initialTab;
  final ShareCsv share;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime get _now => widget.today ?? DateTime.now();
  late Month _month = widget.initialMonth ?? Month.of(_now).plus(-1);

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final loading = data.transactions == null || data.categories == null || data.accounts == null;
    final report = loading ? null : data.report(_now);
    final first = report?.firstMonth ?? Month.of(_now);
    final oldest = first.compareTo(Month.of(_now).plus(-23)) < 0 ? Month.of(_now).plus(-23) : first;
    if (_month.compareTo(oldest) < 0) _month = oldest;
    final picker = _MonthPicker(
      month: _month,
      canBack: _month.compareTo(oldest) > 0,
      canForward: _month.compareTo(Month.of(_now)) < 0,
      onChanged: (m) => setState(() => _month = m),
    );
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          actions: [
            IconButton(
              key: const Key('exportCsv'),
              tooltip: 'Export to CSV',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: report == null ? null : () => _export(context, data, report),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Review'),
              Tab(text: 'Trends'),
              Tab(text: 'Flow'),
            ],
          ),
        ),
        body: report == null
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _ReviewTab(data: data, report: report, month: _month, today: _now, picker: picker),
                  _TrendsTab(data: data, report: report, today: _now),
                  _FlowTab(data: data, report: report, month: _month, today: _now, picker: picker),
                ],
              ),
      ),
    );
  }

  Future<void> _export(BuildContext context, FinanceData data, MonthlyReport report) async {
    final t = DateTime(_now.year, _now.month, _now.day);
    final thisMonth = Month.of(t);
    final accounts = <String, Account>{for (final a in data.accounts ?? const <Account>[]) a.id: a};
    String txns(DateTime? from, DateTime? to) => transactionsCsv(
      txns: data.transactions ?? const [],
      cz: data.categorizer,
      accounts: accounts,
      from: from,
      to: to,
    );
    final options = <(String, String, String Function())>[
      ('thisMonth', 'Transactions this month', () => txns(thisMonth.start, t)),
      (
        'lastMonth',
        'Transactions in ${DateFormat('MMMM').format(thisMonth.plus(-1).start)}',
        () => txns(thisMonth.plus(-1).start, thisMonth.start.subtract(const Duration(days: 1))),
      ),
      ('year', 'Transactions, last 12 months', () => txns(thisMonth.plus(-11).start, t)),
      ('all', 'All transactions', () => txns(null, null)),
      (
        'monthly',
        'Monthly totals by category',
        () => monthlyCsv(report: report, cz: data.categorizer, months: report.recentMonths(12)),
      ),
    ];
    final names = {
      'thisMonth': 'transactions-$thisMonth',
      'lastMonth': 'transactions-${thisMonth.plus(-1)}',
      'year': 'transactions-12-months-${dayKey(t)}',
      'all': 'transactions-all-${dayKey(t)}',
      'monthly': 'monthly-totals-${dayKey(t)}',
    };
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Export to CSV'),
              subtitle: Text('Opens in Sheets or Excel. Share it to Files, Drive or email.'),
            ),
            for (final (id, label, _) in options)
              ListTile(
                key: Key('export_$id'),
                leading: Icon(id == 'monthly' ? Icons.table_chart_outlined : Icons.receipt_long_outlined),
                title: Text(label),
                onTap: () => Navigator.pop(context, id),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    final csv = options.firstWhere((o) => o.$1 == chosen).$3();
    try {
      await widget.share('debt-ridder-${names[chosen]}.csv', csv);
    } catch (e) {
      if (context.mounted) toast(context, 'Couldn\'t export: $e');
    }
  }
}

class _MonthPicker extends StatelessWidget {
  const _MonthPicker({required this.month, required this.canBack, required this.canForward, required this.onChanged});

  final Month month;
  final bool canBack, canForward;
  final ValueChanged<Month> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        key: const Key('prevMonth'),
        tooltip: 'Month before',
        onPressed: canBack ? () => onChanged(month.plus(-1)) : null,
        icon: const Icon(Icons.chevron_left),
      ),
      SizedBox(
        width: 170,
        child: Text(
          _monthName(month),
          key: const Key('reviewMonth'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton(
        key: const Key('nextMonth'),
        tooltip: 'Month after',
        onPressed: canForward ? () => onChanged(month.plus(1)) : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// "$120 more than usual" / "$40 less than usual".
String _vsUsual(int diff) => '${formatCents(diff.abs(), showCents: false)} ${diff >= 0 ? 'more' : 'less'} than usual';

class _ReviewTab extends StatelessWidget {
  const _ReviewTab({
    required this.data,
    required this.report,
    required this.month,
    required this.today,
    required this.picker,
  });

  final FinanceData data;
  final MonthlyReport report;
  final Month month;
  final DateTime today;
  final Widget picker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cz = data.categorizer;
    final history = data.netWorth(today);
    final r = MonthlyReview.of(
      report: report,
      cz: cz,
      month: month,
      budgets: data.budgets ?? const {},
      history: history,
      bills: data.bills(today),
    );
    final countdown = DebtCountdown.of(data.debtPlan(today), history, today);
    String name(String id) => cz.category(id)?.name ?? id;
    Widget line(String label, int cents, {Color? color, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: bold ? theme.textTheme.titleSmall : null)),
          Money(cents, showCents: false, color: color, style: bold ? theme.textTheme.titleSmall : null),
        ],
      ),
    );
    final maxTop = r.topCategories.isEmpty ? 1 : r.topCategories.first.$2;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (countdown.owedCents > 0 || countdown.peakOwedCents > 0) _CountdownCard(c: countdown),
        const SizedBox(height: 4),
        picker,
        if (r.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No transactions this month.', textAlign: TextAlign.center),
          )
        else ...[
          Card(
            key: const Key('reviewSummary'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (r.partial)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('So far this month', style: TextStyle(color: scheme.onSurfaceVariant)),
                    ),
                  line('Money in', r.incomeCents, color: scheme.positive),
                  line('Spent', r.spentCents),
                  const Divider(),
                  line(
                    r.leftCents >= 0 ? 'Left over' : 'Spent more than came in',
                    r.leftCents,
                    bold: true,
                    color: r.leftCents >= 0 ? scheme.positive : scheme.negative,
                  ),
                  if (r.savingsRate != null && r.leftCents > 0)
                    Text(
                      'You kept ${percent(r.savingsRate!)} of what came in.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  if (r.averageSpentCents != null && !r.partial) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Spending was ${_vsUsual(r.spentCents - r.averageSpentCents!)} '
                      '(${formatCents(r.averageSpentCents!, showCents: false)} on average over ${r.monthsAveraged} '
                      'month${r.monthsAveraged == 1 ? '' : 's'}).',
                      style: TextStyle(
                        color: r.spentCents > r.averageSpentCents! ? scheme.negative : scheme.positive,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (r.ups.isNotEmpty || r.downs.isNotEmpty) ...[
            const SectionHeader('Biggest changes'),
            Card(
              key: const Key('reviewChanges'),
              child: Column(
                children: [
                  for (final c in [...r.ups, ...r.downs])
                    ListTile(
                      dense: true,
                      leading: Icon(
                        c.diffCents > 0 ? Icons.arrow_upward : Icons.arrow_downward,
                        color: c.diffCents > 0 ? scheme.negative : scheme.positive,
                      ),
                      title: Text(name(c.categoryId)),
                      subtitle: Text(_vsUsual(c.diffCents)),
                      trailing: Money(c.cents, showCents: false),
                    ),
                ],
              ),
            ),
          ],
          if (r.topCategories.isNotEmpty) ...[
            const SectionHeader('Where it went'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (final (id, cents) in r.topCategories.take(6))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(name(id))),
                                Money(cents, showCents: false),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: cents / maxTop,
                                minHeight: 6,
                                color: cz.category(id)?.colorValue ?? scheme.primary,
                                backgroundColor: scheme.surfaceContainerHighest,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (r.budgets.isNotEmpty) ...[
            SectionHeader('Budgets: kept ${r.budgetsKept} of ${r.budgets.length}'),
            Card(
              key: const Key('reviewBudgets'),
              child: Column(
                children: [
                  for (final b in r.budgets)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        b.kept ? Icons.check_circle_outline : Icons.error_outline,
                        color: b.kept ? scheme.positive : scheme.negative,
                      ),
                      title: Text(name(b.categoryId)),
                      subtitle: Text(
                        b.kept
                            ? '${formatCents(b.availableCents - b.spentCents, showCents: false)} under'
                            : '${formatCents(b.spentCents - b.availableCents, showCents: false)} over',
                      ),
                      trailing: Text(
                        '${formatCents(b.spentCents, showCents: false)} of ${formatCents(b.availableCents, showCents: false)}',
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (r.owedChangeCents != null || r.interestCents > 0) ...[
            const SectionHeader('Debt and net worth'),
            Card(
              key: const Key('reviewDebt'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (r.owedChangeCents != null)
                      line(
                        r.owedChangeCents! <= 0 ? 'Debt paid down' : 'Debt went up',
                        r.owedChangeCents!.abs(),
                        color: r.owedChangeCents! <= 0 ? scheme.positive : scheme.negative,
                      ),
                    if (r.interestCents > 0) line('Interest & fees charged', r.interestCents, color: scheme.negative),
                    if (r.netWorthChangeCents != null)
                      line(
                        'Net worth ${r.netWorthChangeCents! >= 0 ? 'went up' : 'went down'}',
                        r.netWorthChangeCents!.abs(),
                        color: r.netWorthChangeCents! >= 0 ? scheme.positive : scheme.negative,
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (r.newBills.isNotEmpty || r.priceIncreases.isNotEmpty) ...[
            const SectionHeader('Bills'),
            Card(
              child: Column(
                children: [
                  for (final b in r.newBills)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.fiber_new_outlined),
                      title: Text(b.name),
                      subtitle: Text('New ${b.cycle.label.toLowerCase()} charge'),
                      trailing: Money(b.amountCents),
                    ),
                  for (final b in r.priceIncreases)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.trending_up, color: scheme.negative),
                      title: Text(b.name),
                      subtitle: Text(
                        'Went up from ${formatCents(b.priceChange!.fromCents)} to ${formatCents(b.priceChange!.toCents)}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _CountdownCard extends StatelessWidget {
  const _CountdownCard({required this.c});

  final DebtCountdown c;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final share = c.paidShare;
    return Card(
      key: const Key('countdown'),
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c.noDebt) ...[
              Text('You\'re debt-free', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
              Text('Every card and loan is paid off. Nice work.', style: TextStyle(color: scheme.onPrimaryContainer)),
            ] else ...[
              Text(
                'Debt-free countdown',
                style: theme.textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 4),
              Text(
                c.debtFree == null
                    ? 'Not on track yet'
                    : c.timeLeft == 'this month'
                    ? 'This month'
                    : '${c.timeLeft} to go',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              Text(
                c.debtFree == null
                    ? 'The payments don\'t keep up with the interest. Raise the monthly amount in the Plan.'
                    : 'Debt-free by ${_monthName(c.debtFree!)} on your Plan. You owe ${formatCents(c.owedCents, showCents: false)} now.',
                style: TextStyle(color: scheme.onPrimaryContainer),
              ),
              if (share != null) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 8,
                    color: scheme.positive,
                    backgroundColor: scheme.surface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${percent(share)} paid off since your highest, ${formatCents(c.peakOwedCents, showCents: false)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onPrimaryContainer),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _TrendsTab extends StatefulWidget {
  const _TrendsTab({required this.data, required this.report, required this.today});

  final FinanceData data;
  final MonthlyReport report;
  final DateTime today;

  @override
  State<_TrendsTab> createState() => _TrendsTabState();
}

class _TrendsTabState extends State<_TrendsTab> {
  int _months = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = widget.report;
    final cz = widget.data.categorizer;
    final totals = monthTotals(r, _months + 1);
    final whole = totals.where((m) => m.month != r.thisMonth).toList();
    int avg(int Function(MonthTotals) f) =>
        whole.isEmpty ? 0 : (whole.fold(0, (s, m) => s + f(m)) / whole.length).round();
    final trends = categoryTrends(r, cz, count: _months);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Center(
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 6, label: Text('6 months', key: Key('trend6'))),
              ButtonSegment(value: 12, label: Text('12 months', key: Key('trend12'))),
            ],
            selected: {_months},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _months = v.first),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IncomeSpendingBars(months: totals, partialLast: true),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  children: [
                    _Legend(color: scheme.positive, text: 'Money in'),
                    _Legend(color: scheme.negative, text: 'Spent'),
                  ],
                ),
                if (whole.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'On average ${formatCents(avg((m) => m.incomeCents), showCents: false)} in and '
                    '${formatCents(avg((m) => m.spentCents), showCents: false)} spent a month over ${whole.length} '
                    'whole month${whole.length == 1 ? '' : 's'}. This month (paler) is so far.',
                    key: const Key('trendAverages'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SectionHeader('By category'),
        if (trends.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No spending yet.'))
        else
          Card(
            child: Column(
              children: [
                for (final t in trends)
                  ListTile(
                    key: Key('trend_${t.categoryId}'),
                    title: Text(cz.category(t.categoryId)?.name ?? t.categoryId),
                    subtitle: Text(
                      [
                        '${formatCents(t.averageCents, showCents: false)}/month',
                        if (t.lastVsAverage case final v? when v.abs() >= 0.1)
                          'last month ${v > 0 ? '+' : '−'}${percent(v.abs())}',
                      ].join(' · '),
                    ),
                    trailing: Sparkline(t.months),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AppScope(
                          data: widget.data,
                          child: CategoryDetailScreen(categoryId: t.categoryId, today: widget.today),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(width: 6),
      Text(text, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _FlowTab extends StatelessWidget {
  const _FlowTab({
    required this.data,
    required this.report,
    required this.month,
    required this.today,
    required this.picker,
  });

  final FinanceData data;
  final MonthlyReport report;
  final Month month;
  final DateTime today;
  final Widget picker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final history = data.netWorth(today);
    final i = history.points.indexWhere((p) => p.month == month);
    final owed = i > 0 ? history.points[i].snapshot.owedCents - history.points[i - 1].snapshot.owedCents : null;
    final flow = moneyFlow(report, data.categorizer, month, owedChangeCents: owed);
    Widget row(FlowPart p) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(p.label)),
          Money(p.cents, showCents: false),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        picker,
        if (flow.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Nothing came in or went out this month.', textAlign: TextAlign.center),
          )
        else ...[
          Card(
            key: const Key('flowChart'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FlowChart(flow: flow),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            key: const Key('flowParts'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Came from', style: theme.textTheme.titleSmall),
                  for (final p in flow.sources) row(p),
                  const Divider(),
                  Text('Went to', style: theme.textTheme.titleSmall),
                  for (final p in flow.uses) row(p),
                  const SizedBox(height: 8),
                  Text(
                    'Debt paid down is the drop in what you owe on cards and loans (payments minus new charges). '
                    'Card payments and transfers between your own accounts aren\'t counted twice.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
