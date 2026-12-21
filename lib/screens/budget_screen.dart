import 'dart:async';

import 'package:flutter/material.dart';

import '../data/finance_data.dart';
import '../logic/budget.dart';
import '../logic/categorize.dart';
import '../logic/money.dart';
import '../logic/monthly.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../theme.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'spending_screen.dart';

/// Categories a budget makes sense for: spending, and savings (money set
/// aside). Not income, card payments or transfers, which net out.
bool budgetable(Category c, Categorizer cz) => cz.isSpending(c.id) || c.group == CategoryGroup.savings;

Color levelColor(ColorScheme scheme, BudgetLevel level, Color normal) => switch (level) {
  BudgetLevel.ok => normal,
  BudgetLevel.near => scheme.caution,
  BudgetLevel.over => scheme.negative,
};

/// This month's budgets: how much is left in each, and the settings.
class BudgetView extends StatelessWidget {
  const BudgetView({super.key, required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final cz = data.categorizer;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final report = data.report(today);
    final budgets = (data.budgets ?? const <String, Budget>{}).values
        .where((b) => cz.category(b.categoryId) != null)
        .toList();
    final statuses = [for (final b in budgets) budgetStatus(b, report)];
    final budgeted = {for (final b in budgets) b.categoryId};
    final unbudgeted = [
      for (final id in report.categoryIds)
        if (!budgeted.contains(id) &&
            cz.category(id) != null &&
            budgetable(cz.category(id)!, cz) &&
            report.inMonth(id, report.thisMonth) > 0)
          id,
    ]..sort((a, b) => report.inMonth(b, report.thisMonth).compareTo(report.inMonth(a, report.thisMonth)));

    final available = statuses.fold(0, (s, x) => s + x.availableCents);
    final spent = statuses.fold(0, (s, x) => s + x.spentCents);
    final needAttention = statuses.where((s) => s.level != BudgetLevel.ok).length;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (data.prefs.everyDollar) _AssignCard(assignment: Assignment.of(budgets, data.income(today), report)),
        if (budgets.isEmpty)
          _Intro(report: report, today: today)
        else ...[
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${monthName(report.thisMonth)} budgets', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _Figure('Budgeted', available)),
                      Expanded(child: _Figure('Spent', spent)),
                      Expanded(
                        child: _Figure(
                          available - spent >= 0 ? 'Left' : 'Over',
                          (available - spent).abs(),
                          key: const Key('budgetLeft'),
                          color: available - spent >= 0 ? scheme.positive : scheme.negative,
                        ),
                      ),
                    ],
                  ),
                  if (needAttention > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '$needAttention budget${needAttention == 1 ? '' : 's'} at 80% or more',
                      style: TextStyle(color: scheme.caution, fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ),
          for (final group in CategoryGroup.values)
            ...() {
              final list = statuses.where((s) => cz.groupOf(s.categoryId) == group).toList()
                ..sort((a, b) => b.fraction.compareTo(a.fraction));
              if (list.isEmpty) return const <Widget>[];
              return [SectionHeader(group.label), for (final s in list) BudgetTile(status: s, today: today)];
            }(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: OutlinedButton.icon(
              key: const Key('addBudget'),
              onPressed: () => openBudgetEditor(context, today: today),
              icon: const Icon(Icons.add),
              label: const Text('Add a budget'),
            ),
          ),
        ],
        if (unbudgeted.isNotEmpty && budgets.isNotEmpty) ...[
          const SectionHeader('Spent without a budget'),
          for (final id in unbudgeted)
            ListTile(
              leading: CategoryAvatar(category: cz.category(id)),
              title: Text(cz.category(id)!.name),
              subtitle: const Text('Tap to set a budget'),
              trailing: Money(report.inMonth(id, report.thisMonth)),
              onTap: () => openBudgetEditor(context, today: today, categoryId: id),
            ),
        ],
        const SectionHeader('Settings'),
        SwitchListTile(
          key: const Key('everyDollar'),
          secondary: const Icon(Icons.work_outline),
          title: const Text('Give every dollar a job'),
          subtitle: const Text('Budget all of your expected income, so nothing is left unplanned'),
          value: data.prefs.everyDollar,
          onChanged: (v) => unawaited(data.repo.savePrefs(data.prefs.copyWith(everyDollar: v))),
        ),
        SwitchListTile(
          key: const Key('budgetAlerts'),
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Alert me at 80% and 100%'),
          subtitle: const Text('A phone notification after your bank syncs, once per budget each month'),
          value: data.prefs.budgetAlerts,
          onChanged: (v) => _setAlerts(context, data, v),
        ),
        if (data.prefs.budgetAlerts && data.notifications != null)
          ListTile(
            key: const Key('testAlert'),
            leading: const SizedBox(width: 24),
            title: const Text('Send a test alert'),
            subtitle: const Text('Checks that notifications reach this phone'),
            onTap: () => _sendTest(context, data),
          ),
      ],
    );
  }

  Future<void> _sendTest(BuildContext context, FinanceData data) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final phones = await data.notifications!.sendTest();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            phones == 0
                ? 'No phone is set up for alerts yet. Turn alerts off and on again.'
                : 'Sent. It should appear in a few seconds.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Couldn\'t send: $e')));
    }
  }

  Future<void> _setAlerts(BuildContext context, FinanceData data, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await data.setBudgetAlerts(on)) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Notifications are off for Debt Ridder. Turn them on in the phone\'s Settings > Apps.'),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Couldn\'t change alerts: $e')));
    }
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.cents, {super.key, this.color});

  final String label;
  final int cents;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        Money(cents, showCents: false, color: color, style: theme.textTheme.titleLarge),
      ],
    );
  }
}

