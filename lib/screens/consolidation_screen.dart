import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../logic/consolidation.dart';
import '../logic/debt_plan.dart';
import '../logic/money.dart';
import '../logic/payoff.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> openConsolidationScreen(BuildContext context, DateTime today) {
  final data = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AppScope(
        data: data,
        child: ConsolidationScreen(today: today),
      ),
    ),
  );
}

/// Would a balance transfer or a consolidation loan beat the current plan?
/// Pick the debts and type in the offer; the three ways are compared on
/// interest plus fees and the debt-free date.
class ConsolidationScreen extends StatefulWidget {
  const ConsolidationScreen({super.key, required this.today});

  final DateTime today;

  @override
  State<ConsolidationScreen> createState() => _ConsolidationScreenState();
}

class _ConsolidationScreenState extends State<ConsolidationScreen> {
  Set<String>? _chosen;
  final _monthly = TextEditingController();
  final _promoApr = TextEditingController(text: '0');
  final _promoMonths = TextEditingController(text: '18');
  final _transferFee = TextEditingController(text: '3');
  final _aprAfter = TextEditingController(text: '24');
  final _limit = TextEditingController();
  final _loanApr = TextEditingController(text: '12');
  final _loanTerm = TextEditingController(text: '36');
  final _loanFee = TextEditingController(text: '3');

  List<TextEditingController> get _all => [
    _monthly,
    _promoApr,
    _promoMonths,
    _transferFee,
    _aprAfter,
    _limit,
    _loanApr,
    _loanTerm,
    _loanFee,
  ];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  /// What the plan pays toward [debts] this month (at least their minimums).
  static int _planned(DebtPlan plan, List<Debt> debts) {
    final ids = {for (final d in debts) d.id};
    final paid = plan.plan.first?.pays.entries.where((e) => ids.contains(e.key)).fold(0, (s, e) => s + e.value.cents);
    final mins = debts.fold(0, (s, d) => s + (d.minCents < d.balanceCents ? d.minCents : d.balanceCents));
    return paid == null || paid < mins ? mins : paid;
  }

  double _num(TextEditingController c, double fallback) =>
      double.tryParse(c.text.trim().replaceAll('%', '')) ?? fallback;
  int _int(TextEditingController c, int fallback) => int.tryParse(c.text.trim()) ?? fallback;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = data.debtPlan(widget.today);
    final debts = plan.debts.where((d) => d.balanceCents > 0).toList();
    final cards = debts.where((d) => d.isCard).map((d) => d.id).toSet();
    final chosenIds = _chosen ??= cards.isEmpty ? {for (final d in debts) d.id} : cards;
    final chosen = debts.where((d) => chosenIds.contains(d.id)).toList();
    final planned = _planned(plan, chosen);
    final monthly = parseCents(_monthly.text) ?? planned;

    final result = chosen.isEmpty
        ? null
        : compareConsolidation(
            chosen,
            start: plan.start,
            monthlyCents: monthly,
            strategy: data.prefs.debtStrategy,
            transfer: TransferOffer(
              promoApr: _num(_promoApr, 0),
              promoMonths: _int(_promoMonths, 18),
              feePercent: _num(_transferFee, 3),
              aprAfter: _num(_aprAfter, assumedCardApr),
              limitCents: parseCents(_limit.text),
            ),
            loan: LoanOffer(apr: _num(_loanApr, 12), termMonths: _int(_loanTerm, 36), feePercent: _num(_loanFee, 3)),
          );

