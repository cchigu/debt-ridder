import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/income.dart';
import '../logic/money.dart';
import '../logic/monthly.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../theme.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'activity_screen.dart';
import 'bills_screen.dart';
import 'budget_screen.dart';
import 'categories_screen.dart';
import 'income_screen.dart';
import 'rules_screen.dart';

/// Which figure the category list shows and sorts by.
enum SpendPeriod {
  thisMonth('This month'),
  lastMonth('Last month'),
  last3('Last 3 months'),
  average('Monthly average');

  const SpendPeriod(this.label);
  final String label;

  int of(CategoryStats s) => switch (this) {
    thisMonth => s.thisMonthCents,
    lastMonth => s.lastMonthCents,
    last3 => s.last3MonthsCents,
    average => s.averageCents ?? 0,
  };
}

String monthName(Month m, {bool short = false, Month? thisYear}) {
  final sameYear = thisYear == null || thisYear.year == m.year;
  return DateFormat(short ? 'MMM' : (sameYear ? 'MMMM' : 'MMMM y')).format(m.start);
}

/// Income vs spending by month, and how much went to each category.
class SpendingScreen extends StatefulWidget {
  const SpendingScreen({super.key, this.today, this.initialTab = 0});

  /// For tests; the real date otherwise.
  final DateTime? today;

  /// 0 = Budget, 1 = Breakdown.
  final int initialTab;

  @override
  State<SpendingScreen> createState() => _SpendingScreenState();
}

class _SpendingScreenState extends State<SpendingScreen> {
  SpendPeriod _period = SpendPeriod.thisMonth;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final today = widget.today ?? DateTime.now();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cz = data.categorizer;
    final txns = data.transactions;

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Spending'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Budget'),
              Tab(text: 'Breakdown'),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Bills & subscriptions',
              icon: const Icon(Icons.receipt_long),
              onPressed: () => openBillsScreen(context),
            ),
            IconButton(tooltip: 'Rules', icon: const Icon(Icons.rule), onPressed: () => openRulesScreen(context)),
            IconButton(
              tooltip: 'Edit categories',
              icon: const Icon(Icons.category_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AppScope(data: data, child: const CategoriesScreen()),
                ),
              ),
            ),
          ],
        ),
        body: TabBarView(
          children: [
            txns == null ? const Center(child: CircularProgressIndicator()) : BudgetView(today: today),
            txns == null
                ? const Center(child: CircularProgressIndicator())
                : txns.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Link a bank on the Accounts tab to see where your money goes each month.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : () {
                    final report = data.report(today);
                    final plan = data.income(today);
                    final rows = <(Category?, String, CategoryStats)>[
                      for (final id in report.categoryIds) (cz.category(id), id, report.stats(id)),
                    ];
                    final spending = rows.where((r) => cz.isSpending(r.$2)).toList();
                    final income = rows.where((r) => cz.isIncome(r.$2)).toList();
                    int total(List<(Category?, String, CategoryStats)> list) =>
                        list.fold(0, (sum, r) => sum + _period.of(r.$3));
                    final spendTotal = total(spending);
                    final maxRow = spending.fold(0, (m, r) => _period.of(r.$3) > m ? _period.of(r.$3) : m);
                    final s0 = spending.isEmpty ? null : spending.first.$3;

                    return ListView(
                      padding: const EdgeInsets.only(bottom: 32),
                      children: [
                        _IncomeVsSpending(report: report),
                        _IncomeCard(plan: plan, today: today),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              for (final p in SpendPeriod.values)
                                ChoiceChip(
                                  label: Text(p.label),
                                  selected: _period == p,
                                  onSelected: (_) => setState(() => _period = p),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Text(
                                  _periodNote(report, s0),
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                              Money(
                                spendTotal,
                                key: const Key('spendTotal'),
                                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        for (final group in CategoryGroup.values)
                          ...() {
                            final list = spending.where((r) => cz.groupOf(r.$2) == group).toList()
                              ..sort((a, b) => _period.of(b.$3).compareTo(_period.of(a.$3)));
                            if (list.isEmpty) return const <Widget>[];
                            return [
                              SectionHeader(group.label, trailing: Money(total(list))),
                              for (final r in list)
                                _CategoryRow(
                                  category: r.$1,
                                  categoryId: r.$2,
                                  stats: r.$3,
                                  period: _period,
                                  maxCents: maxRow,
                                  today: today,
                                ),
                            ];
                          }(),
                        if (income.isNotEmpty) ...[
                          SectionHeader('Income', trailing: Money(total(income), color: scheme.positive)),
                          for (final r in income)
                            _CategoryRow(
                              category: r.$1,
                              categoryId: r.$2,
                              stats: r.$3,
                              period: _period,
                              maxCents: 0,
                              today: today,
                              positive: true,
                            ),
                        ],
                      ],
                    );
                  }(),
          ],
        ),
      ),
    );
  }

  String _periodNote(MonthlyReport report, CategoryStats? s) => switch (_period) {
    SpendPeriod.thisMonth => 'Spent in ${monthName(report.thisMonth)} so far',
    SpendPeriod.lastMonth => 'Spent in ${monthName(report.lastMonth, thisYear: report.thisMonth)}',
    SpendPeriod.last3 =>
      (s?.monthsInLast3 ?? 0) < 3
          ? 'Spent in the last ${s?.monthsInLast3 ?? 0} whole month(s): that\'s all the history so far'
          : 'Spent in the 3 whole months before this one',
    SpendPeriod.average =>
      (s?.monthsAveraged ?? 0) == 0
          ? 'No whole month of history yet'
          : 'Average per month over the last ${s!.monthsAveraged} whole month${s.monthsAveraged == 1 ? '' : 's'}',
  };
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.categoryId,
    required this.stats,
    required this.period,
    required this.maxCents,
    required this.today,
    this.positive = false,
  });

  final Category? category;
  final String categoryId;
  final CategoryStats stats;
  final SpendPeriod period;
  final int maxCents;
  final DateTime today;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = period.of(stats);
    final avg = stats.averageCents;
    final sub = period == SpendPeriod.average
        ? 'Last month ${formatCents(stats.lastMonthCents, showCents: false)}'
        : avg == null
        ? 'Last month ${formatCents(stats.lastMonthCents, showCents: false)}'
        : 'Avg ${formatCents(avg, showCents: false)}/mo';
    return ListTile(
      key: Key('cat_$categoryId'),
      leading: CategoryAvatar(category: category),
      title: Text(category?.name ?? 'Uncategorized'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(sub),
          if (maxCents > 0 && value > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: value / maxCents,
                  minHeight: 4,
                  color: category?.colorValue ?? scheme.primary,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
        ],
      ),
      trailing: Money(value, style: theme.textTheme.titleMedium, color: positive ? scheme.positive : null),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AppScope(
            data: AppScope.of(context),
            child: CategoryDetailScreen(categoryId: categoryId, today: today),
          ),
        ),
      ),
    );
  }
}

