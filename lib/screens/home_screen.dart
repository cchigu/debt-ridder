import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/money.dart';
import '../logic/summary.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'account_editor.dart';

/// Where things stand: debt, cash, credit use and what's due next.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.today});

  /// For tests; the real date otherwise.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final accounts = data.accounts;
    final now = today ?? DateTime.now();
    final active = accounts?.where((a) => !a.archived).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Debt Ridder')),
      body: data.error != null && accounts == null
          ? _Message('Couldn\'t load your accounts.\n${data.error}')
          : active == null
              ? const Center(child: CircularProgressIndicator())
              : active.isEmpty
                  ? const _Empty()
                  : _Overview(summary: Summary.of(active, now), today: now),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.summary, required this.today});

  final Summary summary;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = summary;
    final utilization = s.utilization;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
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
                label: 'Cash minus debt',
                cents: s.netCents,
                color: s.netCents >= 0 ? scheme.positive : scheme.negative,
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
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.event_repeat),
            title: const Text('Minimum payments each month'),
            trailing: Money(s.minimumsCents, style: theme.textTheme.titleMedium),
          ),
        ),
        if (s.upcoming.isNotEmpty) ...[
          const SectionHeader('Coming up'),
          Card(
            child: Column(
              children: [
                for (final item in s.upcoming.take(6)) _DueTile(item: item, today: today),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.cents, required this.color});

  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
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
              'Start with balances, APRs and due dates. Linking your banks comes in the next update.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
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
  Widget build(BuildContext context) =>
      Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center)));
}