class _AssignCard extends StatelessWidget {
  const _AssignCard({required this.assignment});

  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final a = assignment;
    final left = a.toAssignCents;
    final (title, color) = left > 0
        ? ('${formatCents(left, showCents: false)} left to give a job', scheme.caution)
        : left < 0
        ? ('${formatCents(-left, showCents: false)} more budgeted than you earn', scheme.negative)
        : ('Every dollar has a job', scheme.positive);
    return Card(
      key: const Key('assignCard'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      color: color.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${a.incomeIsExpected ? 'Expected income' : 'Income so far'} '
              '${formatCents(a.incomeCents, showCents: false)} · budgeted '
              '${formatCents(a.assignedCents, showCents: false)}',
            ),
            if (a.incomeCents == 0)
              Text(
                'No income found yet, so there\'s nothing to assign. Income shows up after a paycheck syncs.',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.report, required this.today});

  final MonthlyReport report;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final cz = data.categorizer;
    final suggestions = <Budget>[
      for (final id in report.categoryIds)
        if (cz.category(id) != null && cz.isSpending(id) && suggestedLimit(report.stats(id)) > 0)
          Budget(categoryId: id, limitCents: suggestedLimit(report.stats(id)), since: report.thisMonth),
    ];
    final total = suggestions.fold(0, (s, b) => s + b.limitCents);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Set a monthly limit for the categories you want to keep an eye on. The app shows what\'s left, '
            'and can alert you at 80% and 100%.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          if (suggestions.isNotEmpty)
            FilledButton.icon(
              key: const Key('startFromAverages'),
              icon: const Icon(Icons.auto_awesome),
              label: Text('Start from my usual spending (${suggestions.length})'),
              onPressed: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Start from usual spending?'),
                    content: Text(
                      'Sets ${suggestions.length} budgets, ${formatCents(total, showCents: false)} a month in all, '
                      'from what you usually spend in each category (rounded up to \$10). You can change any of them.',
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Set budgets')),
                    ],
                  ),
                );
                if (yes == true) {
                  for (final b in suggestions) {
                    unawaited(data.repo.saveBudget(b));
                  }
                }
              },
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('addBudget'),
            icon: const Icon(Icons.add),
            label: const Text('Add a budget'),
            onPressed: () => openBudgetEditor(context, today: today),
          ),
        ],
      ),
    );
  }
}

class BudgetTile extends StatelessWidget {
  const BudgetTile({super.key, required this.status, required this.today});

  final BudgetStatus status;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final data = AppScope.of(context);
    final category = data.categorizer.category(s.categoryId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = levelColor(scheme, s.level, category?.colorValue ?? scheme.primary);
    final carry = s.carryCents;
    return ListTile(
      key: Key('budget_${s.categoryId}'),
      leading: CategoryAvatar(category: category),
      title: Row(
        children: [
          Expanded(child: Text(category?.name ?? s.categoryId, overflow: TextOverflow.ellipsis)),
          Text(
            s.leftCents >= 0
                ? '${formatCents(s.leftCents, showCents: false)} left'
                : '${formatCents(-s.leftCents, showCents: false)} over',
            style: TextStyle(
              color: s.leftCents >= 0 ? (s.level == BudgetLevel.ok ? null : scheme.caution) : scheme.negative,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: s.fraction.clamp(0, 1),
              minHeight: 8,
              color: color,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${formatCents(s.spentCents, showCents: false)} of ${formatCents(s.availableCents, showCents: false)}'
            '${carry == 0
                ? ''
                : carry > 0
                ? ' (incl. ${formatCents(carry, showCents: false)} rolled over)'
                : ' (${formatCents(-carry, showCents: false)} overspent before)'}',
          ),
        ],
      ),
      onTap: () => openBudgetEditor(context, today: today, categoryId: s.categoryId),
    );
  }
}

