import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/connection.dart';
import '../services/bank.dart';
import 'common.dart';

/// Plaid's free plan: this many bank logins, ever.
const plaidLoginLimit = 10;

/// Link a new bank or card: explain the limits, then open Plaid.
Future<void> linkBank(BuildContext context) => _runLink(context, null, newAccounts: false);

/// Sign in again (or pick newly opened accounts) on an existing connection.
/// Reuses the same Plaid Item, so it never uses up another slot.
Future<void> fixConnection(BuildContext context, Connection c) =>
    _runLink(context, c, newAccounts: c.newAccountsAvailable && !c.status.fixedBySignIn);

Future<void> _runLink(BuildContext context, Connection? existing, {required bool newAccounts}) async {
  final bank = AppScope.of(context).bank;
  if (bank == null) return toast(context, 'Bank linking isn\'t available.');
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
  );
  LinkSession session;
  try {
    session = await bank.prepare(itemId: existing?.id, newAccounts: newAccounts);
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text('Couldn\'t start linking: ${_message(e)}')));
    return;
  }
  navigator.pop();
  if (!context.mounted) return;

  if (existing == null) {
    final linked = [
      for (final c in AppScope.of(context).connections ?? const <Connection>[])
        if ((c.environment ?? 'sandbox') == session.environment) c.institutionName,
    ];
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => _BeforeLinkDialog(session: session, linked: linked),
    );
    if (go != true) return;
  }

  var outcome = await session.open();
  if (outcome case final LinkDuplicate dup when context.mounted) {
    final anyway = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${dup.institutionName} is already linked'),
        content: Text(
          'Nothing was saved and no slot was used. Every account you have at this bank already comes in through '
          'the first link; to add a new account there, open it in Accounts and choose "Add new accounts".\n\n'
          'Only link it again if this is a different login (another username), for example a joint or '
          'business login. That uses 1 of your ${plaidLoginLimit - session.loginsUsed} remaining slots.',
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(d, false), child: const Text('Don\'t link')),
          TextButton(
            key: const Key('linkAnyway'),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('It\'s a different login'),
          ),
        ],
      ),
    );
    outcome = anyway == true ? await dup.linkAnyway() : const LinkCancelled();
  }
  final text = switch (outcome) {
    LinkLinked(:final institutionName) =>
      existing == null
          ? 'Linked $institutionName. Accounts appear now; purchase history can take a minute.'
          : '$institutionName is fixed.',
    LinkCancelled() => null,
    LinkFailed(:final message) => 'Plaid: $message',
    LinkDuplicate(:final institutionName) => '$institutionName is already linked.',
  };
  if (text != null) messenger.showSnackBar(SnackBar(content: Text(text)));
}

class _BeforeLinkDialog extends StatelessWidget {
  const _BeforeLinkDialog({required this.session, this.linked = const []});

  final LinkSession session;

  /// Banks already linked in this environment.
  final List<String> linked;

