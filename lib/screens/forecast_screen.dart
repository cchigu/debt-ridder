import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/forecast.dart';
import '../logic/money.dart';
import '../logic/reminders.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

Future<void> openForecastScreen(BuildContext context) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(data: data, child: const ForecastScreen()),
    ),
  );
}

String _day(DateTime d) => DateFormat('EEE, MMM d').format(d);

/// Where checking is headed over the next 30, 60 or 90 days.
class ForecastScreen extends StatefulWidget {
  const ForecastScreen({super.key, this.today});

  /// For tests; the real date otherwise.
  final DateTime? today;

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = widget.today ?? DateTime.now();
    final loading = data.accounts == null || data.transactions == null;
    final f = loading ? null : data.forecast(now, days: _days);
    return Scaffold(
      appBar: AppBar(title: const Text('Cash flow')),
      body: f == null
          ? const Center(child: CircularProgressIndicator())
          : f.checkingCount == 0
          ? const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'Add or link a checking account to see where your balance is headed.',
                textAlign: TextAlign.center,
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Center(
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 30, label: Text('30 days', key: Key('days30'))),
                      ButtonSegment(value: 60, label: Text('60 days', key: Key('days60'))),
                      ButtonSegment(value: 90, label: Text('90 days', key: Key('days90'))),
                    ],
                    selected: {_days},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => _days = s.first),
                  ),
                ),
                const SizedBox(height: 12),
                _Headline(f: f),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
                    child: BalanceChart(balances: f.balances, start: f.today),
                  ),
                ),
                const SizedBox(height: 12),
                _Totals(f: f),
                const SectionHeader('Coming up'),
                if (f.events.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text('No paychecks, bills or payments expected.'),
                  )
                else
                  Card(
                    child: Column(
                      children: [for (final (i, e) in f.events.indexed) _EventTile(key: Key('event_$i'), e: e, f: f)],
                    ),
                  ),
                const SizedBox(height: 12),
                _HowItWorks(f: f),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    key: const Key('overdraftAlerts'),
                    title: const Text('Warn me before checking runs short'),
                    subtitle: Text(
                      'A notification at 9 AM when the forecast goes below \$0 within $overdraftNoticeDays days',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    value: data.prefs.overdraftAlerts,
                    onChanged: (v) async {
                      final messenger = ScaffoldMessenger.of(context);
                      if (!await data.setOverdraftAlerts(v)) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Notifications are off for Debt Ridder. Turn them on in the phone\'s Settings.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({required this.f});

  final CashForecast f;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final short = f.firstShort;
    final low = f.lowest;
    if (short != null) {
      final on = scheme.onErrorContainer;
      return Card(
        key: const Key('forecastHeadline'),
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: on),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Checking may go below \$0 on ${_day(short)}',
                      style: theme.textTheme.titleMedium?.copyWith(color: on, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Lowest: ${formatCents(low.cents, showCents: false)} on ${_day(low.date)}. Move money into '
                      'checking, or pay a bill later if you can, to avoid an overdraft fee.',
                      style: TextStyle(color: on),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: const Key('forecastHeadline'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Lowest in the next ${f.days} days', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Money(
              low.cents,
              showCents: false,
              style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
              color: scheme.positive,
            ),
            Text(
              low.date == f.today ? 'Today' : 'On ${_day(low.date)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.f});

  final CashForecast f;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    int count(FlowKind k) => f.events.where((e) => e.kind == k).length;
    Widget line(String label, int cents, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: bold ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium)),
          Money(
            cents,
            showCents: false,
            signed: !bold,
            style: bold ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium,
            color: bold && cents < 0 ? scheme.negative : null,
          ),
        ],
      ),
    );
    final perDay = formatCents(f.dailySpendCents, showCents: false);
    return Card(
      key: const Key('forecastTotals'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            line(
              f.checkingCount > 1 ? 'In checking now (${f.checkingCount} accounts)' : 'In checking now',
              f.startCents,
              bold: true,
            ),
            if (f.incomeCents != 0) line('Paychecks (${count(FlowKind.income)})', f.incomeCents),
            if (f.billsCents != 0) line('Bills & subscriptions (${count(FlowKind.bill)})', f.billsCents),
            if (f.debtCents != 0) line('Card & loan payments (${count(FlowKind.debt)})', f.debtCents),
            if (f.dailySpendCents > 0) line('Everyday spending (about $perDay/day)', f.spendingCents),
            const Divider(),
            line('In ${f.days} days', f.endCents, bold: true),
          ],
        ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({super.key, required this.e, required this.f});

  final FlowEvent e;
  final CashForecast f;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final after = f.balanceOn(e.date);
    final icon = switch (e.kind) {
      FlowKind.income => Icons.payments_outlined,
      FlowKind.bill => Icons.receipt_long_outlined,
      FlowKind.debt => Icons.credit_card,
    };
    return ListTile(
      dense: true,
      leading: Icon(icon, color: e.cents > 0 ? scheme.positive : scheme.onSurfaceVariant),
      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(_day(e.date)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${e.estimate ? '~' : ''}${e.cents > 0 ? '+' : ''}${formatCents(e.cents)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: e.cents > 0 ? scheme.positive : null,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            'end of day ${formatCents(after, showCents: false)}',
            style: theme.textTheme.bodySmall?.copyWith(color: after < 0 ? scheme.negative : scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.f});

  final CashForecast f;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How it\'s worked out: today\'s checking balance (pending charges taken off), plus paychecks on their '
            'schedule, minus bills charged to checking, the card and loan payments in your Plan, and everyday '
            'spending at your average from the last ${f.spendingDays == 0 ? spendingWindowDays : f.spendingDays} days.',
            style: style,
          ),
          if (f.spendingDays == 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'There isn\'t enough checking history yet to estimate everyday spending, so it\'s left out.',
                style: style,
              ),
            ),
          if (f.notCounted.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Not counted, because it has no steady schedule: ${f.notCounted.join(', ')}.', style: style),
            ),
        ],
      ),
    );
  }
}
