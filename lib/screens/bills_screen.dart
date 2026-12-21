import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/finance_data.dart';
import '../logic/bill_calendar.dart';
import '../logic/bills.dart';
import '../logic/money.dart';
import '../models/bill.dart';
import '../theme.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';

Future<void> openBillsScreen(BuildContext context, {int initialTab = 0}) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(
        data: data,
        child: BillsScreen(initialTab: initialTab),
      ),
    ),
  );
}

String _day(DateTime d) => DateFormat('EEE, MMM d').format(d);

String _relative(DateTime d, DateTime today) {
  final days = DateTime(d.year, d.month, d.day).difference(DateTime(today.year, today.month, today.day)).inDays;
  if (days == 0) return 'today';
  if (days == 1) return 'tomorrow';
  if (days == -1) return 'yesterday';
  if (days > 1 && days < 7) return 'in $days days';
  return DateFormat('MMM d').format(d);
}

/// Recurring bills and subscriptions: what's coming up, a calendar, and a
/// list of ones to cancel.
class BillsScreen extends StatelessWidget {
  const BillsScreen({super.key, this.today, this.initialTab = 0});

  /// For tests; the real date otherwise.
  final DateTime? today;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final now = today ?? DateTime.now();
    final loading = data.transactions == null || data.billOverrides == null;
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Bills & subscriptions'),
          actions: [
            IconButton(
              key: const Key('addBill'),
              tooltip: 'Add a bill',
              icon: const Icon(Icons.add),
              onPressed: () => openManualBillEditor(context, today: now),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Calendar'),
              Tab(text: 'Cancel list'),
            ],
          ),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _Upcoming(data: data, today: now),
                  _Calendar(data: data, today: now),
                  _CancelList(data: data, today: now),
                ],
              ),
      ),
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = DateTime(today.year, today.month, today.day);
    final plan = data.bills(t);
    final debts = data.debtPlan(t);
    final soon = calendarItems(
      bills: plan,
      debts: debts,
      from: t.subtract(const Duration(days: 3)),
      to: t.add(const Duration(days: 30)),
    ).where((i) => !i.paid).toList();
    final soonTotal = soon.fold(0, (s, i) => s + i.cents);
    final increases = plan.increasesSince(t.subtract(const Duration(days: 60)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Recurring each month', style: theme.textTheme.titleMedium),
                Money(
                  plan.monthlyCents,
                  key: const Key('billsMonthly'),
                  showCents: false,
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${plan.regular.length} bill${plan.regular.length == 1 ? '' : 's'} · '
                  '${plan.subscriptions.length} subscription${plan.subscriptions.length == 1 ? '' : 's'} '
                  '(${formatCents(plan.subscriptionsMonthlyCents, showCents: false)}/month, '
                  '${formatCents(plan.subscriptionsMonthlyCents * 12, showCents: false)}/year)',
                ),
              ],
            ),
          ),
        ),
        for (final b in increases)
          Card(
            key: Key('increase_${b.key}'),
            color: scheme.errorContainer,
            child: ListTile(
              leading: Icon(Icons.trending_up, color: scheme.onErrorContainer),
              title: Text(
                '${b.name} went up ${formatCents(b.priceChange!.diffCents)}',
                style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${formatCents(b.priceChange!.fromCents)} → ${formatCents(b.priceChange!.toCents)} on '
                '${DateFormat('MMM d').format(b.priceChange!.date)}'
                ' (${formatCents((b.priceChange!.diffCents * b.cycle.perMonth * 12).round(), showCents: false)} more a year)',
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              onTap: () => showBillSheet(context, b, today: today),
            ),
          ),
        SectionHeader(
          'Next 30 days',
          trailing: Text(formatCents(soonTotal, showCents: false), style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (soon.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Nothing due. Bills show up here after they\'ve been charged a few times.'),
          ),
        for (final i in soon) _ItemTile(item: i, today: t),
        if (plan.subscriptions.isNotEmpty) ...[
          SectionHeader('Subscriptions', trailing: Text('${formatCents(plan.subscriptionsMonthlyCents)}/mo')),
          for (final b in plan.subscriptions) _BillTile(bill: b, today: t),
        ],
        if (plan.regular.isNotEmpty) ...[
          const SectionHeader('Bills'),
          for (final b in plan.regular) _BillTile(bill: b, today: t),
        ],
        if (plan.stopped.isNotEmpty) ...[
          const SectionHeader('Stopped'),
          for (final b in plan.stopped.take(10)) _BillTile(bill: b, today: t),
        ],
        const SectionHeader('Reminders'),
        _ReminderSettings(data: data),
        const SizedBox(height: 8),
        Text(
          'Bills are found from charges that repeat on a schedule. Wrong one? Open it and tap "Not a bill". '
          'Missing one? Add it with +.',
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ReminderSettings extends StatelessWidget {
  const _ReminderSettings({required this.data});

  final FinanceData data;

  @override
  Widget build(BuildContext context) {
    final prefs = data.prefs;
    final messenger = ScaffoldMessenger.of(context);
    void denied() => messenger.showSnackBar(
      const SnackBar(content: Text('Notifications are off for Debt Ridder. Turn them on in the phone\'s Settings.')),
    );
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            key: const Key('billReminders'),
            title: const Text('Remind me before bills are due'),
            subtitle: const Text('Bills, subscriptions, and card and loan payments, at 9 AM'),
            value: prefs.billReminders,
            onChanged: (v) async {
              if (!await data.setBillReminders(v)) denied();
            },
          ),
          if (prefs.billReminders)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final d in const [0, 1, 2, 3, 5, 7])
                    ChoiceChip(
                      label: Text(
                        d == 0
                            ? 'On the day'
                            : d == 1
                            ? '1 day before'
                            : '$d days before',
                      ),
                      selected: prefs.reminderDays == d,
                      onSelected: (_) => unawaited(data.repo.savePrefs(prefs.copyWith(reminderDays: d))),
                    ),
                ],
              ),
            ),
          SwitchListTile(
            key: const Key('priceAlerts'),
            title: const Text('Alert me when a price goes up'),
            subtitle: const Text('Right after the bank sync that shows the higher charge'),
            value: prefs.priceAlerts,
            onChanged: (v) async {
              if (!await data.setPriceAlerts(v)) denied();
            },
          ),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.today});

  final CalendarItem item;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final scheme = Theme.of(context).colorScheme;
    final late = !i.paid && i.date.isBefore(today);
    final icon = switch (i.kind) {
      DueKind.debt => Icons.credit_card,
      DueKind.subscription => Icons.autorenew,
      DueKind.bill => Icons.receipt_long,
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: i.paid ? scheme.positive.withValues(alpha: 0.15) : scheme.surfaceContainerHighest,
        child: Icon(i.paid ? Icons.check : icon, color: i.paid ? scheme.positive : scheme.onSurfaceVariant),
      ),
      title: Text(i.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        i.paid
            ? '${i.kind == DueKind.debt ? 'Paid' : 'Charged'} ${_day(i.date)}'
            : late
            ? 'Expected ${_relative(i.date, today)}, not charged yet'
            : '${i.kind == DueKind.debt ? 'Payment due' : 'Due'} ${_relative(i.date, today)}'
                  '${i.kind == DueKind.debt ? ' · pay in your bank\'s app' : ''}',
        style: TextStyle(color: late ? scheme.caution : null),
      ),
      trailing: Text(
        '${i.estimate ? '~' : ''}${formatCents(i.cents)}',
        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      onTap: i.bill == null ? null : () => showBillSheet(context, i.bill!, today: today),
    );
  }
}