/// Opens the editor for the budget of [categoryId], or a new budget.
Future<void> openBudgetEditor(BuildContext context, {required DateTime today, String? categoryId}) {
  final data = AppScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => AppScope(
      data: data,
      child: BudgetEditor(today: today, categoryId: categoryId),
    ),
  );
}

class BudgetEditor extends StatefulWidget {
  const BudgetEditor({super.key, required this.today, this.categoryId});

  final DateTime today;
  final String? categoryId;

  @override
  State<BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends State<BudgetEditor> {
  String? _categoryId;
  final _amount = TextEditingController();
  bool _rollover = false;
  String? _error;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _choose(widget.categoryId);
  }

  void _choose(String? id) {
    _categoryId = id;
    if (id == null) return;
    final data = AppScope.of(context);
    final existing = data.budgets?[id];
    _rollover = existing?.rollover ?? false;
    final cents = existing?.limitCents ?? suggestedLimit(data.report(widget.today).stats(id));
    _amount.text = cents == 0 ? '' : centsToInput(cents).replaceAll(RegExp(r'\.00$'), '');
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final id = _categoryId;
    final cents = parseCents(_amount.text);
    if (id == null) return setState(() => _error = 'Choose a category');
    if (cents == null || cents <= 0) return setState(() => _error = 'Enter a monthly amount');
    final data = AppScope.of(context);
    final budget = updatedBudget(
      old: data.budgets?[id],
      categoryId: id,
      limitCents: cents,
      rollover: _rollover,
      report: data.report(widget.today),
    );
    _write(data.repo.saveBudget(budget));
  }

  void _write(Future<void> f) {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(f.catchError((Object e) => messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')))));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final cz = data.categorizer;
    final theme = Theme.of(context);
    final id = _categoryId;
    final existing = id == null ? null : data.budgets?[id];
    final report = data.report(widget.today);
    final stats = id == null ? null : report.stats(id);
    final category = id == null ? null : cz.category(id);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(existing == null ? 'New budget' : 'Budget', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            InkWell(
              key: const Key('budgetCategory'),
              onTap: widget.categoryId != null
                  ? null
                  : () async {
                      final taken = data.budgets?.keys.toSet() ?? const <String>{};
                      final picked = await pickCategory(
                        context,
                        selected: _categoryId,
                        where: (c) => budgetable(c, cz) && !taken.contains(c.id),
                      );
                      if (picked != null) setState(() => _choose(picked));
                    },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Category'),
                child: Row(
                  children: [
                    if (category != null) ...[CategoryAvatar(category: category, radius: 12), const SizedBox(width: 8)],
                    Expanded(child: Text(category?.name ?? 'Choose…')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('budgetAmount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Each month', prefixText: r'$ ', errorText: _error),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (stats != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  [
                    if (stats.averageCents != null) 'Usually ${formatCents(stats.averageCents!, showCents: false)}/mo',
                    'last month ${formatCents(stats.lastMonthCents, showCents: false)}',
                    'this month so far ${formatCents(stats.thisMonthCents, showCents: false)}',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            SwitchListTile(
              key: const Key('budgetRollover'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Roll over'),
              subtitle: const Text(
                'Unspent money adds to next month; overspending comes out of it. Good for things that '
                'don\'t happen every month, like car repairs or gifts.',
              ),
              value: _rollover,
              onChanged: (v) => setState(() => _rollover = v),
            ),
            if (existing != null && existing.rollover)
              Text(
                'Carried over so far: ${formatCents(carryInto(existing, report, report.thisMonth), showCents: false)}. '
                'It stays if you change the amount${_rollover ? '' : ', and is dropped if you turn rollover off'}.',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                if (existing != null)
                  TextButton(
                    key: const Key('deleteBudget'),
                    onPressed: () => _write(data.repo.deleteBudget(existing.categoryId)),
                    child: const Text('Remove budget'),
                  ),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                FilledButton(key: const Key('saveBudget'), onPressed: _save, child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
