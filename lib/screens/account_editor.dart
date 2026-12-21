import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/repository.dart';
import '../logic/money.dart';
import '../models/account.dart';
import '../widgets/common.dart';

/// Opens the form to add an account, or edit [account].
Future<void> openAccountEditor(BuildContext context, {Account? account}) {
  final repo = AppScope.of(context).repo;
  return Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: account == null,
      builder: (_) => AccountEditor(repo: repo, account: account),
    ),
  );
}

class AccountEditor extends StatefulWidget {
  const AccountEditor({super.key, required this.repo, this.account});

  final FinanceRepository repo;

  /// Null when adding.
  final Account? account;

  @override
  State<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<AccountEditor> {
  final _form = GlobalKey<FormState>();
  late AccountType _type;
  late final TextEditingController _name,
      _institution,
      _mask,
      _balance,
      _limit,
      _apr,
      _min,
      _due,
      _close,
      _promoApr,
      _promoBalance;
  late bool _hasPromo;
  DateTime? _promoEnds;
  late bool _deferred;
  late bool _penalty;
  late bool _archived;
  bool _showPromoDateError = false;

  bool get _editing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _type = a?.type ?? AccountType.creditCard;
    _name = TextEditingController(text: a?.name ?? '');
    _institution = TextEditingController(text: a?.institution ?? '');
    _mask = TextEditingController(text: a?.mask ?? '');
    _balance = TextEditingController(text: centsToInput(a?.balanceCents));
    _limit = TextEditingController(text: centsToInput(a?.creditLimitCents));
    _apr = TextEditingController(text: a?.apr == null ? '' : _trimNum(a!.apr!));
    _min = TextEditingController(text: centsToInput(a?.minPaymentCents));
    _due = TextEditingController(text: a?.dueDay?.toString() ?? '');
    _close = TextEditingController(text: a?.statementCloseDay?.toString() ?? '');
    _hasPromo = a?.promoApr != null;
    _promoApr = TextEditingController(text: a?.promoApr == null ? '0' : _trimNum(a!.promoApr!));
    _promoEnds = a?.promoEnds;
    _deferred = a?.deferredInterest ?? false;
    _promoBalance = TextEditingController(text: centsToInput(a?.promoBalanceCents));
    _penalty = a?.hasPenalty ?? false;
    _archived = a?.archived ?? false;
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _institution,
      _mask,
      _balance,
      _limit,
      _apr,
      _min,
      _due,
      _close,
      _promoApr,
      _promoBalance,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Filled by the bank, so read-only here (the next sync would overwrite it).
  bool _locked(String field) => widget.account?.fromBank(field) ?? false;

  bool get _linked => widget.account?.isLinked ?? false;

  bool get _isDebt => _type.kind == AccountKind.card || _type.kind == AccountKind.loan;
  bool get _isCard => _type.kind == AccountKind.card;

  void _save() {
    final promoMissingDate = _isCard && _hasPromo && _promoEnds == null;
    setState(() => _showPromoDateError = promoMissingDate);
    if (!_form.currentState!.validate() || promoMissingDate) return;

    int? optCents(TextEditingController c) => c.text.trim().isEmpty ? null : parseCents(c.text);
    int? optInt(TextEditingController c) => c.text.trim().isEmpty ? null : int.parse(c.text.trim());

    final account = Account(
      id: widget.account?.id ?? widget.repo.newId(),
      name: _name.text.trim(),
      type: _type,
      balanceCents: parseCents(_balance.text)!,
      institution: _institution.text.trim(),
      mask: _mask.text.trim(),
      creditLimitCents: _isCard ? optCents(_limit) : null,
      apr: _isDebt && _apr.text.trim().isNotEmpty ? parseApr(_apr.text) : null,
      minPaymentCents: _isDebt ? optCents(_min) : null,
      dueDay: _isDebt ? optInt(_due) : null,
      statementCloseDay: _isCard ? optInt(_close) : null,
      promoApr: _isCard && _hasPromo ? parseApr(_promoApr.text) : null,
      promoEnds: _isCard && _hasPromo ? _promoEnds : null,
      deferredInterest: _isCard && _hasPromo && _deferred,
      promoBalanceCents: _isCard && _hasPromo ? optCents(_promoBalance) : null,
      prepaymentPenalty: _type.kind == AccountKind.loan && _penalty,
      source: widget.account?.source ?? AccountSource.manual,
      archived: _archived,
    );
    _write(widget.repo.saveAccount(account));
    Navigator.of(context).pop();
  }

  /// Firestore finishes writes in the background (and offline, later), so
  /// don't wait for it; just report a failure if one comes.
  void _write(Future<void> write) {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      write.catchError((Object e) {
        messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $e')));
      }),
    );
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${widget.account!.name}?'),
        content: const Text('This removes the account from Debt Ridder. It doesn\'t touch your actual bank.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _write(widget.repo.deleteAccount(widget.account!.id));
    Navigator.of(context).pop();
  }

  Future<void> _pickPromoEnd() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _promoEnds ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 6),
      helpText: 'Promo rate ends',
    );
    if (picked != null) {
      setState(() {
        _promoEnds = picked;
        _showPromoDateError = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = SizedBox(height: 16);
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit account' : 'Add account'),
        actions: [
          if (_editing && !_linked)
            IconButton(tooltip: 'Delete', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          children: [
            if (_linked) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.link),
                  title: Text('Linked to ${widget.account!.institution}'),
                  subtitle: const Text(
                    'Grey fields update from your bank. Fill in anything it doesn\'t send, '
                    'like a promo end date.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [for (final t in AccountType.values) DropdownMenuItem(value: t, child: Text(t.label))],
              onChanged: (t) => setState(() => _type = t ?? _type),
            ),
            gap,
            TextFormField(
              key: const Key('name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: _isCard
                    ? 'e.g. Freedom Unlimited'
                    : (_isDebt
                          ? 'e.g. Car loan'
                          : _type == AccountType.investment
                          ? 'e.g. 401(k)'
                          : _type == AccountType.property
                          ? 'e.g. Car value'
                          : 'e.g. Checking'),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a name' : null,
            ),
            gap,
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _institution,
                    enabled: !_linked,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Bank or issuer', hintText: 'e.g. Chase'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _mask,
                    enabled: !_linked,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    decoration: const InputDecoration(labelText: 'Last 4'),
                  ),
                ),
              ],
            ),
            gap,
            _AmountField(
              key: const Key('balance'),
              controller: _balance,
              enabled: !_locked('balanceCents'),
              label: _isDebt ? 'Amount owed' : (_type.kind == AccountKind.asset ? 'What it\'s worth' : 'Balance'),
              required: true,
              allowNegative: !_isDebt,
            ),
            if (_isCard) ...[
              gap,
              _AmountField(
                key: const Key('limit'),
                controller: _limit,
                label: 'Credit limit',
                positive: true,
                enabled: !_locked('creditLimitCents'),
              ),
            ],
            if (_isDebt) ...[
              gap,
              Row(
                children: [
                  Expanded(
                    child: _AprField(key: const Key('apr'), controller: _apr, label: 'APR', enabled: !_locked('apr')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _AmountField(
                      key: const Key('min'),
                      controller: _min,
                      label: 'Minimum payment',
                      enabled: !_locked('minPaymentCents'),
                    ),
                  ),
                ],
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: _DayField(
                      key: const Key('due'),
                      controller: _due,
                      label: 'Due day',
                      enabled: !_locked('dueDay'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _isCard
                        ? _DayField(
                            controller: _close,
                            label: 'Statement closes',
                            enabled: !_locked('statementCloseDay'),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'Day of the month, 1–31. Find these on your statement or in the bank\'s app.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
            if (_isCard) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Promo rate'),
                subtitle: const Text('A lower rate (often 0%) for a limited time'),
                value: _hasPromo,
                onChanged: _locked('promoApr') ? null : (v) => setState(() => _hasPromo = v),
              ),
              if (_hasPromo) ...[
                Row(
                  children: [
                    Expanded(
                      child: _AprField(
                        controller: _promoApr,
                        label: 'Promo APR',
                        required: true,
                        enabled: !_locked('promoApr'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: _pickPromoEnd,
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Ends',
                            errorText: _showPromoDateError ? 'Pick a date' : null,
                            suffixIcon: const Icon(Icons.event),
                          ),
                          child: Text(_promoEnds == null ? '' : DateFormat.yMMMd().format(_promoEnds!)),
                        ),
                      ),
                    ),
                  ],
                ),
                _AmountField(
                  key: const Key('promoBalance'),
                  controller: _promoBalance,
                  label: 'Balance on the promo rate (optional)',
                  helper: 'Leave blank if the whole balance is on the promo rate',
                  enabled: !_locked('promoBalanceCents'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Deferred interest'),
                  subtitle: const Text(
                    'If the balance isn\'t paid off by the end date, all the interest since the start is charged. '
                    'Common on store cards.',
                  ),
                  value: _deferred,
                  onChanged: (v) => setState(() => _deferred = v),
                ),
              ],
            ],
            if (_type.kind == AccountKind.loan)
              SwitchListTile(
                key: const Key('penalty'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Prepayment penalty'),
                subtitle: Text(
                  widget.account?.hasPrepaymentPenalty != null
                      ? 'From the bank. The debt plan won\'t put extra money here.'
                      : 'Paying it off early costs a fee. The debt plan won\'t put extra money here.',
                ),
                value: _penalty,
                onChanged: widget.account?.hasPrepaymentPenalty != null ? null : (v) => setState(() => _penalty = v),
              ),
            if (_editing) ...[
              const Divider(height: 32),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived'),
                subtitle: const Text('Paid off or closed. Kept for history, left out of totals.'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _trimNum(double v) => v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

class _AmountField extends StatelessWidget {
  const _AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.required = false,
    this.allowNegative = false,
    this.positive = false,
    this.enabled = true,
    this.helper,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool required;
  final bool allowNegative;
  final bool enabled;

  /// Must be more than zero (a credit limit).
  final bool positive;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.numberWithOptions(decimal: true, signed: allowNegative),
    decoration: InputDecoration(labelText: label, prefixText: r'$ ', helperText: helper),
    validator: (v) {
      final text = v?.trim() ?? '';
      if (text.isEmpty) return required ? 'Enter an amount' : null;
      final cents = parseCents(text);
      if (cents == null) return 'Not a valid amount';
      if (cents < 0 && !allowNegative) return 'Can\'t be negative';
      if (positive && cents == 0) return 'Must be more than \$0';
      return null;
    },
  );
}

class _AprField extends StatelessWidget {
  const _AprField({
    super.key,
    required this.controller,
    required this.label,
    this.required = false,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final bool required;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, suffixText: '%'),
    validator: (v) {
      final text = v?.trim() ?? '';
      if (text.isEmpty) return required ? 'Enter a rate' : null;
      return parseApr(text) == null ? 'Between 0 and 100' : null;
    },
  );
}

class _DayField extends StatelessWidget {
  const _DayField({super.key, required this.controller, required this.label, this.enabled = true});

  final TextEditingController controller;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
    decoration: InputDecoration(labelText: label),
    validator: (v) {
      final text = v?.trim() ?? '';
      if (text.isEmpty) return null;
      final n = int.tryParse(text);
      return (n == null || n < 1 || n > 31) ? '1 to 31' : null;
    },
  );
}