class _BillTile extends StatelessWidget {
  const _BillTile({required this.bill, required this.today});

  final Bill bill;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final scheme = Theme.of(context).colorScheme;
    final cat = AppScope.of(context).categorizer.category(b.categoryId);
    final status = !b.active
        ? 'Last charged ${DateFormat('MMM d, y').format(b.lastCharged!)}'
        : '${b.cycle.label} · next ${_relative(b.nextDue!, today)}';
    return ListTile(
      key: Key('bill_${b.key}'),
      contentPadding: EdgeInsets.zero,
      leading: cat == null ? const CircleAvatar(child: Icon(Icons.receipt_long)) : CategoryAvatar(category: cat),
      title: Row(
        children: [
          Flexible(child: Text(b.name, overflow: TextOverflow.ellipsis)),
          if (b.toCancel) ...[const SizedBox(width: 6), Icon(Icons.content_cut, size: 16, color: scheme.caution)],
        ],
      ),
      subtitle: Text(status),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${b.variable ? '~' : ''}${formatCents(b.amountCents)}',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (b.priceChange?.isIncrease ?? false)
            Text(
              'was ${formatCents(b.priceChange!.fromCents)}',
              style: TextStyle(color: scheme.negative, fontSize: 12),
            ),
        ],
      ),
      onTap: () => showBillSheet(context, b, today: today),
    );
  }
}

