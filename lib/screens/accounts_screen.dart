import 'package:flutter/material.dart';

import '../logic/money.dart';
import '../models/account.dart';
import '../theme.dart';
import '../widgets/bank_actions.dart';
import '../widgets/common.dart';
import 'account_editor.dart';
import 'net_worth_screen.dart';

/// Every card, loan and bank account, grouped, with a total per group.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final accounts = data.accounts;
    final connections = data.connections ?? const [];
    final archived = accounts?.where((a) => a.archived).toList() ?? const [];
    final bank = data.bank;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            key: const Key('openNetWorth'),
            tooltip: 'Net worth',
            onPressed: () => openNetWorthScreen(context),
            icon: const Icon(Icons.trending_up),
          ),
          IconButton(
            tooltip: 'Add an account by hand',
            onPressed: () => openAccountEditor(context),
            icon: const Icon(Icons.edit_note),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: bank == null ? () => openAccountEditor(context) : () => linkBank(context),
        icon: Icon(bank == null ? Icons.add : Icons.add_link),
        label: Text(bank == null ? 'Add account' : 'Link a bank'),
      ),
      body: accounts == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                if (bank == null || connections.isEmpty) return;
                try {
                  await bank.refresh();
                } catch (e) {
                  if (context.mounted) toast(context, 'Couldn\'t refresh: $e');
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  if (connections.isNotEmpty) ...[
                    const SectionHeader('Linked banks'),
                    for (final c in connections) ConnectionTile(connection: c),
                  ],
                  for (final kind in AccountKind.values)
                    ..._section(context, kind, accounts.where((a) => !a.archived && a.kind == kind).toList()),
                  if (accounts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        bank == null
                            ? 'No accounts yet. Tap Add account to type in a card, loan or bank account.'
                            : 'No accounts yet. Tap Link a bank to bring in your cards, loans and bank accounts '
                                  'automatically, or the pencil at the top to type one in.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (archived.isNotEmpty) ...[
                    SectionHeader(
                      'Archived (${archived.length})',
                      trailing: TextButton(
                        onPressed: () => setState(() => _showArchived = !_showArchived),
                        child: Text(_showArchived ? 'Hide' : 'Show'),
                      ),
                    ),
                    if (_showArchived)
                      for (final a in archived) AccountTile(account: a),
                  ],
                ],
              ),
            ),
    );
  }

  List<Widget> _section(BuildContext context, AccountKind kind, List<Account> list) {
    if (list.isEmpty) return const [];
    final total = list.fold<int>(0, (sum, a) => sum + a.balanceCents);
    final scheme = Theme.of(context).colorScheme;
    return [
      SectionHeader(
        kind.label,
        trailing: Money(
          total,
          style: Theme.of(context).textTheme.titleSmall,
          color: kind == AccountKind.cash || kind == AccountKind.asset ? scheme.positive : scheme.negative,
        ),
      ),
      for (final a in list) AccountTile(account: a),
    ];
  }
}

class AccountTile extends StatelessWidget {
  const AccountTile({super.key, required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final a = account;
    final details = <String>[
      if (a.isLinked) 'Linked',
      if (a.institution.isNotEmpty) a.institution,
      if (a.isDebt && a.apr != null) '${formatApr(a.apr!)} APR',
      if (a.isCard && a.promoActive(DateTime.now())) '${formatApr(a.promoApr!)} promo',
      if (a.isDebt && a.dueDay != null) 'due on the ${ordinal(a.dueDay!)}',
    ];
    final u = a.utilization;
    return ListTile(
      onTap: () => openAccountEditor(context, account: a),
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: Icon(accountIcon(a.type)),
      ),
      title: Text(a.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(details.isEmpty ? a.type.label : details.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (u != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: UtilizationBar(u)),
                const SizedBox(width: 8),
                Text(percent(u), style: theme.textTheme.labelSmall),
              ],
            ),
          ],
        ],
      ),
      trailing: Money(
        a.balanceCents,
        style: theme.textTheme.titleMedium,
        color: a.isDebt
            ? (a.balanceCents > 0 ? scheme.negative : scheme.positive)
            : (a.balanceCents < 0 ? scheme.negative : null),
      ),
    );
  }
}

/// 1 → 1st, 22 → 22nd, 13 → 13th.
String ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}
