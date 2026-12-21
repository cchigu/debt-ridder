/// One card, loan or bank account. Typed in by hand for now; from Milestone 2
/// Plaid fills the same fields for linked accounts.
enum AccountType {
  checking('Checking', AccountKind.cash),
  savings('Savings', AccountKind.cash),
  creditCard('Credit card', AccountKind.card),
  personalLoan('Personal loan', AccountKind.loan),
  autoLoan('Auto loan', AccountKind.loan),
  otherLoan('Other loan', AccountKind.loan),
  investment('Investments', AccountKind.asset),
  property('Home, car or other asset', AccountKind.asset);

  const AccountType(this.label, this.kind);
  final String label;
  final AccountKind kind;

  static AccountType fromName(String? name) => values.firstWhere((t) => t.name == name, orElse: () => checking);
}

enum AccountKind {
  cash('Cash'),
  asset('Investments & property'),
  card('Credit cards'),
  loan('Loans');

  const AccountKind(this.label);
  final String label;
}

enum AccountSource { manual, plaid }

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.balanceCents,
    this.institution = '',
    this.mask = '',
    this.creditLimitCents,
    this.apr,
    this.minPaymentCents,
    this.dueDay,
    this.statementCloseDay,
    this.promoApr,
    this.promoEnds,
    this.deferredInterest = false,
    this.promoBalanceCents,
    this.prepaymentPenalty = false,
    this.source = AccountSource.manual,
    this.archived = false,
    this.updatedAt,
    this.itemId,
    this.plaidFields = const {},
    this.availableCents,
    this.lastStatementBalanceCents,
    this.hasPrepaymentPenalty,
    this.lastPaymentCents,
    this.lastPaymentDate,
    this.isOverdue = false,
  });

  final String id;
  final String name;
  final AccountType type;

  /// Cash accounts: money in the account. Investments and property: what
  /// it's worth. Cards and loans: amount owed, as a positive number.
  final int balanceCents;

  /// Bank or card issuer, e.g. "Chase".
  final String institution;

  /// Last 4 digits, if known.
  final String mask;

  /// Cards only.
  final int? creditLimitCents;

  /// Annual percentage rate, as a percent (24.99 means 24.99%).
  final double? apr;
  final int? minPaymentCents;

  /// Day of the month the payment is due, 1–31 (short months use their last
  /// day).
  final int? dueDay;

  /// Cards only: day of the month the statement closes.
  final int? statementCloseDay;

  /// Cards only: a promotional rate (often 0%) and when it ends.
  final double? promoApr;
  final DateTime? promoEnds;

  /// Cards only: the promo charges all back interest if not paid off in time.
  final bool deferredInterest;

  /// Part of the balance on the promo rate; null = all of it.
  final int? promoBalanceCents;

  /// Set by the person on a loan: paying early costs a fee.
  final bool prepaymentPenalty;

  final AccountSource source;
  final bool archived;
  final DateTime? updatedAt;

  // Filled by the server for linked accounts; never written by the app.

  /// The Plaid connection (bank login) this account came from.
  final String? itemId;

  /// Fields the bank supplied, e.g. {'balanceCents', 'apr'}. The app shows
  /// them read-only, since the next sync would overwrite an edit.
  final Set<String> plaidFields;

  /// Cash accounts: what can be spent now (balance minus pending).
  final int? availableCents;

  /// Cards: the last statement's balance. Paying this avoids interest.
  final int? lastStatementBalanceCents;

  /// From the bank (read-only): mortgage prepayment penalty, last payment,
  /// and whether a payment is late.
  final bool? hasPrepaymentPenalty;
  final int? lastPaymentCents;
  final DateTime? lastPaymentDate;
  final bool isOverdue;

  /// Paying more than the minimum would cost a fee.
  bool get hasPenalty => hasPrepaymentPenalty ?? prepaymentPenalty;

  bool get isLinked => source == AccountSource.plaid;
  bool fromBank(String field) => plaidFields.contains(field);

  AccountKind get kind => type.kind;
  bool get isDebt => kind == AccountKind.card || kind == AccountKind.loan;
  bool get isAsset => kind == AccountKind.asset;
  bool get isCard => kind == AccountKind.card;
  bool get isLoan => kind == AccountKind.loan;

  /// Card balance as a share of its limit (0.42 = 42%), or null without a
  /// limit.
  double? get utilization {
    final limit = creditLimitCents;
    if (!isCard || limit == null || limit <= 0) return null;
    return balanceCents / limit;
  }

  /// Promo rate still running on [today]?
  bool promoActive(DateTime today) {
    final ends = promoEnds;
    return promoApr != null && ends != null && !ends.isBefore(_dateOnly(today));
  }

  /// Name with the last 4 digits, e.g. "Freedom ··1234".
  String get displayName => mask.isEmpty ? name : '$name ··$mask';

  Account copyWith({String? id, String? name, AccountType? type, int? balanceCents, bool? archived}) => Account(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    balanceCents: balanceCents ?? this.balanceCents,
    institution: institution,
    mask: mask,
    creditLimitCents: creditLimitCents,
    apr: apr,
    minPaymentCents: minPaymentCents,
    dueDay: dueDay,
    statementCloseDay: statementCloseDay,
    promoApr: promoApr,
    promoEnds: promoEnds,
    deferredInterest: deferredInterest,
    promoBalanceCents: promoBalanceCents,
    prepaymentPenalty: prepaymentPenalty,
    source: source,
    archived: archived ?? this.archived,
    updatedAt: updatedAt,
    itemId: itemId,
    plaidFields: plaidFields,
    availableCents: availableCents,
    lastStatementBalanceCents: lastStatementBalanceCents,
    hasPrepaymentPenalty: hasPrepaymentPenalty,
    lastPaymentCents: lastPaymentCents,
    lastPaymentDate: lastPaymentDate,
    isOverdue: isOverdue,
  );

  /// What the app writes, merged into the document so the server's own
  /// fields (itemId, plaidFields, ...) stay.
  Map<String, Object?> toMap() => {
    'name': name,
    'type': type.name,
    'balanceCents': balanceCents,
    'institution': institution,
    'mask': mask,
    'creditLimitCents': creditLimitCents,
    'apr': apr,
    'minPaymentCents': minPaymentCents,
    'dueDay': dueDay,
    'statementCloseDay': statementCloseDay,
    'promoApr': promoApr,
    'promoEnds': promoEnds == null ? null : _dateKey(promoEnds!),
    'deferredInterest': deferredInterest,
    'promoBalanceCents': promoBalanceCents,
    'prepaymentPenalty': prepaymentPenalty,
    'source': source.name,
    'archived': archived,
    'updatedAt': updatedAt?.millisecondsSinceEpoch,
  };

  factory Account.fromMap(String id, Map<String, Object?> m) => Account(
    id: id,
    name: (m['name'] as String?) ?? 'Account',
    type: AccountType.fromName(m['type'] as String?),
    balanceCents: _int(m['balanceCents']) ?? 0,
    institution: (m['institution'] as String?) ?? '',
    mask: (m['mask'] as String?) ?? '',
    creditLimitCents: _int(m['creditLimitCents']),
    apr: _double(m['apr']),
    minPaymentCents: _int(m['minPaymentCents']),
    dueDay: _int(m['dueDay']),
    statementCloseDay: _int(m['statementCloseDay']),
    promoApr: _double(m['promoApr']),
    promoEnds: _parseDateKey(m['promoEnds'] as String?),
    deferredInterest: (m['deferredInterest'] as bool?) ?? false,
    promoBalanceCents: _int(m['promoBalanceCents']),
    prepaymentPenalty: (m['prepaymentPenalty'] as bool?) ?? false,
    source: m['source'] == 'plaid' ? AccountSource.plaid : AccountSource.manual,
    archived: (m['archived'] as bool?) ?? false,
    updatedAt: _int(m['updatedAt']) == null ? null : DateTime.fromMillisecondsSinceEpoch(_int(m['updatedAt'])!),
    itemId: m['itemId'] as String?,
    plaidFields: {for (final f in (m['plaidFields'] as List?) ?? const []) f as String},
    availableCents: _int(m['availableCents']),
    lastStatementBalanceCents: _int(m['lastStatementBalanceCents']),
    hasPrepaymentPenalty: m['hasPrepaymentPenalty'] as bool?,
    lastPaymentCents: _int(m['lastPaymentCents']),
    lastPaymentDate: _parseDateKey(m['lastPaymentDate'] as String?),
    isOverdue: (m['isOverdue'] as bool?) ?? false,
  );
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Dates are stored as "2027-03-31" so time zones can't shift them a day.
String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _parseDateKey(String? s) {
  if (s == null) return null;
  final parts = s.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

int? _int(Object? v) => v is num ? v.toInt() : null;
double? _double(Object? v) => v is num ? v.toDouble() : null;
