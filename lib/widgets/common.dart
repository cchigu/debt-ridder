import 'package:flutter/material.dart';

import '../data/finance_data.dart';
import '../logic/money.dart';
import '../logic/summary.dart';
import '../models/account.dart';
import '../theme.dart';

/// Hands the signed-in person's data to every screen below it, and rebuilds
/// them when it changes.
class AppScope extends InheritedNotifier<FinanceData> {
  const AppScope({super.key, required FinanceData data, required super.child}) : super(notifier: data);

  static FinanceData of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

const _tabular = [FontFeature.tabularFigures()];

/// An amount in dollars, with digits that line up in columns.
class Money extends StatelessWidget {
  const Money(this.cents, {super.key, this.style, this.color, this.showCents = true, this.signed = false});

  final int cents;
  final TextStyle? style;
  final Color? color;
  final bool showCents;

  /// Show a + on positive amounts (money in).
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    return Text(
      '${signed && cents > 0 ? '+' : ''}${formatCents(cents, showCents: showCents)}',
      style: base.copyWith(color: color, fontFeatures: _tabular),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

IconData accountIcon(AccountType type) => switch (type) {
  AccountType.checking => Icons.account_balance_outlined,
  AccountType.savings => Icons.savings_outlined,
  AccountType.creditCard => Icons.credit_card,
  AccountType.personalLoan => Icons.request_quote_outlined,
  AccountType.autoLoan => Icons.directions_car_outlined,
  AccountType.otherLoan => Icons.receipt_long_outlined,
  AccountType.investment => Icons.show_chart,
  AccountType.property => Icons.home_outlined,
};

Color utilizationColor(ColorScheme scheme, double u) => switch (utilizationLevel(u)) {
  UtilizationLevel.good => scheme.positive,
  UtilizationLevel.ok => scheme.caution,
  UtilizationLevel.high => scheme.negative,
};

/// A thin bar showing how much of a credit limit is used.
class UtilizationBar extends StatelessWidget {
  const UtilizationBar(this.utilization, {super.key, this.height = 6});

  final double utilization;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: utilization.clamp(0, 1).toDouble(),
        minHeight: height,
        color: utilizationColor(scheme, utilization),
        backgroundColor: scheme.surfaceContainerHighest,
      ),
    );
  }
}

String percent(double share) => '${(share * 100).round()}%';

/// Shows a message at the bottom of the screen.
void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// A dialog that owns its text fields' controllers, so they live exactly as
/// long as the dialog (including its closing animation).
class FieldsDialog extends StatefulWidget {
  const FieldsDialog({super.key, required this.initial, required this.builder});

  /// Starting text, one per field.
  final List<String> initial;
  final Widget Function(BuildContext context, List<TextEditingController> fields) builder;

  @override
  State<FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<FieldsDialog> {
  late final _fields = [for (final t in widget.initial) TextEditingController(text: t)];

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _fields);
}