class _Calendar extends StatefulWidget {
  const _Calendar({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  late DateTime _month = DateTime(widget.today.year, widget.today.month);
  late DateTime _selected = DateTime(widget.today.year, widget.today.month, widget.today.day);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = DateTime(widget.today.year, widget.today.month, widget.today.day);
    final first = _month;
    final last = DateTime(first.year, first.month + 1, 0);
    final items = calendarItems(
      bills: widget.data.bills(t),
      debts: widget.data.debtPlan(t),
      from: first,
      to: last,
    ).where((i) => i.paid || !i.date.isBefore(t.subtract(const Duration(days: 3)))).toList();
    final byDay = <int, List<CalendarItem>>{};
    for (final i in items) {
      byDay.putIfAbsent(i.date.day, () => []).add(i);
    }
    final total = items.fold(0, (s, i) => s + i.cents);
    // Monday first.
    final lead = (first.weekday + 6) % 7;
    final cells = lead + last.day;
    final rows = (cells / 7).ceil();
    final selectedItems = _selected.month == first.month && _selected.year == first.year
        ? byDay[_selected.day] ?? const <CalendarItem>[]
        : const <CalendarItem>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() => _month = DateTime(first.year, first.month - 1)),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(DateFormat('MMMM y').format(first), style: theme.textTheme.titleMedium),
                  Text(
                    '${formatCents(total, showCents: false)} in bills and payments',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('nextMonth'),
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() => _month = DateTime(first.year, first.month + 1)),
            ),
          ],
        ),
        Row(
          children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Center(child: Text(d, style: theme.textTheme.labelSmall)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: () {
                    final day = r * 7 + c - lead + 1;
                    if (day < 1 || day > last.day) return const SizedBox(height: 52);
                    final date = DateTime(first.year, first.month, day);
                    final list = byDay[day] ?? const <CalendarItem>[];
                    final sum = list.fold(0, (s, i) => s + i.cents);
                    final isToday = date == t;
                    final isSelected = date == _selected;
                    final allPaid = list.isNotEmpty && list.every((i) => i.paid);
                    return InkWell(
                      key: Key('day_$day'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _selected = date),
                      child: Container(
                        height: 52,
                        margin: const EdgeInsets.all(1),
                        decoration: BoxDecoration(
                          color: isSelected ? scheme.primaryContainer : null,
                          border: isToday ? Border.all(color: scheme.primary) : null,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('$day', style: theme.textTheme.bodySmall),
                            if (list.isNotEmpty)
                              FittedBox(
                                child: Text(
                                  formatCents(sum, showCents: false),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: allPaid ? scheme.positive : scheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
        const SizedBox(height: 8),
        SectionHeader(_day(_selected)),
        if (selectedItems.isEmpty) const Text('Nothing due this day.'),
        for (final i in selectedItems) _ItemTile(item: i, today: t),
      ],
    );
  }
}

class _CancelList extends StatelessWidget {
  const _CancelList({required this.data, required this.today});

  final FinanceData data;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = DateTime(today.year, today.month, today.day);
    final plan = data.bills(t);
    final list = plan.cancelList;
    final saving = list.where((b) => !b.looksCanceled).fold(0, (s, b) => s + b.yearlyCents);
    final candidates = plan.subscriptions.where((b) => !b.toCancel).toList()
      ..sort((a, b) => b.monthlyCents.compareTo(a.monthlyCents));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Subscriptions you mean to cancel. Add one below, cancel it on the company\'s site, and the app '
              'checks that the charges stop.',
            ),
          )
        else
          Card(
            child: ListTile(
              title: Text('Canceling these saves ${formatCents(saving, showCents: false)} a year'),
              subtitle: const Text('Open each one\'s page, cancel there, and check back after its next due date.'),
            ),
          ),
        for (final b in list)
          Card(
            key: Key('cancel_${b.key}'),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(b.name, style: theme.textTheme.titleMedium)),
                      Text(
                        '${formatCents(b.amountCents)} ${b.cycle == BillCycle.monthly ? '/mo' : b.cycle.label.toLowerCase()}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    b.looksCanceled
                        ? 'Looks canceled: no charge since you added it.'
                        : b.chargedSinceCancel
                        ? 'Still charging: ${formatCents(b.charges.first.cents)} on ${DateFormat('MMM d').format(b.lastCharged!)}.'
                        : b.nextDue == null
                        ? 'No recent charges.'
                        : 'Next charge ${_relative(b.nextDue!, t)}. Cancel before then.',
                    style: TextStyle(
                      color: b.looksCanceled
                          ? scheme.positive
                          : b.chargedSinceCancel
                          ? scheme.negative
                          : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => _save(b.override!.copyWith(toCancel: false)),
                        child: Text(b.looksCanceled ? 'Done' : 'Keep it'),
                      ),
                      if (!b.looksCanceled)
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Cancel page'),
                          onPressed: () => _open(context, cancelLink(b)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (candidates.isNotEmpty) ...[
          const SectionHeader('Your subscriptions'),
          for (final b in candidates)
            ListTile(
              key: Key('candidate_${b.key}'),
              contentPadding: EdgeInsets.zero,
              title: Text(b.name),
              subtitle: Text(
                '${formatCents(b.monthlyCents)}/month · ${formatCents(b.yearlyCents, showCents: false)}/year',
              ),
              trailing: TextButton(onPressed: () => addToCancelList(data, b, t), child: const Text('Add')),
            ),
        ],
      ],
    );
  }

  void _save(BillOverride o) => unawaited(data.repo.saveBill(o));
}

Future<void> _open(BuildContext context, Uri url) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await launchUrl(url, mode: LaunchMode.externalApplication).catchError((Object _) => false);
  if (!ok) messenger.showSnackBar(SnackBar(content: Text('Couldn\'t open $url')));
}

