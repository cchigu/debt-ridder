import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/finance_data.dart';
import '../logic/bill_calendar.dart';
import '../logic/budget.dart';
import '../logic/credit_score.dart';
import '../logic/money.dart';
import '../logic/monthly.dart';
import '../logic/review.dart';
import '../logic/summary.dart';
import '../models/account.dart';
import '../theme.dart';
import '../widgets/bank_actions.dart';
import '../widgets/common.dart';
import 'account_editor.dart';
import 'income_screen.dart';
import 'bills_screen.dart';
import 'forecast_screen.dart';
import 'credit_score_screen.dart';
import 'net_worth_screen.dart';
import 'reports_screen.dart';
import 'spending_screen.dart';

/// Where things stand: debt, cash, credit use and what's due next.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.today, this.onOpenPlan, this.onOpenSettings});

  /// For tests; the real date otherwise.
  final DateTime? today;

  /// Switches to the Plan tab.
  final VoidCallback? onOpenPlan;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final accounts = data.accounts;
    final now = today ?? DateTime.now();
    final active = accounts?.where((a) => !a.archived).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Debt Ridder'),
        actions: [
          if (active?.isNotEmpty ?? false)
            IconButton(
              key: const Key('openReports'),
              tooltip: 'Reports',
              icon: const Icon(Icons.insights_outlined),
              onPressed: () => openReportsScreen(context),
            ),
          if (onOpenSettings != null)
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: onOpenSettings),
        ],
      ),
      body: data.error != null && accounts == null
          ? _Message('Couldn\'t load your accounts.\n${data.error}')
          : active == null
          ? const Center(child: CircularProgressIndicator())
          : active.isEmpty
          ? const _Empty()
          : _Overview(summary: Summary.of(active, now), today: now, data: data, onOpenPlan: onOpenPlan),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.summary, required this.today, required this.data, this.onOpenPlan});

  final Summary summary;
  final DateTime today;
  final FinanceData data;
  final VoidCallback? onOpenPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = summary;
    final utilization = s.utilization;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        for (final c in (data.connections ?? const []).where((c) => c.needsAttention)) ...[
          Card(
            color: scheme.errorContainer,
            child: ListTile(
              leading: Icon(Icons.sync_problem, color: scheme.onErrorContainer),
              title: Text(
                '${c.institutionName}: ${c.newAccountsAvailable && !c.status.fixedBySignIn ? 'new accounts available' : c.status.label.toLowerCase()}',
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              subtitle: Text(
                'Balances may be out of date until it\'s fixed.',
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              onTap: () => showConnectionSheet(context, c),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if ((data.accounts ?? const []).any((a) => !a.archived && a.type == AccountType.checking)) ...[
          _SafeToSpendCard(data: data, today: today),
          const SizedBox(height: 12),
          _CashFlowCard(data: data, today: today),
          const SizedBox(height: 12),
        ],
        if (today.day <= 10 && (data.transactions?.isNotEmpty ?? false)) ...[
          _ReviewCard(data: data, today: today),
          const SizedBox(height: 12),
        ],
        if (data.billOverrides != null) ...[_BillsCard(data: data, today: today), const SizedBox(height: 12)],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total debt', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Money(
                  s.debtCents,
                  showCents: false,
                  style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w600),
                  color: s.debtCents > 0 ? scheme.negative : scheme.positive,
                ),
                const SizedBox(height: 8),
                Text(
                  'Cards ${formatCents(s.cardDebtCents, showCents: false)}'
                  '  ·  Loans ${formatCents(s.loanDebtCents, showCents: false)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        if (s.debtCents > 0) ...[const SizedBox(height: 12), _PlanCard(data: data, today: today, onTap: onOpenPlan)],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _Stat(
                label: 'Cash',
                cents: s.cashCents,
                color: s.cashCents >= 0 ? scheme.positive : scheme.negative,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Stat(
                key: const Key('homeNetWorth'),
                label: 'Net worth',
                cents: s.netCents,
                color: s.netCents >= 0 ? scheme.positive : scheme.negative,
                onTap: () => openNetWorthScreen(context),
              ),
            ),
          ],
        ),
        if (utilization != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Credit used', style: theme.textTheme.titleMedium)),
                      Text(
                        percent(utilization),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: utilizationColor(scheme, utilization),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  UtilizationBar(utilization, height: 8),
                  const SizedBox(height: 8),
                  Text(
                    '${formatCents(s.cardDebtCents, showCents: false)} of '
                    '${formatCents(s.cardLimitCents, showCents: false)} in limits. '
                    'Under 30% helps your credit score; under 10% is best.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (data.creditScores != null) ...[const SizedBox(height: 12), _CreditScoreTile(data: data, today: today)],
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.event_repeat),
            title: const Text('Minimum payments each month'),
            trailing: Money(s.minimumsCents, style: theme.textTheme.titleMedium),
          ),
        ),
        if (data.transactions?.isNotEmpty ?? false) ...[
          const SizedBox(height: 12),
          _ThisMonth(data: data, today: today),
        ],
        if (s.upcoming.isNotEmpty) ...[
          const SectionHeader('Coming up'),
          Card(
            child: Column(
              children: [for (final item in s.upcoming.take(6)) _DueTile(item: item, today: today)],
            ),
          ),
        ],
      ],
    );
  }
}