    Widget field(TextEditingController c, String label, {String? suffix, String? prefix, String? hint, Key? key}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextField(
              key: key,
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: label,
                suffixText: suffix,
                prefixText: prefix,
                hintText: hint,
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Transfer or consolidate?')),
      body: debts.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No card or loan balances to compare.', textAlign: TextAlign.center),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                const SectionHeader('Debts to move'),
                Card(
                  child: Column(
                    children: [
                      for (final d in debts)
                        CheckboxListTile(
                          key: Key('choose_${d.id}'),
                          value: chosenIds.contains(d.id),
                          onChanged: (on) => setState(() => on! ? chosenIds.add(d.id) : chosenIds.remove(d.id)),
                          title: Text(d.name),
                          subtitle: Text('${formatCents(d.balanceCents, showCents: false)} at ${_rate(d.apr)}'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    field(
                      _monthly,
                      'Each month toward these',
                      prefix: '\$',
                      hint: (planned / 100).toStringAsFixed(0),
                      key: const Key('monthlyField'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Left empty: ${formatCents(planned, showCents: false)}, what your plan pays toward them this month.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                const SectionHeader('Balance transfer offer'),
                Row(
                  children: [
                    field(_promoApr, 'Promo rate', suffix: '%', key: const Key('promoApr')),
                    field(_promoMonths, 'For', suffix: 'months', key: const Key('promoMonths')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    field(_transferFee, 'Transfer fee', suffix: '%'),
                    field(_aprAfter, 'Rate after', suffix: '%'),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [field(_limit, 'Credit limit (optional)', prefix: '\$', key: const Key('transferLimit'))],
                ),
                const SectionHeader('Consolidation loan offer'),
                Row(
                  children: [
                    field(_loanApr, 'APR', suffix: '%', key: const Key('loanApr')),
                    field(_loanTerm, 'Term', suffix: 'months'),
                    field(_loanFee, 'Fee', suffix: '%'),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'The numbers start at typical offers. Type in the one you have; the fee is the origination fee.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                if (result != null) ...[
                  SectionHeader('Paying off ${formatCents(result.totalCents, showCents: false)}'),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      result.monthlyCents > monthly
                          ? 'All three at ${formatCents(result.monthlyCents, showCents: false)} a month: the new '
                                'minimum or loan payment needs more than ${formatCents(monthly, showCents: false)}.'
                          : 'All three at ${formatCents(result.monthlyCents, showCents: false)} a month.',
                      key: const Key('comparedAt'),
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  for (final o in result.all) _OptionCard(option: o, result: result),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Math on the numbers above, not financial advice. Applying for a card or loan is a hard '
                      'credit check and can lower the score a few points for a while.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

String _rate(double apr) => '${apr.toStringAsFixed(apr % 1 == 0 ? 0 : 1)}%';

class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.option, required this.result});

  final PayoffOption option;
  final Comparison result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final o = option;
    final best = identical(result.cheapest, o);
    final saved = result.savingsOf(o);
    String dollars(int c) => formatCents(c, showCents: false);
    final free = o.debtFree;
    return Card(
      key: Key('option_${o.title}'),
      shape: best
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: scheme.primary, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(o.title, style: theme.textTheme.titleMedium)),
                if (best)
                  Chip(
                    label: const Text('Cheapest'),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: scheme.primaryContainer,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              free == null
                  ? 'Never paid off at this amount'
                  : 'Debt-free ${DateFormat('MMMM y').format(free.start)} · ${o.months} months',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: free == null ? scheme.negative : null,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            _Line('Interest', dollars(o.interestCents)),
            if (o.feeCents > 0) _Line('Fee', dollars(o.feeCents)),
            _Line('Interest and fees', dollars(o.costCents), bold: true),
            _Line('First month', dollars(o.firstPaymentCents)),
            if (!identical(o, result.current) && o.finished && result.current.finished)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  saved >= 0 ? 'Saves ${dollars(saved)}' : 'Costs ${dollars(-saved)} more',
                  key: Key('savings_${o.title}'),
                  style: TextStyle(color: saved >= 0 ? scheme.positive : scheme.negative, fontWeight: FontWeight.w600),
                ),
              ),
            for (final n in o.notes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(n, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.bold = false});

  final String label, value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = bold ? const TextStyle(fontWeight: FontWeight.w700) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}
