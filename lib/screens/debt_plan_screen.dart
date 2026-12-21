import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/finance_data.dart';
import '../logic/debt_plan.dart';
import '../logic/money.dart';
import '../logic/monthly.dart';
import '../logic/payoff.dart';
import '../models/budget.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'consolidation_screen.dart';
import 'spending_screen.dart';

String monthYear(Month m) => DateFormat('MMM y').format(m.start);

/// How to pay down every card and loan: this month's payments, the payoff
/// date, and the choices behind the plan.
class DebtPlanScreen extends StatelessWidget {
  const DebtPlanScreen({super.key, this.today});

  /// For tests; the real date otherwise.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final now = today ?? DateTime.now();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Debt plan'),
        actions: [
          if (data.accounts != null && !data.debtPlan(now).isEmpty)
            IconButton(
              key: const Key('openConsolidation'),
              tooltip: 'Balance transfer or consolidation',
              icon: const Icon(Icons.compare_arrows),
              onPressed: () => openConsolidationScreen(context, now),
            ),
        ],
      ),
      body: data.accounts == null
          ? const Center(child: CircularProgressIndicator())
          : () {
              final plan = data.debtPlan(now);
              if (plan.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'No card or loan balances. When you link or add a card or loan that has a balance, its '
                    'payment plan shows up here.',
                    textAlign: TextAlign.center,
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _Summary(plan: plan),
                  for (final w in plan.warnings)
                    Card(
                      color: scheme.errorContainer,
                      child: ListTile(
                        leading: Icon(Icons.warning_amber, color: scheme.onErrorContainer),
                        title: Text(w, style: TextStyle(color: scheme.onErrorContainer)),
                      ),
                    ),
                  SectionHeader(
                    'This month: ${formatCents(plan.thisMonthCents, showCents: false)}',
                    trailing: plan.leftThisMonthCents == 0
                        ? Text(
                            'All paid',
                            style: TextStyle(color: scheme.positive, fontWeight: FontWeight.w700),
                          )
                        : Text('${formatCents(plan.leftThisMonthCents, showCents: false)} left'),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Pay these in your bank\'s app. Payments are ticked off here once they post.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  for (final r in plan.rows) _RowCard(row: r, today: now),
                  const SectionHeader('Your plan'),
                  _Settings(data: data, plan: plan),
                  _WhatIf(data: data, plan: plan),
                  _Windfalls(data: data, today: now),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('openSchedule'),
                    icon: const Icon(Icons.calendar_view_month),
                    label: const Text('Month-by-month schedule'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            _ScheduleScreen(plan: plan.plan, names: {for (final d in plan.debts) d.id: d.name}),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'The plan assumes rates and minimums stay as they are and no new purchases. It\'s a guide, '
                    'not financial advice.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              );
            }(),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.plan});

  final DebtPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = plan.plan;
    final free = p.debtFree;
    final total = plan.debts.fold(0, (s, d) => s + d.balanceCents);
    final other = plan.other;
    final diff = other.totalInterestCents - p.totalInterestCents;
    final minOnly = plan.minimumsOnly;
    final saved = minOnly.totalInterestCents - p.totalInterestCents;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(free == null ? 'Not on track to pay off' : 'Debt-free by', style: theme.textTheme.titleMedium),
            if (free != null)
              Text(
                DateFormat('MMMM y').format(free.start),
                key: const Key('debtFree'),
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, color: scheme.positive),
              ),
            const SizedBox(height: 4),
            Text(
              '${formatCents(total, showCents: false)} owed now · '
              '${formatCents(p.totalInterestCents, showCents: false)} interest from here'
              '${free == null ? '' : ' · ${p.months.length} months'}',
            ),
            const Divider(height: 20),
            if (other.finished && p.finished)
              Text(
                '${plan.otherStrategy.label} would ${diff > 0
                    ? 'cost ${formatCents(diff, showCents: false)} more'
                    : diff < 0
                    ? 'save ${formatCents(-diff, showCents: false)}'
                    : 'cost the same'} in interest'
                '${other.months.length != p.months.length ? ' and finish ${monthYear(other.debtFree!)}' : ''}.',
                key: const Key('compare'),
              ),
            const SizedBox(height: 4),
            Text(
              minOnly.finished
                  ? 'Paying only minimums: debt-free ${monthYear(minOnly.debtFree!)}, '
                        '${formatCents(minOnly.totalInterestCents, showCents: false)} interest'
                        '${saved > 0 ? '. This plan saves ${formatCents(saved, showCents: false)}.' : '.'}'
                  : 'Paying only minimums would never pay it off.',
              key: const Key('minimumsOnly'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({required this.row, required this.today});

  final DebtRow row;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final date = r.payBy ?? r.due;
    final when = date == null
        ? 'This month'
        : '${r.payBy != null ? 'Pay by ${DateFormat('MMM d').format(date)} (statement closes)' : 'Due ${DateFormat('MMM d').format(date)}'}'
              '${_inDays(date)}';
    return Card(
      key: Key('row_${r.account.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(accountIcon(r.account.type), color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.account.displayName, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
                      Text(when, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Money(r.plannedCents, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    if (r.done)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle, size: 16, color: scheme.positive),
                          const SizedBox(width: 4),
                          Text(
                            'Paid',
                            style: TextStyle(color: scheme.positive, fontWeight: FontWeight.w700),
                          ),
                        ],
                      )
                    else if (r.paidCents > 0)
                      Text(
                        '${formatCents(r.paidCents, showCents: false)} paid · ${formatCents(r.leftCents, showCents: false)} left',
                      )
                    else
                      Text(
                        '${formatCents(r.account.balanceCents, showCents: false)} owed',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [r.reason.label, if (r.paidOffIn != null) 'paid off ${monthYear(r.paidOffIn!)}'].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            for (final w in r.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 16, color: scheme.caution),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(w, style: TextStyle(color: scheme.caution)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _inDays(DateTime d) {
    final days = DateTime(d.year, d.month, d.day).difference(DateTime(today.year, today.month, today.day)).inDays;
    if (days == 0) return ', today';
    if (days == 1) return ', tomorrow';
    return days > 0 ? ', in $days days' : '';
  }
}

class _Settings extends StatelessWidget {
  const _Settings({required this.data, required this.plan});

  final FinanceData data;
  final DebtPlan plan;

  @override
  Widget build(BuildContext context) {
    final prefs = data.prefs;
    final mins = plan.plan.minimumsCents;
    return Card(
      child: Column(
        children: [
          ListTile(
            key: const Key('monthlyAmount'),
            leading: const Icon(Icons.savings_outlined),
            title: Text('Each month for debt: ${formatCents(plan.plan.monthlyCents, showCents: false)}'),
            subtitle: Text(
              prefs.debtMonthlyCents == null
                  ? 'Just the minimums (${formatCents(mins, showCents: false)}). Tap to put in more.'
                  : 'Minimums are ${formatCents(mins, showCents: false)}; the rest is extra.',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _editAmount(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<Strategy>(
                key: const Key('strategy'),
                segments: [
                  for (final s in Strategy.values)
                    ButtonSegment(
                      value: s,
                      label: Text(s.label, textAlign: TextAlign.center),
                    ),
                ],
                selected: {prefs.debtStrategy},
                showSelectedIcon: false,
                onSelectionChanged: (v) => _save(prefs.copyWith(debtStrategy: v.first)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              prefs.debtStrategy == Strategy.avalanche
                  ? 'Extra money goes to the highest interest rate first: the least interest overall.'
                  : 'Extra money goes to the smallest balance first: fewer accounts sooner, usually more interest.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SwitchListTile(
            key: const Key('creditScore'),
            title: const Text('Credit-score mode'),
            subtitle: const Text(
              'Pays cards down to 30% of their limit first, before the statement closes, so the balance the bank '
              'reports is lower. Can cost a little more interest.',
            ),
            value: prefs.creditScoreMode,
            onChanged: (v) => _save(prefs.copyWith(creditScoreMode: v)),
          ),
        ],
      ),
    );
  }

  void _save(UserPrefs p) => unawaited(data.repo.savePrefs(p));

  Future<void> _editAmount(BuildContext context) async {
    final mins = plan.plan.minimumsCents;
    final result = await showDialog<int?>(
      context: context,
      builder: (_) => FieldsDialog(
        initial: [data.prefs.debtMonthlyCents == null ? '' : centsToInput(data.prefs.debtMonthlyCents)],
        builder: (d, f) => AlertDialog(
          title: const Text('Each month for debt'),
          content: TextField(
            key: const Key('monthlyField'),
            controller: f[0],
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              prefixText: r'$ ',
              helperText: 'Minimums: ${formatCents(mins)}. Anything above goes to the plan.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, -1), child: const Text('Minimums only')),
            FilledButton(onPressed: () => Navigator.pop(d, parseCents(f[0].text) ?? -1), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (result == null) return;
    unawaited(
      data.repo.savePrefs(
        result < 0 ? data.prefs.copyWith(clearDebtMonthly: true) : data.prefs.copyWith(debtMonthlyCents: result),
      ),
    );
  }
}

/// "What if I paid $X more each month?"
class _WhatIf extends StatefulWidget {
  const _WhatIf({required this.data, required this.plan});

  final FinanceData data;
  final DebtPlan plan;

  @override
  State<_WhatIf> createState() => _WhatIfState();
}

class _WhatIfState extends State<_WhatIf> {
  double _extra = 0;
  static const _step = 2500;
  static const _max = 200000;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = widget.plan.plan;
    final extra = (_extra / _step).round() * _step;
    final monthly = base.monthlyCents + extra;
    final alt = extra == 0 ? base : widget.plan.withMonthly(monthly, widget.data.prefs);
    final sooner = base.finished && alt.finished ? base.months.length - alt.months.length : null;
    final saved = base.totalInterestCents - alt.totalInterestCents;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What if I paid more?', style: theme.textTheme.titleMedium),
            Slider(
              key: const Key('whatIf'),
              value: _extra,
              max: _max.toDouble(),
              divisions: _max ~/ _step,
              label: '+${formatCents(extra, showCents: false)}',
              onChanged: (v) => setState(() => _extra = v),
            ),
            Text(
              extra == 0
                  ? 'Slide to see what extra each month would do.'
                  : '+${formatCents(extra, showCents: false)}/month (${formatCents(monthly, showCents: false)} in all): '
                        '${alt.finished ? 'debt-free ${monthYear(alt.debtFree!)}' : 'still not paid off'}'
                        '${sooner != null && sooner > 0 ? ', $sooner month${sooner == 1 ? '' : 's'} sooner' : ''}'
                        '${saved > 0 ? ', ${formatCents(saved, showCents: false)} less interest' : ''}.',
              key: const Key('whatIfResult'),
            ),
            if (extra > 0)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    unawaited(widget.data.repo.savePrefs(widget.data.prefs.copyWith(debtMonthlyCents: monthly)));
                    setState(() => _extra = 0);
                  },
                  child: Text('Use ${formatCents(monthly, showCents: false)}/month'),
                ),
              ),
            Text(
              'Not sure what you can afford? The Home tab shows what\'s safe to spend until payday.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Windfalls extends StatelessWidget {
  const _Windfalls({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final list = [...data.prefs.windfalls]..sort((a, b) => a.month.compareTo(b.month));
    final thisMonth = Month.of(today);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ListTile(
            title: Text('One-time extra payments'),
            subtitle: Text('A tax refund, bonus or gift you\'ll put toward debt'),
          ),
          for (final w in list)
            ListTile(
              dense: true,
              leading: Icon(
                Icons.redeem,
                color: w.month.compareTo(thisMonth) < 0 ? Theme.of(context).colorScheme.outline : null,
              ),
              title: Text('${formatCents(w.cents, showCents: false)} in ${monthName(w.month, thisYear: thisMonth)}'),
              subtitle: w.note.isEmpty ? null : Text(w.note),
              trailing: IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close),
                onPressed: () => unawaited(
                  data.repo.savePrefs(data.prefs.copyWith(windfalls: [...data.prefs.windfalls]..remove(w))),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: TextButton.icon(
              key: const Key('addWindfall'),
              onPressed: () => _add(context, thisMonth),
              icon: const Icon(Icons.add),
              label: const Text('Add one'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, Month thisMonth) async {
    var month = thisMonth;
    final result = await showDialog<Windfall>(
      context: context,
      builder: (_) => FieldsDialog(
        initial: const ['', ''],
        builder: (d, f) => StatefulBuilder(
          builder: (d, setState) => AlertDialog(
            title: const Text('One-time extra payment'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<Month>(
                  initialValue: month,
                  decoration: const InputDecoration(labelText: 'Month'),
                  items: [
                    for (var i = 0; i < 24; i++)
                      DropdownMenuItem(value: thisMonth.plus(i), child: Text(monthYear(thisMonth.plus(i)))),
                  ],
                  onChanged: (m) => setState(() => month = m ?? month),
                ),
                TextField(
                  key: const Key('windfallAmount'),
                  controller: f[0],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount', prefixText: r'$ '),
                ),
                TextField(
                  controller: f[1],
                  decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. tax refund'),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  final cents = parseCents(f[0].text);
                  Navigator.pop(
                    d,
                    cents == null || cents <= 0 ? null : Windfall(month: month, cents: cents, note: f[1].text.trim()),
                  );
                },
                child: const Text('Add'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result == null) return;
    unawaited(data.repo.savePrefs(data.prefs.copyWith(windfalls: [...data.prefs.windfalls, result])));
  }
}

class _ScheduleScreen extends StatelessWidget {
  const _ScheduleScreen({required this.plan, required this.names});

  final PayoffPlan plan;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Schedule')),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: plan.months.length,
        itemBuilder: (context, i) {
          final m = plan.months[i];
          final offs = [
            for (final e in m.pays.entries)
              if (e.value.paidOff) names[e.key] ?? e.key,
          ];
          return ExpansionTile(
            initiallyExpanded: i == 0,
            title: Text(monthYear(m.month)),
            subtitle: Text(
              'Pay ${formatCents(m.paidCents, showCents: false)} · interest ${formatCents(m.interestCents, showCents: false)}'
              ' · ${formatCents(m.balanceAfterCents, showCents: false)} left'
              '${offs.isEmpty ? '' : '\nPaid off: ${offs.join(', ')}'}',
            ),
            children: [
              if (m.windfallCents > 0)
                ListTile(
                  dense: true,
                  title: Text('Includes a one-time ${formatCents(m.windfallCents, showCents: false)}'),
                ),
              for (final e in m.pays.entries)
                ListTile(
                  dense: true,
                  leading: e.value.paidOff
                      ? Icon(Icons.check_circle, color: scheme.positive)
                      : const SizedBox(width: 24),
                  title: Text(names[e.key] ?? e.key),
                  subtitle: Text(e.value.reason.label),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Money(e.value.cents, style: theme.textTheme.titleSmall),
                      Text(
                        '${formatCents(e.value.balanceAfterCents, showCents: false)} left',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
