import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/categorize.dart';
import '../models/category.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
import '../theme.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'rules_screen.dart';
import 'split_editor.dart';

/// Opens the details of a transaction, where its name and category can be
/// changed and it can be split.
Future<void> showTxnSheet(BuildContext context, Txn txn) {
  // Sheets are routes of their own, outside the screen's AppScope.
  final data = AppScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => AppScope(
      data: data,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => TxnSheet(txnId: txn.id, fallback: txn, scroll: scroll),
      ),
    ),
  );
}

class TxnSheet extends StatelessWidget {
  const TxnSheet({super.key, required this.txnId, required this.fallback, this.scroll});

  final String txnId;

  /// Shown if the transaction disappears while open (pending → posted).
  final Txn fallback;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final t = (data.transactions ?? const <Txn>[]).where((x) => x.id == txnId).firstOrNull ?? fallback;
    final cz = data.categorizer;
    final ct = cz.of(t);
    final account = data.accountById(t.accountId);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget info(String label, String value) => ListTile(
      dense: true,
      title: Text(label, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      subtitle: Text(value, style: theme.textTheme.bodyLarge),
    );

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const SizedBox(height: 4),
        Center(
          child: TxnLogo(txn: t, category: cz.category(ct.categoryId)),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(ct.title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
              ),
              IconButton(
                tooltip: 'Rename',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => _rename(context, ct),
              ),
            ],
          ),
        ),
        Center(
          child: Money(
            -t.amountCents,
            signed: true,
            style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
            color: t.isOutflow ? null : scheme.positive,
          ),
        ),
        if (t.pending)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Pending: the amount can still change', style: TextStyle(color: scheme.caution)),
            ),
          ),
        const SizedBox(height: 8),
        if (ct.isSplit) ...[
          SectionHeader(
            'Split',
            trailing: TextButton(onPressed: () => openSplitEditor(context, t), child: const Text('Edit')),
          ),
          for (final s in ct.splits)
            ListTile(
              leading: CategoryAvatar(category: cz.category(s.categoryId)),
              title: Text(cz.category(s.categoryId)?.name ?? 'Uncategorized'),
              trailing: Money(-s.amountCents, signed: true),
            ),
        ] else
          ListTile(
            key: const Key('categoryRow'),
            leading: CategoryAvatar(category: cz.category(ct.categoryId)),
            title: Text(cz.category(ct.categoryId)?.name ?? 'Uncategorized'),
            subtitle: Text(_sourceText(ct)),
            trailing: const Text('Change'),
            onTap: () => _changeCategory(context, ct),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              if (!ct.isSplit)
                ActionChip(
                  avatar: const Icon(Icons.call_split, size: 18),
                  label: const Text('Split'),
                  onPressed: () => openSplitEditor(context, t),
                ),
              ActionChip(
                avatar: const Icon(Icons.rule, size: 18),
                label: Text(ct.rule == null ? 'Make a rule' : 'Edit rule'),
                onPressed: () => openRuleEditor(context, rule: ct.rule, from: ct.rule == null ? t : null),
              ),
              if (ct.edit != null)
                ActionChip(
                  avatar: const Icon(Icons.undo, size: 18),
                  label: const Text('Undo my changes'),
                  onPressed: () => _save(context, TxnEdit(txnId: ct.edit!.txnId)),
                ),
            ],
          ),
        ),
        const Divider(height: 24),
        info('Date', DateFormat.yMMMEd().format(t.date)),
        if (account != null) info('Account', '${account.displayName} · ${account.institution}'),
        if (t.categoryLabel != null)
          info(
            'Bank\'s category',
            [t.categoryLabel!, if (t.pfcDetailed != null) _detailLabel(t.pfcPrimary, t.pfcDetailed!)].join(' › '),
          ),
        info('Description from the bank', t.name),
      ],
    );
  }

  String _sourceText(CategorizedTxn ct) => switch (ct.source) {
    CategorySource.manual => 'Chosen by you',
    CategorySource.rule => 'From your rule: ${ct.rule!.mode.label} "${ct.rule!.pattern}"',
    CategorySource.automatic => 'Automatic, from the bank\'s category',
  };

  /// The edit for this transaction: the existing one (which may be keyed by
  /// its pending id), or a new one.
  TxnEdit _edit(CategorizedTxn ct) => ct.edit ?? TxnEdit(txnId: ct.txn.id);

  void _save(BuildContext context, TxnEdit edit) {
    final repo = AppScope.of(context).repo;
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      repo.saveEdit(edit).catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
  }

  Future<void> _changeCategory(BuildContext context, CategorizedTxn ct) async {
    final data = AppScope.of(context);
    final picked = await pickCategory(context, selected: ct.categoryId);
    if (picked == null || picked == ct.categoryId || !context.mounted) return;
    final name = data.categorizer.category(picked)?.name ?? 'that category';
    final pattern = ct.txn.merchantName?.trim().isNotEmpty == true ? ct.txn.merchantName!.trim() : ct.txn.name.trim();

    final every = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Put in $name'),
        content: Text('Just this transaction, or every transaction from "$pattern"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Just this one')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Every time')),
        ],
      ),
    );
    if (every == null || !context.mounted) return;
    if (every) {
      final rules = data.rules ?? const <Rule>[];
      final existing = rules.where((r) => r.pattern.toLowerCase() == pattern.toLowerCase()).firstOrNull;
      final rule = Rule(
        id: existing?.id ?? data.repo.newId(),
        pattern: pattern,
        mode: existing?.mode ?? MatchMode.contains,
        accountId: existing?.accountId,
        renameTo: existing?.renameTo,
        categoryId: picked,
        // New rules go first, so they beat older, broader ones.
        order: existing?.order ?? (rules.isEmpty ? 0 : rules.first.order - 1),
      );
      unawaited(data.repo.saveRule(rule));
      // A hand-picked category would hide the rule for this one.
      if (ct.edit?.categoryId != null) _save(context, _edit(ct).copyWith(clearCategory: true));
    } else {
      _save(context, _edit(ct).copyWith(categoryId: picked));
    }
  }

  Future<void> _rename(BuildContext context, CategorizedTxn ct) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => FieldsDialog(
        initial: [ct.title],
        builder: (d, f) => AlertDialog(
          title: const Text('Rename'),
          content: TextField(
            key: const Key('renameField'),
            controller: f[0],
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(helperText: 'The bank calls it "${ct.txn.name}"'),
          ),
          actions: [
            if (ct.edit?.rename != null)
              TextButton(onPressed: () => Navigator.pop(d, ''), child: const Text('Use bank\'s name')),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, f[0].text.trim()), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (name == null || !context.mounted) return;
    _save(context, name.isEmpty ? _edit(ct).copyWith(clearRename: true) : _edit(ct).copyWith(rename: name));
  }
}

/// FOOD_AND_DRINK_COFFEE under FOOD_AND_DRINK → "Coffee".
String _detailLabel(String? primary, String detailed) {
  final rest = primary != null && detailed.startsWith('${primary}_')
      ? detailed.substring(primary.length + 1)
      : detailed;
  return prettyCategory(rest);
}

/// The merchant's logo when Plaid has one, else the category's icon.
class TxnLogo extends StatelessWidget {
  const TxnLogo({super.key, required this.txn, this.category});

  final Txn txn;
  final Category? category;

  @override
  Widget build(BuildContext context) {
    final fallback = CategoryAvatar(category: category);
    final logo = txn.logoUrl;
    if (logo == null) return fallback;
    return CircleAvatar(
      backgroundColor: Colors.white,
      child: ClipOval(
        child: Image.network(logo, width: 40, height: 40, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
