import 'dart:async';

import 'package:flutter/material.dart';

import '../data/repository.dart';
import '../models/category.dart';
import '../widgets/common.dart';
import 'rules_screen.dart';

/// Spending and income categories, grouped. Budgets (Milestone 5) and
/// auto-categorizing (Milestone 3) build on these.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  bool _showHidden = false;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final categories = data.categories;
    final hiddenCount = categories?.where((c) => c.hidden).length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          if (hiddenCount > 0)
            TextButton(
              onPressed: () => setState(() => _showHidden = !_showHidden),
              child: Text(_showHidden ? 'Hide hidden' : 'Show hidden ($hiddenCount)'),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openCategoryEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Add category'),
      ),
      body: categories == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Card(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: ListTile(
                    key: const Key('openRules'),
                    leading: const Icon(Icons.rule),
                    title: const Text('Rules'),
                    subtitle: Text(
                      (data.rules?.isEmpty ?? true)
                          ? 'Rename and sort transactions automatically'
                          : '${data.rules!.length} rule${data.rules!.length == 1 ? '' : 's'}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openRulesScreen(context),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Card and loan payments, savings and transfers aren\'t counted as spending, so paying '
                    'a card doesn\'t count its purchases twice. Interest and fees are counted.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final group in CategoryGroup.values)
                  ...() {
                    final list = categories.where((c) => c.group == group && (_showHidden || !c.hidden)).toList();
                    if (list.isEmpty) return const <Widget>[];
                    return [SectionHeader(group.label), for (final c in list) CategoryTile(category: c)];
                  }(),
              ],
            ),
    );
  }
}

class CategoryTile extends StatelessWidget {
  const CategoryTile({super.key, required this.category});

  final Category category;

  @override
  Widget build(BuildContext context) {
    final c = category;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: () => openCategoryEditor(context, category: c),
      leading: CircleAvatar(
        backgroundColor: c.colorValue.withValues(alpha: c.hidden ? 0.08 : 0.18),
        foregroundColor: c.hidden ? scheme.outline : c.colorValue,
        child: Icon(c.iconData),
      ),
      title: Text(c.name, style: c.hidden ? TextStyle(color: scheme.outline) : null),
      subtitle: c.hidden ? const Text('Hidden') : null,
    );
  }
}

Future<void> openCategoryEditor(BuildContext context, {Category? category}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: category == null,
      builder: (_) => CategoryEditor(
        repo: data.repo,
        category: category,
        nextOrder: (data.categories ?? const []).fold<int>(0, (m, c) => c.order > m ? c.order : m) + 1,
      ),
    ),
  );
}

class CategoryEditor extends StatefulWidget {
  const CategoryEditor({super.key, required this.repo, this.category, this.nextOrder = 0});

  final FinanceRepository repo;

  /// Null when adding.
  final Category? category;

  /// Sort position for a new category: after the others.
  final int nextOrder;

  @override
  State<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<CategoryEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late CategoryGroup _group;
  late String _icon;
  late int _color;
  late bool _hidden;

  Category? get _existing => widget.category;

  @override
  void initState() {
    super.initState();
    final c = _existing;
    _name = TextEditingController(text: c?.name ?? '');
    _group = c?.group ?? CategoryGroup.lifestyle;
    _icon = c?.icon ?? 'label';
    _color = c?.color ?? categoryColors.first;
    _hidden = c?.hidden ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _write(Future<void> write) {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      write.catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final c = _existing;
    final saved = c == null
        ? Category(
            id: widget.repo.newId(),
            name: _name.text.trim(),
            group: _group,
            icon: _icon,
            color: _color,
            order: widget.nextOrder,
            hidden: _hidden,
          )
        : c.copyWith(name: _name.text.trim(), group: _group, icon: _icon, color: _color, hidden: _hidden);
    _write(widget.repo.saveCategory(saved));
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${_existing!.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _write(widget.repo.deleteCategory(_existing!.id));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = Color(_color);
    final existing = _existing;
    return Scaffold(
      appBar: AppBar(
        title: Text(existing == null ? 'Add category' : 'Edit category'),
        actions: [
          if (existing != null && !existing.builtIn)
            IconButton(tooltip: 'Delete', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: color.withValues(alpha: 0.18),
                  foregroundColor: color,
                  child: Icon(categoryIcons[_icon], size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    key: const Key('categoryName'),
                    controller: _name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<CategoryGroup>(
              initialValue: _group,
              decoration: const InputDecoration(labelText: 'Group'),
              items: [for (final g in CategoryGroup.values) DropdownMenuItem(value: g, child: Text(g.label))],
              onChanged: (g) => setState(() => _group = g ?? _group),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                _groupHelp(_group),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SectionHeader('Color'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final c in categoryColors)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = c),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(c),
                      child: c == _color ? const Icon(Icons.check, color: Colors.white, size: 20) : null,
                    ),
                  ),
              ],
            ),
            const SectionHeader('Icon'),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final e in categoryIcons.entries)
                  IconButton(
                    isSelected: e.key == _icon,
                    style: IconButton.styleFrom(
                      backgroundColor: e.key == _icon ? color.withValues(alpha: 0.18) : null,
                      foregroundColor: e.key == _icon ? color : scheme.onSurfaceVariant,
                    ),
                    onPressed: () => setState(() => _icon = e.key),
                    icon: Icon(e.value),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Hidden'),
              subtitle: Text(
                existing?.builtIn == true
                    ? 'Built-in categories can be hidden but not deleted.'
                    : 'Keep it, but leave it out of pickers.',
              ),
              value: _hidden,
              onChanged: (v) => setState(() => _hidden = v),
            ),
          ],
        ),
      ),
    );
  }
}

String _groupHelp(CategoryGroup g) => switch (g) {
  CategoryGroup.income => 'Money coming in.',
  CategoryGroup.essentials => 'Spending you can\'t easily skip.',
  CategoryGroup.lifestyle => 'Spending you choose.',
  CategoryGroup.debt => 'Payments toward cards and loans. Not counted as spending.',
  CategoryGroup.savings => 'Money set aside. Not counted as spending.',
  CategoryGroup.transfers => 'Moving money between your own accounts. Not counted, so nothing is counted twice.',
  CategoryGroup.other => 'Counted as spending.',
};
