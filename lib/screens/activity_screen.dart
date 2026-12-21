import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/activity_filter.dart';
import '../logic/categorize.dart';
import '../logic/money.dart';
import '../models/account.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../theme.dart';
import '../widgets/bank_actions.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'txn_sheet.dart';

/// Every purchase, payment and deposit from every linked account, in one
/// feed, with search and filters.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, this.today});

  /// For tests; the real date otherwise.
  final DateTime? today;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  ActivityFilter _filter = const ActivityFilter();
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(ActivityFilter f) => setState(() => _filter = f);

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final all = data.transactions;
    final accounts = {for (final a in data.accounts ?? const <Account>[]) a.id: a};
    String accountName(String id) => accounts[id]?.displayName ?? '';
    final today = widget.today ?? DateTime.now();
    final shown = all == null ? null : _filter.apply(all, today, accountName: accountName, cz: data.categorizer);
    final linkedAccounts = accounts.values.where((a) => a.isLinked).toList();

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                key: const Key('search'),
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search merchant, category, amount',
                  border: InputBorder.none,
                ),
                onChanged: (q) => _set(_filter.copyWith(query: q)),
              )
            : const Text('Activity'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _search.clear();
                _filter = _filter.copyWith(query: '');
              }
            }),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                _MenuChip<Period>(
                  label: _filter.period.label,
                  values: Period.values,
                  labelOf: (p) => p.label,
                  selected: _filter.period,
                  onSelected: (p) => _set(_filter.copyWith(period: p)),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                  label: Text(_accountsLabel(accounts)),
                  onPressed: linkedAccounts.isEmpty ? null : () => _pickAccounts(context, linkedAccounts),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.category_outlined, size: 18),
                  label: Text(_categoriesLabel(data.categorizer)),
                  onPressed: () => _pickCategories(context, data.categories ?? const []),
                ),
                const SizedBox(width: 8),
                _MenuChip<MoneyFlow>(
                  label: _filter.flow.label,
                  values: MoneyFlow.values,
                  labelOf: (f) => f.label,
                  selected: _filter.flow,
                  onSelected: (f) => _set(_filter.copyWith(flow: f)),
                ),
              ],
            ),
          ),
          Expanded(
            child: shown == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () async {
                      final bank = data.bank;
                      if (bank == null || (data.connections ?? const []).isEmpty) return;
                      try {
                        await bank.refresh();
                      } catch (e) {
                        if (context.mounted) toast(context, 'Couldn\'t refresh: $e');
                      }
                    },
                    child: all!.isEmpty
                        ? _Empty(hasConnections: (data.connections ?? const []).isNotEmpty)
                        : _Feed(txns: shown, accounts: accounts, today: today),
                  ),
          ),
        ],
      ),
    );
  }

  String _accountsLabel(Map<String, Account> accounts) {
    final ids = _filter.accountIds;
    if (ids.isEmpty) return 'All accounts';
    if (ids.length == 1) return accounts[ids.first]?.displayName ?? '1 account';
    return '${ids.length} accounts';
  }

  String _categoriesLabel(Categorizer cz) {
    final ids = _filter.categoryIds;
    if (ids.isEmpty) return 'All categories';
    if (ids.length == 1) return cz.category(ids.first)?.name ?? '1 category';
    return '${ids.length} categories';
  }

  Future<void> _pickCategories(BuildContext context, List<Category> categories) async {
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CategoryPicker(categories: categories, selected: _filter.categoryIds),
    );
    if (picked != null) _set(_filter.copyWith(categoryIds: picked));
  }

  Future<void> _pickAccounts(BuildContext context, List<Account> linked) async {
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AccountPicker(accounts: linked, selected: _filter.accountIds),
    );
    if (picked != null) _set(_filter.copyWith(accountIds: picked));
  }
}

class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    required this.label,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final List<T> values;
  final String Function(T) labelOf;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final v in values)
        MenuItemButton(
          leadingIcon: Icon(v == selected ? Icons.check : null),
          onPressed: () => onSelected(v),
          child: Text(labelOf(v)),
        ),
    ],
    builder: (context, controller, _) => ActionChip(
      label: Text(label),
      avatar: const Icon(Icons.arrow_drop_down, size: 18),
      onPressed: () => controller.isOpen ? controller.close() : controller.open(),
    ),
  );
}

class _AccountPicker extends StatefulWidget {
  const _AccountPicker({required this.accounts, required this.selected});

  final List<Account> accounts;
  final Set<String> selected;

  @override
  State<_AccountPicker> createState() => _AccountPickerState();
}