/// What can be spent before payday, with how it's worked out, and any
/// budgets running low.
class _SafeToSpendCard extends StatelessWidget {
  const _SafeToSpendCard({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statuses = data.budgetStatuses(today);
    final safe = data.safeToSpend(today);
    final warn = statuses.where((s) => s.level != BudgetLevel.ok).toList()
      ..sort((a, b) => b.fraction.compareTo(a.fraction));
    final until = safe.untilPayday
        ? 'until payday, ${nextPayLabel(safe.until, today)}'
        : 'until the end of ${DateFormat('MMMM').format(today)}';
    Widget line(String label, int cents) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Money(cents, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    return Card(
      key: const Key('safeToSpend'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Safe to spend $until', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Money(
                  safe.safeCents,
                  showCents: false,
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
                  color: safe.safeCents > 0 ? scheme.positive : scheme.negative,
                ),
                const SizedBox(width: 8),
                if (safe.perDayCents > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('about ${formatCents(safe.perDayCents, showCents: false)}/day'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            line('Checking', safe.cashCents),
            if (safe.billsCents > 0) line('− Minimum payments due by then (${safe.bills.length})', -safe.billsCents),
            if (safe.recurringCents > 0)
              line('− Bills from checking by then (${safe.recurring.length})', -safe.recurringCents),
            if (safe.essentialsLeftCents > 0) line('− Still to spend in essentials budgets', -safe.essentialsLeftCents),
            for (final s in warn.take(3))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${data.categorizer.category(s.categoryId)?.name}: '
                  '${s.level == BudgetLevel.over ? 'over budget by ${formatCents(-s.leftCents, showCents: false)}' : '${formatCents(s.leftCents, showCents: false)} left (${(s.fraction * 100).round()}% used)'}',
                  style: TextStyle(
                    color: s.level == BudgetLevel.over ? scheme.negative : scheme.caution,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Early in the month: how last month went, and a way into its review.
/// The latest credit score, or a nudge to add this month's.
class _CreditScoreTile extends StatelessWidget {
  const _CreditScoreTile({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final h = data.scoreHistory;
    final latest = h.latest;
    final due = h.dueFor(today);
    final change = h.change;
    return Card(
      key: const Key('homeCreditScore'),
      color: due ? scheme.secondaryContainer : null,
      child: ListTile(
        leading: const Icon(Icons.speed),
        title: Text(latest == null ? 'Track your credit score' : 'Credit score'),
        subtitle: Text(
          due
              ? 'Add ${DateFormat('MMMM').format(today)}\'s score'
              : [
                  ScoreBand.of(latest!.score).label,
                  if (change != null) '${change >= 0 ? '+' : '−'}${change.abs()} since last',
                ].join(' · '),
        ),
        trailing: latest == null
            ? const Icon(Icons.chevron_right)
            : Text('${latest.score}', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        onTap: () => openCreditScoreScreen(context),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = Month.of(today).plus(-1);
    final r = MonthlyReview.of(report: data.report(today), cz: data.categorizer, month: last);
    if (r.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const Key('homeReview'),
      child: ListTile(
        onTap: () => openReportsScreen(context, month: last),
        leading: const Icon(Icons.insights_outlined),
        title: Text('Your ${DateFormat('MMMM').format(last.start)} review'),
        subtitle: Text(
          'Spent ${formatCents(r.spentCents, showCents: false)} · '
          '${r.leftCents >= 0 ? 'left over ${formatCents(r.leftCents, showCents: false)}' : 'over by ${formatCents(-r.leftCents, showCents: false)}'}',
          style: TextStyle(color: r.leftCents >= 0 ? null : scheme.negative),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

/// Where checking is headed this month, and a warning if it may run short.
class _CashFlowCard extends StatelessWidget {
  const _CashFlowCard({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final f = data.forecast(today);
    final short = f.firstShort;
    final low = f.lowest;
    final fg = short != null ? scheme.onErrorContainer : null;
    return Card(
      key: const Key('homeCashFlow'),
      color: short != null ? scheme.errorContainer : null,
      child: ListTile(
        onTap: () => openForecastScreen(context),
        leading: Icon(short != null ? Icons.warning_amber_rounded : Icons.show_chart, color: fg),
        title: Text(
          short != null
              ? 'Checking may go below \$0 on ${DateFormat('EEE, MMM d').format(short)}'
              : 'Checking in 30 days: ${formatCents(f.endCents, showCents: false)}',
          style: TextStyle(color: fg, fontWeight: short != null ? FontWeight.w600 : null),
        ),
        subtitle: Text(
          'Lowest ${formatCents(low.cents, showCents: false)} on ${DateFormat('MMM d').format(low.date)}',
          style: TextStyle(color: fg),
        ),
        trailing: Icon(Icons.chevron_right, color: fg),
      ),
    );
  }
}

/// Bills in the next week, and a way into the bills screen.
class _BillsCard extends StatelessWidget {
  const _BillsCard({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = DateTime(today.year, today.month, today.day);
    final plan = data.bills(t);
    final week = calendarItems(
      bills: plan,
      debts: null,
      from: t.subtract(const Duration(days: 3)),
      to: t.add(const Duration(days: 7)),
    ).where((i) => !i.paid).toList();
    final total = week.fold(0, (s, i) => s + i.cents);
    final increases = plan.increasesSince(t.subtract(const Duration(days: 30)));
    String when(DateTime d) {
      final days = d.difference(t).inDays;
      return days < 0
          ? 'expected ${DateFormat('MMM d').format(d)}'
          : days == 0
          ? 'today'
          : days == 1
          ? 'tomorrow'
          : DateFormat('EEE').format(d);
    }

    return Card(
      key: const Key('homeBills'),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openBillsScreen(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      week.isEmpty ? 'No bills this week' : 'Bills this week: ${formatCents(total, showCents: false)}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              for (final i in week.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('${i.name} · ${when(i.date)}', overflow: TextOverflow.ellipsis)),
                      Text('${i.estimate ? '~' : ''}${formatCents(i.cents)}'),
                    ],
                  ),
                ),
              if (week.length > 3) Text('and ${week.length - 3} more', style: theme.textTheme.bodySmall),
              for (final b in increases.take(2))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${b.name} went up ${formatCents(b.priceChange!.diffCents)}',
                    style: TextStyle(color: scheme.negative, fontWeight: FontWeight.w600),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                '${plan.active.length} recurring · ${formatCents(plan.monthlyCents, showCents: false)}/month',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// This month's debt payments and the payoff date.
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.data, required this.today, this.onTap});

  final FinanceData data;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = data.debtPlan(today);
    if (plan.isEmpty) return const SizedBox.shrink();
    final next = plan.rows.where((r) => !r.done && r.plannedCents > 0).firstOrNull;
    final free = plan.plan.debtFree;
    return Card(
      key: const Key('homePlan'),
      child: ListTile(
        onTap: onTap,
        leading: const Icon(Icons.trending_down),
        title: Text(
          plan.leftThisMonthCents == 0
              ? 'This month\'s debt payments are done'
              : 'Pay ${formatCents(plan.leftThisMonthCents, showCents: false)} toward debt this month',
        ),
        subtitle: Text(
          [
            if (next != null)
              'Next: ${next.account.name} ${formatCents(next.leftCents, showCents: false)}'
                  '${(next.payBy ?? next.due) == null ? '' : ' by ${DateFormat('MMM d').format((next.payBy ?? next.due)!)}'}',
            free == null
                ? 'Not on track to pay off yet'
                : 'Debt-free by ${DateFormat('MMMM y').format(free.start)} · ${monthsLeftText(Month.of(today).monthsUntil(free) + 1)}${Month.of(today).monthsUntil(free) > 0 ? ' to go' : ''}',
          ].join('\n'),
          style: TextStyle(color: free == null ? scheme.negative : null),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

/// Income and spending so far this month, and the next paycheck.
class _ThisMonth extends StatelessWidget {
  const _ThisMonth({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final report = data.report(today);
    final plan = data.income(today);
    final next = plan.nextPaycheck;
    final m = report.thisMonth;
    return Card(
      child: InkWell(
        key: const Key('homeThisMonth'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => openIncomeScreen(context, today: today),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${DateFormat('MMMM').format(m.start)} so far', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Income', style: theme.textTheme.bodySmall),
                        Money(
                          report.incomeIn(m),
                          showCents: false,
                          color: scheme.positive,
                          style: theme.textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Spent', style: theme.textTheme.bodySmall),
                        Money(report.spentIn(m), showCents: false, style: theme.textTheme.titleLarge),
                      ],
                    ),
                  ),
                ],
              ),
              if (next != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Next paycheck ${paydayLabel(next, today)}: about '
                  '${formatCents(next.typicalCents, showCents: false)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({super.key, required this.label, required this.cents, required this.color, this.onTap});

  final String label;
  final int cents;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  if (onTap != null) Icon(Icons.chevron_right, size: 18, color: theme.colorScheme.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Money(
                  cents,
                  showCents: false,
                  color: color,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DueTile extends StatelessWidget {
  const _DueTile({required this.item, required this.today});

  final DueItem item;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final days = daysUntil(item.date, today);
    final when = switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'in $days days',
    };
    final min = item.account.minPaymentCents;
    return ListTile(
      leading: Icon(accountIcon(item.account.type)),
      title: Text(item.account.displayName),
      subtitle: Text(
        'Due ${DateFormat.MMMd().format(item.date)} · $when',
        style: TextStyle(color: days <= 3 ? scheme.caution : null),
      ),
      trailing: min == null ? null : Money(min),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_balance_wallet_outlined, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Add your cards and loans', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Link your bank and card logins and Debt Ridder fills in balances, APRs and due dates. '
              'You can also type accounts in by hand.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            if (AppScope.of(context).bank != null) ...[
              FilledButton.icon(
                onPressed: () => linkBank(context),
                icon: const Icon(Icons.add_link),
                label: const Text('Link a bank'),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => openAccountEditor(context), child: const Text('Add one by hand')),
            ] else
              FilledButton.icon(
                onPressed: () => openAccountEditor(context),
                icon: const Icon(Icons.add),
                label: const Text('Add an account'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