void addToCancelList(FinanceData data, Bill b, DateTime today) => unawaited(
  data.repo.saveBill(
    (b.override ?? BillOverride(key: b.key)).copyWith(
      toCancel: true,
      cancelSince: DateTime(today.year, today.month, today.day),
    ),
  ),
);

/// Details of one bill, with changes the person can make.
Future<void> showBillSheet(BuildContext context, Bill bill, {required DateTime today}) {
  final data = AppScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AppScope(
      data: data,
      child: _BillSheet(billKey: bill.key, today: today),
    ),
  );
}

class _BillSheet extends StatelessWidget {
  const _BillSheet({required this.billKey, required this.today});

  final String billKey;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = data.bills(today).byKey(billKey);
    if (b == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Text('This bill is gone.'));
    }
    final o = b.override ?? BillOverride(key: b.key);
    void save(BillOverride x) => unawaited(data.repo.saveBill(x));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text(b.name, style: theme.textTheme.headlineSmall),
          Text(
            '${b.variable ? 'About ' : ''}${formatCents(b.amountCents)} · ${b.cycle.label.toLowerCase()}'
            '${b.nextDue == null ? '' : ' · next ${_relative(b.nextDue!, today)}'}',
            style: theme.textTheme.titleMedium,
          ),
          if (b.active) Text('${formatCents(b.yearlyCents, showCents: false)} a year'),
          const SizedBox(height: 8),
          if (b.priceChange != null)
            Text(
              'Price ${b.priceChange!.isIncrease ? 'went up' : 'went down'}: ${formatCents(b.priceChange!.fromCents)} → '
              '${formatCents(b.priceChange!.toCents)} on ${DateFormat('MMM d').format(b.priceChange!.date)}',
              style: TextStyle(color: b.priceChange!.isIncrease ? scheme.negative : scheme.positive),
            ),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit name, amount or schedule'),
            onTap: () => b.manual
                ? openManualBillEditor(context, today: today, existing: o)
                : _editDetected(context, data, b, o),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Subscription'),
            subtitle: const Text('Something you could cancel, not a bill you need'),
            value: b.subscription,
            onChanged: (v) => save(o.copyWith(subscription: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remind me'),
            subtitle: Text(data.prefs.billReminders ? 'Before it\'s due' : 'Turn on reminders in Upcoming first'),
            value: b.remind,
            onChanged: (v) => save(o.copyWith(remind: v)),
          ),
          if (!b.manual)
            ListTile(
              key: const Key('toggleCancel'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.content_cut, color: b.toCancel ? scheme.caution : null),
              title: Text(b.toCancel ? 'On your cancel list' : 'Add to cancel list'),
              subtitle: Text(b.toCancel ? 'Tap to take it off' : 'Then cancel it on their site'),
              onTap: () => b.toCancel ? save(o.copyWith(toCancel: false)) : addToCancelList(data, b, today),
            ),
          if (b.toCancel)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: const Text('Cancel page'),
              subtitle: Text(cancelLink(b).toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Change link',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _editLink(context, data, o),
              ),
              onTap: () => _open(context, cancelLink(b)),
            ),
          if (b.manual)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: scheme.error),
              title: const Text('Delete this bill'),
              onTap: () {
                unawaited(data.repo.deleteBill(b.key));
                Navigator.pop(context);
              },
            )
          else
            ListTile(
              key: const Key('notABill'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.block),
              title: const Text('Not a bill'),
              subtitle: const Text('Stop treating these charges as recurring'),
              onTap: () {
                save(o.copyWith(ignored: true));
                Navigator.pop(context);
              },
            ),
          if (b.charges.isNotEmpty) ...[
            const SectionHeader('Charges'),
            for (final c in b.charges.take(12))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(DateFormat('MMM d, y').format(c.date)),
                subtitle: Text(data.accountById(c.accountId)?.displayName ?? ''),
                trailing: Text(formatCents(c.cents)),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _editDetected(BuildContext context, FinanceData data, Bill b, BillOverride o) async {
    var cycle = b.cycle;
    final result = await showDialog<(String, int?, BillCycle)>(
      context: context,
      builder: (_) => FieldsDialog(
        initial: [o.name ?? b.name, o.amountCents == null ? '' : centsToInput(o.amountCents)],
        builder: (d, f) => StatefulBuilder(
          builder: (d, setState) => AlertDialog(
            title: const Text('Edit bill'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: f[0],
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                TextField(
                  controller: f[1],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Usual amount',
                    prefixText: r'$ ',
                    hintText: centsToInput(b.amountCents),
                    helperText: 'Leave empty to use the latest charge',
                  ),
                ),
                DropdownButtonFormField<BillCycle>(
                  initialValue: cycle,
                  decoration: const InputDecoration(labelText: 'Charged'),
                  items: [for (final c in BillCycle.values) DropdownMenuItem(value: c, child: Text(c.label))],
                  onChanged: (c) => setState(() => cycle = c ?? cycle),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
              FilledButton(
                onPressed: () => Navigator.pop(d, (f[0].text.trim(), parseCents(f[1].text), cycle)),
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result == null) return;
    final (name, amount, newCycle) = result;
    final detectedName = b.override?.name == null ? b.name : null;
    unawaited(
      data.repo.saveBill(
        o.copyWith(
          name: name.isEmpty || name == detectedName ? null : name,
          clearName: name.isEmpty || name == detectedName,
          amountCents: amount,
          clearAmount: amount == null,
          cycle: newCycle,
        ),
      ),
    );
  }

  Future<void> _editLink(BuildContext context, FinanceData data, BillOverride o) async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => FieldsDialog(
        initial: [o.cancelUrl ?? ''],
        builder: (d, f) => AlertDialog(
          title: const Text('Cancel page'),
          content: TextField(
            controller: f[0],
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…', helperText: 'Leave empty for a web search'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, f[0].text.trim()), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (url == null) return;
    unawaited(data.repo.saveBill(o.copyWith(cancelUrl: url.isEmpty ? null : url, clearUrl: url.isEmpty)));
  }
}

/// Adds a bill by hand, or edits one that was.
Future<void> openManualBillEditor(BuildContext context, {required DateTime today, BillOverride? existing}) async {
  final data = AppScope.of(context);
  var cycle = existing?.cycle ?? BillCycle.monthly;
  var due = existing?.nextDue ?? DateTime(today.year, today.month, today.day);
  var categoryId = existing?.categoryId ?? 'housing';
  var subscription = existing?.subscription ?? false;
  final result = await showDialog<(String, int)>(
    context: context,
    builder: (_) => AppScope(
      data: data,
      child: FieldsDialog(
        initial: [existing?.name ?? '', centsToInput(existing?.amountCents)],
        builder: (d, f) => StatefulBuilder(
          builder: (d, setState) {
            final cat = data.categorizer.category(categoryId);
            return AlertDialog(
              title: Text(existing == null ? 'Add a bill' : 'Edit bill'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      key: const Key('billName'),
                      controller: f[0],
                      autofocus: existing == null,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Rent'),
                    ),
                    TextField(
                      key: const Key('billAmount'),
                      controller: f[1],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Amount', prefixText: r'$ '),
                    ),
                    DropdownButtonFormField<BillCycle>(
                      initialValue: cycle,
                      decoration: const InputDecoration(labelText: 'Due'),
                      items: [for (final c in BillCycle.values) DropdownMenuItem(value: c, child: Text(c.label))],
                      onChanged: (c) => setState(() => cycle = c ?? cycle),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Next due'),
                      subtitle: Text(DateFormat('EEE, MMM d, y').format(due)),
                      trailing: const Icon(Icons.event),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: d,
                          initialDate: due,
                          firstDate: DateTime(today.year - 1),
                          lastDate: DateTime(today.year + 2),
                        );
                        if (picked != null) setState(() => due = picked);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Category'),
                      subtitle: Text(cat?.name ?? 'Uncategorized'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final id = await pickCategory(d, selected: categoryId);
                        if (id != null) setState(() => categoryId = id);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Subscription'),
                      value: subscription,
                      onChanged: (v) => setState(() => subscription = v),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    final cents = parseCents(f[1].text);
                    final name = f[0].text.trim();
                    if (name.isEmpty || cents == null || cents <= 0) return;
                    Navigator.pop(d, (name, cents));
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
  if (result == null) return;
  final (name, cents) = result;
  unawaited(
    data.repo.saveBill(
      BillOverride(
        key: existing?.key ?? 'manual_${data.repo.newId()}',
        manual: true,
        name: name,
        amountCents: cents,
        cycle: cycle,
        nextDue: due,
        categoryId: categoryId,
        subscription: subscription,
        remind: existing?.remind ?? true,
      ),
    ),
  );
}