class _AccountPickerState extends State<_AccountPicker> {
  late final Set<String> _picked = {...widget.selected};

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text('Accounts', style: Theme.of(context).textTheme.titleLarge),
            trailing: TextButton(onPressed: () => setState(_picked.clear), child: const Text('All')),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final a in widget.accounts)
                  CheckboxListTile(
                    value: _picked.contains(a.id),
                    title: Text(a.displayName),
                    subtitle: Text(a.institution),
                    secondary: Icon(accountIcon(a.type)),
                    onChanged: (v) => setState(() => v == true ? _picked.add(a.id) : _picked.remove(a.id)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.pop(context, _picked), child: const Text('Show')),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Rows of the feed: a header per day, then that day's transactions.
class _Feed extends StatelessWidget {
  const _Feed({required this.txns, required this.accounts, required this.today});

  final List<Txn> txns;
  final Map<String, Account> accounts;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final cz = AppScope.of(context).categorizer;
    final totals = cz.totals(txns);
    final rows = <Object>[];
    DateTime? day;
    for (final t in txns) {
      if (day == null || t.date != day) {
        day = t.date;
        rows.add(day);
      }
      rows.add(t);
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      itemCount: rows.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: txns.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Text('Nothing matches these filters.', textAlign: TextAlign.center),
                  )
                : Text.rich(
                    key: const Key('activityTotals'),
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Spent '),
                        TextSpan(
                          text: formatCents(totals.spentCents),
                          style: TextStyle(color: scheme.negative, fontWeight: FontWeight.w600),
                        ),
                        const TextSpan(text: '  ·  Income '),
                        TextSpan(
                          text: formatCents(totals.incomeCents),
                          style: TextStyle(color: scheme.positive, fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: '  ·  ${txns.length} items'),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
          );
        }
        final row = rows[i - 1];
        if (row is DateTime) return SectionHeader(_dayLabel(row, today));
        final t = row as Txn;
        return TxnTile(txn: t, account: accounts[t.accountId]);
      },
    );
  }
}

String _dayLabel(DateTime d, DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  if (d == t) return 'Today';
  if (d == DateTime(t.year, t.month, t.day - 1)) return 'Yesterday';
  return d.year == t.year ? DateFormat('EEE, MMM d').format(d) : DateFormat('EEE, MMM d, y').format(d);
}

class TxnTile extends StatelessWidget {
  const TxnTile({super.key, required this.txn, this.account});

  final Txn txn;
  final Account? account;

  @override
  Widget build(BuildContext context) {
    final t = txn;
    final cz = AppScope.of(context).categorizer;
    final ct = cz.of(t);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final category = cz.category(ct.categoryId);
    final categoryText = ct.isSplit ? 'Split · ${ct.splits.length} categories' : (category?.name ?? 'Uncategorized');
    final notCounted = ct.splits.every((s) => cz.isNotCounted(s.categoryId));
    return ListTile(
      onTap: () => showTxnSheet(context, t),
      leading: TxnLogo(txn: t, category: category),
      title: Text(ct.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          if (t.pending)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                'Pending',
                style: TextStyle(color: scheme.caution, fontWeight: FontWeight.w600),
              ),
            ),
          Flexible(
            child: Text(
              categoryText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ct.isSplit ? null : category?.colorValue, fontWeight: FontWeight.w500),
            ),
          ),
          if (account != null)
            Expanded(child: Text(' · ${account!.displayName}', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
      trailing: Money(
        -t.amountCents,
        style: theme.textTheme.titleMedium,
        color: notCounted ? scheme.onSurfaceVariant : (t.isOutflow ? null : scheme.positive),
        signed: true,
      ),
    );
  }
}

/// Lets the person pick several categories to show.
class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.categories, required this.selected});

  final List<Category> categories;
  final Set<String> selected;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  late final Set<String> _picked = {...widget.selected};

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text('Categories', style: Theme.of(context).textTheme.titleLarge),
            trailing: TextButton(onPressed: () => setState(_picked.clear), child: const Text('All')),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final group in CategoryGroup.values)
                  if (widget.categories.any((c) => c.group == group)) ...[
                    SectionHeader(group.label),
                    for (final c in widget.categories.where((c) => c.group == group))
                      CheckboxListTile(
                        value: _picked.contains(c.id),
                        title: Text(c.name),
                        secondary: CategoryAvatar(category: c),
                        onChanged: (v) => setState(() => v == true ? _picked.add(c.id) : _picked.remove(c.id)),
                      ),
                  ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.pop(context, _picked), child: const Text('Show')),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasConnections});

  final bool hasConnections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 48),
        Icon(Icons.receipt_long_outlined, size: 64, color: theme.colorScheme.primary),
        const SizedBox(height: 16),
        Text(
          hasConnections ? 'Purchase history is on its way' : 'Link a bank to see your purchases',
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          hasConnections
              ? 'Plaid is pulling your history. It usually takes under a minute; pull down to check.'
              : 'Every card and account you link shows up here in one list.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (!hasConnections && AppScope.of(context).bank != null) ...[
          const SizedBox(height: 24),
          Center(
            child: FilledButton.icon(
              onPressed: () => linkBank(context),
              icon: const Icon(Icons.add_link),
              label: const Text('Link a bank'),
            ),
          ),
        ],
      ],
    );
  }
}
