import 'dart:async';

import 'package:flutter/material.dart';

import '../models/account.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';

Future<void> openRulesScreen(BuildContext context) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(data: data, child: const RulesScreen()),
    ),
  );
}

/// Opens the rule editor: for [rule], or a new rule (started from [from] if
/// given, e.g. "contains Starbucks").
Future<void> openRuleEditor(BuildContext context, {Rule? rule, Txn? from}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: rule == null,
      builder: (_) => AppScope(
        data: data,
        child: RuleEditor(rule: rule, from: from),
      ),
    ),
  );
}

/// The person's rules, tried top to bottom; the first that matches wins.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final rules = data.rules ?? const <Rule>[];
    final txns = data.transactions ?? const <Txn>[];
    final cz = data.categorizer;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Rules')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openRuleEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Add rule'),
      ),
      body: rules.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'Rules rename and sort transactions for you. For example: when the description contains '
                '"AMZN Mktp", call it Amazon and put it in Shopping.\n\n'
                'Tip: changing a transaction\'s category and choosing "Every time" makes a rule.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              header: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Tried top to bottom; the first match wins. Drag to reorder.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              itemCount: rules.length,
              onReorderItem: (from, to) {
                final list = [...rules];
                list.insert(to, list.removeAt(from));
                unawaited(data.repo.reorderRules(list));
              },
              itemBuilder: (context, i) {
                final r = rules[i];
                final count = txns.where(r.matches).length;
                final category = r.categoryId == null ? null : cz.category(r.categoryId!);
                return ListTile(
                  key: ValueKey(r.id),
                  onTap: () => openRuleEditor(context, rule: r),
                  leading: CategoryAvatar(category: category),
                  title: Text('${r.mode.label} "${r.pattern}"'),
                  subtitle: Text(
                    [
                      if (r.renameTo != null) 'Rename to ${r.renameTo}',
                      if (category != null) category.name,
                      if (r.accountId != null) 'only ${data.accountById(r.accountId!)?.displayName ?? 'one account'}',
                      '$count match${count == 1 ? '' : 'es'}',
                    ].join(' · '),
                  ),
                  trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                );
              },
            ),
    );
  }
}

class RuleEditor extends StatefulWidget {
  const RuleEditor({super.key, this.rule, this.from});

  final Rule? rule;
  final Txn? from;

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _pattern, _rename;
  late MatchMode _mode;
  String? _accountId;
  String? _categoryId;
  bool _showActionError = false;

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    final t = widget.from;
    final fromText = t == null
        ? ''
        : ((t.merchantName?.trim().isNotEmpty ?? false) ? t.merchantName!.trim() : t.name.trim());
    _pattern = TextEditingController(text: r?.pattern ?? fromText);
    _rename = TextEditingController(text: r?.renameTo ?? '');
    _mode = r?.mode ?? MatchMode.contains;
    _accountId = r?.accountId;
    _categoryId = r?.categoryId;
  }

  @override
  void dispose() {
    _pattern.dispose();
    _rename.dispose();
    super.dispose();
  }

  Rule _draft(int order) => Rule(
    id: widget.rule?.id ?? '',
    pattern: _pattern.text.trim(),
    mode: _mode,
    accountId: _accountId,
    renameTo: _rename.text.trim().isEmpty ? null : _rename.text.trim(),
    categoryId: _categoryId,
    order: order,
  );

  void _save() {
    final data = AppScope.of(context);
    final noAction = _rename.text.trim().isEmpty && _categoryId == null;
    setState(() => _showActionError = noAction);
    if (!_form.currentState!.validate() || noAction) return;
    final rules = data.rules ?? const <Rule>[];
    // New rules go first, so they beat older, broader ones.
    final order = widget.rule?.order ?? (rules.isEmpty ? 0 : rules.first.order - 1);
    final draft = _draft(order);
    final rule = Rule(
      id: widget.rule?.id ?? data.repo.newId(),
      pattern: draft.pattern,
      mode: draft.mode,
      accountId: draft.accountId,
      renameTo: draft.renameTo,
      categoryId: draft.categoryId,
      order: draft.order,
    );
    _write(data.repo.saveRule(rule));
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this rule?'),
        content: const Text('Transactions it sorted go back to their automatic category.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true && mounted) _write(AppScope.of(context).repo.deleteRule(widget.rule!.id));
  }

  void _write(Future<void> write) {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      write.catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final cz = data.categorizer;
    final theme = Theme.of(context);
    final accounts = (data.accounts ?? const <Account>[]).where((a) => a.isLinked && !a.archived).toList();
    final draft = _draft(0);
    final matches = draft.pattern.isEmpty
        ? const <Txn>[]
        : (data.transactions ?? const <Txn>[]).where(draft.matches).toList();
    final category = _categoryId == null ? null : cz.category(_categoryId!);
    const gap = SizedBox(height: 16);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.rule == null ? 'New rule' : 'Edit rule'),
        actions: [
          if (widget.rule != null)
            IconButton(tooltip: 'Delete', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          children: [
            Text('When the description', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<MatchMode>(
              segments: [for (final m in MatchMode.values) ButtonSegment(value: m, label: Text(m.label))],
              selected: {_mode},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _mode = v.first),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('rulePattern'),
              controller: _pattern,
              decoration: const InputDecoration(hintText: 'e.g. AMZN Mktp'),
              onChanged: (_) => setState(() {}),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter some text' : null,
            ),
            gap,
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: accounts.any((a) => a.id == _accountId) ? _accountId : null,
              decoration: const InputDecoration(labelText: 'On account'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Any account')),
                for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.displayName)),
              ],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            const SizedBox(height: 24),
            Text('Then', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('ruleRename'),
              controller: _rename,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Rename to (optional)', hintText: 'e.g. Amazon'),
              onChanged: (_) => setState(() => _showActionError = false),
            ),
            gap,
            InkWell(
              key: const Key('ruleCategory'),
              onTap: () async {
                final id = await pickCategory(context, selected: _categoryId);
                if (id != null) {
                  setState(() {
                    _categoryId = id;
                    _showActionError = false;
                  });
                }
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Put in category (optional)',
                  errorText: _showActionError ? 'Choose a category or a new name' : null,
                  suffixIcon: _categoryId == null
                      ? const Icon(Icons.arrow_drop_down)
                      : IconButton(
                          tooltip: 'Don\'t change category',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _categoryId = null),
                        ),
                ),
                child: Row(
                  children: [
                    if (category != null) ...[CategoryAvatar(category: category, radius: 12), const SizedBox(width: 8)],
                    Expanded(child: Text(category?.name ?? 'Don\'t change', overflow: TextOverflow.ellipsis)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              draft.pattern.isEmpty
                  ? 'Type some text to see which transactions match.'
                  : '${matches.length} transaction${matches.length == 1 ? '' : 's'} match',
              key: const Key('ruleMatchCount'),
              style: theme.textTheme.titleSmall,
            ),
            for (final t in matches.take(8))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(t.title),
                subtitle: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Money(-t.amountCents, signed: true),
              ),
            if (matches.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Transactions you changed by hand keep your choice.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
