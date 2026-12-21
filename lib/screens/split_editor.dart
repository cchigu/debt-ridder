import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/money.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';
import '../theme.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';

/// Opens the editor that splits [txn] across categories, e.g. one Target
/// trip into Groceries and Shopping.
Future<void> openSplitEditor(BuildContext context, Txn txn) {
  final data = AppScope.of(context);
  final ct = data.categorizer.of(txn);
  return Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AppScope(
        data: data,
        child: SplitEditor(txn: txn, initial: ct.splits, edit: ct.edit),
      ),
    ),
  );
}

class SplitEditor extends StatefulWidget {
  const SplitEditor({super.key, required this.txn, required this.initial, this.edit});

  final Txn txn;

  /// The current parts (one, if not split yet).
  final List<TxnSplit> initial;
  final TxnEdit? edit;

  @override
  State<SplitEditor> createState() => _SplitEditorState();
}

class _Part {
  _Part(this.categoryId, int cents) : amount = TextEditingController(text: cents == 0 ? '' : centsToInput(cents));
  String categoryId;
  final TextEditingController amount;
}

class _SplitEditorState extends State<SplitEditor> {
  late final List<_Part> _parts;

  /// The whole amount, always positive here; the sign is put back on save.
  int get _total => widget.txn.amountCents.abs();
  int get _sign => widget.txn.amountCents < 0 ? -1 : 1;

  @override
  void initState() {
    super.initState();
    _parts = [for (final s in widget.initial) _Part(s.categoryId, s.amountCents.abs())];
    if (_parts.length == 1) _parts.add(_Part('uncategorized', 0));
  }

  @override
  void dispose() {
    for (final p in _parts) {
      p.amount.dispose();
    }
    super.dispose();
  }

  int? _cents(_Part p) => parseCents(p.amount.text);

  int get _assigned => _parts.fold(0, (sum, p) => sum + (_cents(p) ?? 0));

  bool get _valid => _parts.length >= 2 && _parts.every((p) => (_cents(p) ?? 0) > 0) && _assigned == _total;

  void _save() {
    final base = widget.edit ?? TxnEdit(txnId: widget.txn.id);
    final edit = base.copyWith(
      splits: [for (final p in _parts) TxnSplit(p.categoryId, _sign * _cents(p)!)],
      clearCategory: true,
    );
    _write(edit);
  }

  void _unsplit() => _write((widget.edit ?? TxnEdit(txnId: widget.txn.id)).copyWith(splits: const []));

  void _write(TxnEdit edit) {
    final repo = AppScope.of(context).repo;
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      repo.saveEdit(edit).catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cz = AppScope.of(context).categorizer;
    final left = _total - _assigned;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Split'),
        actions: [TextButton(onPressed: _valid ? _save : null, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          Text(cz.of(widget.txn).title, style: theme.textTheme.titleMedium),
          Money(_total, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          for (final (i, p) in _parts.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: InkWell(
                      onTap: () async {
                        final id = await pickCategory(context, selected: p.categoryId);
                        if (id != null) setState(() => p.categoryId = id);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'Category'),
                        child: Row(
                          children: [
                            CategoryAvatar(category: cz.category(p.categoryId), radius: 12),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                cz.category(p.categoryId)?.name ?? 'Uncategorized',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: Key('splitAmount$i'),
                      controller: p.amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Amount', prefixText: r'$ '),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: _parts.length <= 2
                        ? null
                        : () => setState(() {
                            _parts.removeAt(i).amount.dispose();
                          }),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _parts.add(_Part('uncategorized', left > 0 ? left : 0))),
                icon: const Icon(Icons.add),
                label: const Text('Add part'),
              ),
              const Spacer(),
              Text(
                left == 0
                    ? 'All assigned'
                    : (left > 0 ? '${formatCents(left)} left' : '${formatCents(-left)} too much'),
                key: const Key('splitLeft'),
                style: TextStyle(color: left == 0 ? scheme.positive : scheme.negative, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (widget.edit?.isSplit ?? false) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(onPressed: _unsplit, icon: const Icon(Icons.merge), label: const Text('Don\'t split')),
          ],
        ],
      ),
    );
  }
}
