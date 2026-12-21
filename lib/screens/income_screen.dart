import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/income.dart';
import '../logic/money.dart';
import '../models/income_override.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'spending_screen.dart';

Future<void> openIncomeScreen(BuildContext context, {DateTime? today}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(
        data: data,
        child: IncomeScreen(today: today),
      ),
    ),
  );
}

/// Where money comes from, when the next paycheck lands, and income vs
/// spending month by month.
class IncomeScreen extends StatelessWidget {
  const IncomeScreen({super.key, this.today});

  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final now = today ?? DateTime.now();
    final plan = data.income(now);
    final report = data.report(now);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final counted = plan.sources.where((s) => s.counted).toList();
    final others = plan.sources.where((s) => !s.counted).toList();
    final next = plan.nextPaycheck;
    final months = report.recentMonths(12).reversed.toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Income')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Expected each month', style: theme.textTheme.bodyMedium),
                  Money(
                    plan.monthlyCents,
                    key: const Key('expectedMonthly'),
                    showCents: false,
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
                    color: scheme.positive,
                  ),
                  if (next != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Next paycheck: ${paydayLabel(next, now)}, about '
                      '${formatCents(next.typicalCents, showCents: false)} from ${next.name}',
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (plan.sources.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No income found in the last 12 months. If a paycheck shows up under another category, '
                'open it in Activity and change its category to Paycheck.',
              ),
            ),
          if (counted.isNotEmpty) const SectionHeader('Sources'),
          for (final s in counted) _SourceTile(source: s, today: now),
          if (others.isNotEmpty) ...[
            const SectionHeader('Not counted'),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'One-off, stopped, or left out by you. Tap one to change that.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            for (final s in others) _SourceTile(source: s, today: now),
          ],
          if (months.isNotEmpty) ...[
            const SectionHeader('Month by month'),
            Table(
              columnWidths: const {0: FlexColumnWidth(1.1)},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  children: [
                    for (final h in ['', 'Income', 'Spent', 'Left over'])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          h,
                          textAlign: h.isEmpty ? TextAlign.start : TextAlign.end,
                          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
                for (final m in months)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          '${DateFormat('MMM').format(m.start)}${m.year != report.thisMonth.year ? ' ${m.year % 100}' : ''}'
                          '${m == report.thisMonth ? '*' : ''}',
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Money(report.incomeIn(m), showCents: false, color: scheme.positive),
                      ),
                      Align(alignment: Alignment.centerRight, child: Money(report.spentIn(m), showCents: false)),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Money(
                          report.incomeIn(m) - report.spentIn(m),
                          showCents: false,
                          color: report.incomeIn(m) >= report.spentIn(m) ? scheme.positive : scheme.negative,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '* so far. Card payments and transfers aren\'t counted, so money moved between your own '
                'accounts doesn\'t show up as spending.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source, required this.today});

  final IncomeSource source;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final s = source;
    final scheme = Theme.of(context).colorScheme;
    final String status;
    if (s.ignored) {
      status = 'Left out by you';
    } else if (!s.active) {
      status = 'Last paid ${DateFormat.yMMMd().format(s.lastPaid)}: stopped?';
    } else if (s.monthlyCents == 0) {
      status = 'One-off · last ${DateFormat.MMMd().format(s.lastPaid)}';
    } else {
      status = [s.schedule.label, if (s.nextPay != null) 'next ${paydayLabel(s, today)}'].join(' · ');
    }
    return Card(
      child: ListTile(
        key: Key('source_${s.key}'),
        leading: CircleAvatar(
          backgroundColor: scheme.positive.withValues(alpha: 0.15),
          foregroundColor: scheme.positive,
          child: const Icon(Icons.payments_outlined),
        ),
        title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(status),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Money(s.typicalCents, showCents: false, style: Theme.of(context).textTheme.titleMedium),
            if (s.counted) Text('${formatCents(s.monthlyCents, showCents: false)}/mo'),
          ],
        ),
        onTap: () => _edit(context, s),
      ),
    );
  }

  Future<void> _edit(BuildContext context, IncomeSource s) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => AppScope(
      data: AppScope.of(context),
      child: _SourceEditor(source: s),
    ),
  );
}

class _SourceEditor extends StatefulWidget {
  const _SourceEditor({required this.source});

  final IncomeSource source;

  @override
  State<_SourceEditor> createState() => _SourceEditorState();
}

class _SourceEditorState extends State<_SourceEditor> {
  late final TextEditingController _name, _amount;
  late PaySchedule _schedule;
  late bool _counted;

  @override
  void initState() {
    super.initState();
    final s = widget.source;
    _name = TextEditingController(text: s.name);
    _amount = TextEditingController(text: centsToInput(s.typicalCents));
    _schedule = s.schedule;
    _counted = !s.ignored;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save({bool reset = false}) {
    final s = widget.source;
    final o = s.override;
    final name = _name.text.trim();
    final cents = parseCents(_amount.text);
    final typed = IncomeOverride(
      key: s.key,
      // Only store what differs from what the app worked out.
      name: name.isEmpty || (name == s.name && o?.name == null) ? o?.name : name,
      schedule: _schedule == s.detectedSchedule && o?.schedule == null ? null : _schedule,
      amountCents: cents == null || (cents == s.typicalCents && o?.amountCents == null) ? o?.amountCents : cents,
      ignored: !_counted,
    );
    final repo = AppScope.of(context).repo;
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      repo.saveIncomeOverride(reset ? IncomeOverride(key: s.key) : typed).catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.source;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Income source', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              key: const Key('sourceName'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PaySchedule>(
              key: const Key('sourceSchedule'),
              isExpanded: true,
              initialValue: _schedule,
              decoration: const InputDecoration(labelText: 'Paid'),
              items: [
                for (final p in PaySchedule.values)
                  DropdownMenuItem(value: p, child: Text(p == s.detectedSchedule ? '${p.label} (found)' : p.label)),
              ],
              onChanged: (p) => setState(() => _schedule = p ?? _schedule),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('sourceAmount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Usual payment', prefixText: r'$ '),
            ),
            SwitchListTile(
              key: const Key('sourceCounted'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Count in expected income'),
              subtitle: const Text('Turn off for one-offs like a tax refund'),
              value: _counted,
              onChanged: (v) => setState(() => _counted = v),
            ),
            Text('Recent payments', style: theme.textTheme.titleSmall),
            for (final p in s.payments.take(6))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${DateFormat.yMMMEd().format(p.date)}${p.extra ? ' · extra (bonus or refund)' : ''}',
                      ),
                    ),
                    Money(p.cents, color: theme.colorScheme.positive),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (s.override != null) TextButton(onPressed: () => _save(reset: true), child: const Text('Reset')),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(key: const Key('sourceSave'), onPressed: _save, child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