  @override
  Widget build(BuildContext context) {
    final sandbox = session.environment != 'production';
    final left = plaidLoginLimit - session.loginsUsed;
    return AlertDialog(
      title: Text(sandbox ? 'Link a test bank' : 'Link a bank or card'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sandbox) ...[
            const Text('Debt Ridder is in test mode: Plaid shows fake banks with fake money.'),
            const SizedBox(height: 12),
            const Text('Pick any bank (for example First Platypus Bank), then sign in with:'),
            const SizedBox(height: 8),
            const SelectableText(
              'Username: user_good\nPassword: pass_good',
              style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text('If it asks for a code, use 1234.'),
          ] else ...[
            Text(
              'You\'ve linked ${session.loginsUsed} of $plaidLoginLimit bank logins. '
              'Unlinking one later does not free it up, so link each bank only once.',
            ),
            if (linked.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Already linked: ${linked.join(', ')}.', key: const Key('alreadyLinked')),
            ],
            const SizedBox(height: 12),
            const Text(
              'One login covers every card and account you have at that bank. '
              'Debt Ridder only reads your data; it can\'t move money.',
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: !sandbox && left <= 0 ? null : () => Navigator.pop(context, true),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

/// Actions for one connection: refresh, fix, unlink.
Future<void> showConnectionSheet(BuildContext context, Connection c) {
  final data = AppScope.of(context);
  final bank = data.bank;
  final accounts = (data.accounts ?? const []).where((a) => a.itemId == c.id).toList();
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              title: Text(c.institutionName, style: theme.textTheme.titleLarge),
              subtitle: Text(
                [
                  c.status.label,
                  if (c.lastSyncedAt != null) 'updated ${_ago(c.lastSyncedAt!)}',
                  if (c.isSandbox) 'test bank',
                ].join(' · '),
              ),
            ),
            if (c.errorMessage != null && c.status != ConnectionStatus.ok)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(c.errorMessage!, style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (accounts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Accounts: ${accounts.map((a) => a.displayName).join(', ')}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            if (c.status.fixedBySignIn || c.newAccountsAvailable)
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text(c.status.fixedBySignIn ? 'Sign in again' : 'Add new accounts'),
                subtitle: const Text('Uses the same connection; no extra slot.'),
                onTap: () {
                  Navigator.pop(sheet);
                  fixConnection(context, c);
                },
              ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Refresh now'),
              enabled: bank != null,
              onTap: () async {
                Navigator.pop(sheet);
                await _guard(context, 'Refreshing ${c.institutionName}…', () => bank!.refresh(itemId: c.id));
              },
            ),
            ListTile(
              leading: Icon(Icons.link_off, color: theme.colorScheme.error),
              title: Text('Unlink', style: TextStyle(color: theme.colorScheme.error)),
              subtitle: const Text('Removes its accounts and activity from Debt Ridder.'),
              enabled: bank != null,
              onTap: () async {
                Navigator.pop(sheet);
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: Text('Unlink ${c.institutionName}?'),
                    content: Text(
                      'Its accounts and activity are deleted from Debt Ridder. '
                      '${c.isSandbox ? '' : 'On Plaid\'s free plan this does NOT free up one of your $plaidLoginLimit logins. '}'
                      'Your actual bank account isn\'t touched.',
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Unlink')),
                    ],
                  ),
                );
                if (yes == true && context.mounted) {
                  await _guard(context, 'Unlinking ${c.institutionName}…', () => bank!.remove(c.id));
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Runs a server call with a message, and reports failure.
Future<void> _guard(BuildContext context, String busy, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(content: Text(busy), duration: const Duration(seconds: 30)));
  try {
    await action();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Done.')));
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Didn\'t work: ${_message(e)}')));
  }
}

String _message(Object e) => e is FirebaseFunctionsException ? (e.message ?? e.code) : '$e';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return DateFormat.MMMd().format(t);
}

/// A row for a connection in the Accounts list.
class ConnectionTile extends StatelessWidget {
  const ConnectionTile({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    final c = connection;
    final scheme = Theme.of(context).colorScheme;
    final warn = c.needsAttention;
    return ListTile(
      onTap: () => showConnectionSheet(context, c),
      leading: CircleAvatar(
        backgroundColor: warn ? scheme.errorContainer : scheme.primaryContainer,
        foregroundColor: warn ? scheme.onErrorContainer : scheme.onPrimaryContainer,
        child: Icon(warn ? Icons.sync_problem : Icons.account_balance),
      ),
      title: Text(c.institutionName),
      subtitle: Text(
        [
          if (c.newAccountsAvailable && !c.status.fixedBySignIn) 'New accounts available' else c.status.label,
          if (c.status == ConnectionStatus.ok && c.historyLoading) 'loading history',
          if (c.lastSyncedAt != null && c.status == ConnectionStatus.ok) 'updated ${_ago(c.lastSyncedAt!)}',
          if (c.isSandbox) 'test bank',
        ].join(' · '),
      ),
      trailing: !warn
          ? const Icon(Icons.chevron_right)
          : c.status.fixedBySignIn || c.newAccountsAvailable
          ? FilledButton.tonal(
              onPressed: () => fixConnection(context, c),
              child: Text(c.status.fixedBySignIn ? 'Fix' : 'Add'),
            )
          : FilledButton.tonal(
              onPressed: AppScope.of(context).bank == null
                  ? null
                  : () => _guard(context, 'Retrying…', () => AppScope.of(context).bank!.refresh(itemId: c.id)),
              child: const Text('Retry'),
            ),
    );
  }
}