/// Income and spending per month for the last 6 months, as bars.
class _IncomeVsSpending extends StatefulWidget {
  const _IncomeVsSpending({required this.report});

  final MonthlyReport report;

  @override
  State<_IncomeVsSpending> createState() => _IncomeVsSpendingState();
}

class _IncomeVsSpendingState extends State<_IncomeVsSpending> {
  Month? _selected;

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final months = r.recentMonths(6);
    final selected = _selected != null && months.contains(_selected) ? _selected! : r.thisMonth;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final max = months.fold(1, (m, x) {
      final v = r.incomeIn(x) > r.spentIn(x) ? r.incomeIn(x) : r.spentIn(x);
      return v > m ? v : m;
    });
    final inc = r.incomeIn(selected), out = r.spentIn(selected);
    final left = inc - out;
    const barArea = 96.0;

    Widget bar(int v, Color c) => Container(
      width: 10,
      height: v <= 0 ? 0 : (v / max * barArea).clamp(2, barArea),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
    );

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Income vs spending', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            SizedBox(
              height: barArea + 22,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final m in months)
                    Expanded(
                      child: InkWell(
                        key: Key('month_$m'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _selected = m),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                bar(r.incomeIn(m), scheme.positive),
                                const SizedBox(width: 3),
                                bar(r.spentIn(m), scheme.negative),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              monthName(m, short: true),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: m == selected ? FontWeight.w800 : null,
                                color: m == selected ? scheme.onSurface : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 20),
            Text(
              '${monthName(selected, thisYear: r.thisMonth)}${selected == r.thisMonth ? ' so far' : ''}',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Figure('Income', inc, scheme.positive),
                _Figure('Spent', out, scheme.negative),
                _Figure(
                  left >= 0 ? 'Left over' : 'Overspent',
                  left.abs(),
                  left >= 0 ? scheme.positive : scheme.negative,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.cents, this.color);

  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: formatCents(cents, showCents: false),
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _IncomeCard extends StatelessWidget {
  const _IncomeCard({required this.plan, required this.today});

  final IncomePlan plan;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final next = plan.nextPaycheck;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: ListTile(
        key: const Key('incomeCard'),
        leading: const Icon(Icons.payments_outlined),
        title: Text(
          plan.monthlyCents > 0 ? 'Expected income ${formatCents(plan.monthlyCents, showCents: false)}/mo' : 'Income',
        ),
        subtitle: Text(
          next != null
              ? 'Next: ${next.name}, ${paydayLabel(next, today)} (about ${formatCents(next.typicalCents, showCents: false)})'
              : plan.sources.isEmpty
              ? 'No income found yet'
              : 'Sources and pay schedule',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openIncomeScreen(context, today: today),
      ),
    );
  }
}

/// "today", "tomorrow", "Fri, Dec 26".
String nextPayLabel(DateTime d, DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  final days = DateTime(d.year, d.month, d.day).difference(t).inDays;
  if (days == 0) return 'today';
  if (days == 1) return 'tomorrow';
  return DateFormat('EEE, MMM d').format(d);
}

/// When [s] pays next: "Fri, Jan 2", or "Jan 2–6" when it comes anywhere in
/// a window of days.
String paydayLabel(IncomeSource s, DateTime today) {
  final to = s.nextPay!, from = s.nextPayFrom;
  if (from == null) return nextPayLabel(to, today);
  final a = DateFormat('MMM d').format(from);
  return from.month == to.month ? '$a–${to.day}' : '$a–${DateFormat('MMM d').format(to)}';
}

/// One category, month by month, with its transactions.
class CategoryDetailScreen extends StatefulWidget {
  const CategoryDetailScreen({super.key, required this.categoryId, this.today});

  final String categoryId;
  final DateTime? today;

  @override
  State<CategoryDetailScreen> createState() => _CategoryDetailScreenState();
}

class _CategoryDetailScreenState extends State<CategoryDetailScreen> {
  Month? _selected;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final today = widget.today ?? DateTime.now();
    final cz = data.categorizer;
    final id = widget.categoryId;
    final category = cz.category(id);
    final report = data.report(today);
    final stats = report.stats(id);
    final months = report.recentMonths(12).reversed.toList();
    final selected = _selected ?? report.thisMonth;
    final max = months.fold(1, (m, x) => report.inMonth(id, x).abs() > m ? report.inMonth(id, x).abs() : m);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = category?.colorValue ?? scheme.primary;
    final txns = (data.transactions ?? const <Txn>[])
        .where((t) => Month.of(t.date) == selected && cz.of(t).splits.any((s) => s.categoryId == id))
        .toList();
    final accounts = {for (final a in data.accounts ?? const []) a.id: a};
    final positive = cz.isIncome(id);

    Widget stat(String label, int? cents, String? note) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 2),
              cents == null
                  ? Text('—', style: theme.textTheme.titleLarge)
                  : Money(cents, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              if (note != null) Text(note, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CategoryAvatar(category: category, radius: 14),
            const SizedBox(width: 10),
            Flexible(child: Text(category?.name ?? 'Uncategorized', overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Row(
            children: [
              stat('This month', stats.thisMonthCents, 'so far'),
              stat('Last month', stats.lastMonthCents, monthName(report.lastMonth, thisYear: report.thisMonth)),
            ],
          ),
          Row(
            children: [
              stat(
                'Last 3 months',
                stats.monthsInLast3 == 0 ? null : stats.last3MonthsCents,
                stats.monthsInLast3 < 3 ? '${stats.monthsInLast3} whole month(s) of history' : null,
              ),
              stat(
                'Monthly average',
                stats.averageCents,
                stats.monthsAveraged == 0
                    ? 'needs a whole month'
                    : 'over ${stats.monthsAveraged} month${stats.monthsAveraged == 1 ? '' : 's'}',
              ),
            ],
          ),
          const SectionHeader('By month'),
          for (final m in months)
            InkWell(
              key: Key('detail_$m'),
              onTap: () => setState(() => _selected = m),
              child: Container(
                color: m == selected ? scheme.secondaryContainer.withValues(alpha: 0.5) : null,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        '${monthName(m, short: true)}${m.year != report.thisMonth.year ? ' ${m.year}' : ''}',
                        style: TextStyle(fontWeight: m == selected ? FontWeight.w700 : null),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: report.inMonth(id, m).abs() / max,
                          minHeight: 8,
                          color: color,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 96,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Money(report.inMonth(id, m), showCents: false, color: positive ? scheme.positive : null),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SectionHeader(
            '${monthName(selected, thisYear: report.thisMonth)}: ${txns.length} transaction${txns.length == 1 ? '' : 's'}',
          ),
          if (txns.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('Nothing in this category that month.')),
          for (final t in txns) TxnTile(txn: t, account: accounts[t.accountId]),
        ],
      ),
    );
  }
}
