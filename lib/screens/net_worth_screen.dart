import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/money.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'account_editor.dart';

Future<void> openNetWorthScreen(BuildContext context) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(data: data, child: const NetWorthScreen()),
    ),
  );
}

/// What's owned minus what's owed, and how it has moved month by month.
class NetWorthScreen extends StatefulWidget {
  const NetWorthScreen({super.key, this.today});

  /// For tests; the real date otherwise.
  final DateTime? today;

  @override
  State<NetWorthScreen> createState() => _NetWorthScreenState();
}

class _NetWorthScreenState extends State<NetWorthScreen> {
  int _months = 12;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = widget.today ?? DateTime.now();
    if (data.accounts == null || data.transactions == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Net worth')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final all = data.netWorth(now);
    final h = all.last(_months);
    final s = all.now.snapshot;
    final month = all.changeSince(1);
    final year = all.changeSince(12);
    Color signColor(int c) => c >= 0 ? scheme.positive : scheme.negative;
    String change(int c) => '${c >= 0 ? '+' : ''}${formatCents(c, showCents: false)}';

    Widget line(String label, int cents, {Color? color, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: bold ? theme.textTheme.titleSmall : null)),
          Money(cents, showCents: false, color: color, style: bold ? theme.textTheme.titleSmall : null),
        ],
      ),
    );

    final rows = h.points.reversed.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Net worth')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            key: const Key('netWorthNow'),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Net worth', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Money(
                    s.netCents,
                    showCents: false,
                    style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w600),
                    color: signColor(s.netCents),
                  ),
                  const SizedBox(height: 6),
                  if (month != null)
                    Text(
                      '${change(month)} since last month',
                      style: TextStyle(color: signColor(month), fontWeight: FontWeight.w600),
                    ),
                  if (year != null) Text('${change(year)} over 12 months', style: TextStyle(color: signColor(year))),
                  const SizedBox(height: 4),
                  Text(
                    'What you have minus what you owe.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 6, label: Text('6 months', key: Key('range6'))),
                ButtonSegment(value: 12, label: Text('1 year', key: Key('range12'))),
                ButtonSegment(value: 24, label: Text('2 years', key: Key('range24'))),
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
                  NetWorthBars(points: h.points),
                  if (h.anyEstimated) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Paler bars are estimates: today\'s balances with the transactions since then undone. '
                      'From now on the app saves each month\'s real numbers.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            key: const Key('netWorthBreakdown'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  line('You have', s.ownedCents, bold: true),
                  line('Cash', s.cashCents),
                  if (s.assetCents != 0) line('Investments & property', s.assetCents),
                  const Divider(),
                  line('You owe', s.owedCents, bold: true, color: s.owedCents > 0 ? scheme.negative : null),
                  line('Credit cards', s.cardCents),
                  line('Loans', s.loanCents),
                  if (s.assetCents == 0) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const Key('addAsset'),
                        onPressed: () => openAccountEditor(context),
                        icon: const Icon(Icons.add),
                        label: const Text('Add a 401(k), home or car'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SectionHeader('By month'),
          Card(
            child: Column(
              children: [
                for (final (i, p) in rows.indexed)
                  ListTile(
                    key: Key('month_${p.month}'),
                    dense: true,
                    title: Text(DateFormat('MMMM y').format(p.month.start)),
                    subtitle: Text(
                      [
                        if (i == 0) 'Now',
                        if (p.estimated) 'Estimated',
                        'Have ${formatCents(p.snapshot.ownedCents, showCents: false)} · '
                            'owe ${formatCents(p.snapshot.owedCents, showCents: false)}',
                      ].join(' · '),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Money(p.netCents, showCents: false, style: theme.textTheme.titleSmall),
                        if (i + 1 < rows.length)
                          Text(
                            change(p.netCents - rows[i + 1].netCents),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: signColor(p.netCents - rows[i + 1].netCents),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
