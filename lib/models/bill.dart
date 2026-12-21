import 'transaction.dart' show dayKey, parseDay;

/// How often a bill or subscription is charged.
enum BillCycle {
  weekly('Every week', 7, 52 / 12),
  biweekly('Every 2 weeks', 14, 26 / 12),
  monthly('Every month', 30, 1),
  quarterly('Every 3 months', 91, 1 / 3),
  yearly('Every year', 365, 1 / 12);

  const BillCycle(this.label, this.days, this.perMonth);
  final String label;

  /// About how many days apart charges are.
  final int days;

  /// Charges per month, on average.
  final double perMonth;

  /// Months between charges; 0 for weekly and biweekly.
  int get months => switch (this) {
    monthly => 1,
    quarterly => 3,
    yearly => 12,
    _ => 0,
  };

  /// The charge after [d], keeping [day] of the month for monthly and longer
  /// cycles (clamped to short months).
  DateTime after(DateTime d, {int? day}) {
    if (months == 0) return DateTime(d.year, d.month, d.day + days);
    final base = DateTime(d.year, d.month + months);
    final dim = DateTime(base.year, base.month + 1, 0).day;
    final want = day ?? d.day;
    return DateTime(base.year, base.month, want > dim ? dim : want);
  }

  static BillCycle? fromName(String? s) => values.where((c) => c.name == s).firstOrNull;
}

/// The person's changes to a recurring charge the app found, or a bill they
/// added by hand. Stored at users/{uid}/bills/{key}.
class BillOverride {
  const BillOverride({
    required this.key,
    this.name,
    this.cycle,
    this.amountCents,
    this.ignored = false,
    this.subscription,
    this.toCancel = false,
    this.cancelSince,
    this.cancelUrl,
    this.manual = false,
    this.nextDue,
    this.categoryId,
    this.remind = true,
  });

  /// The bill's merchant key (see merchantKey in logic/bills.dart), or
  /// "manual_…" for one added by hand.
  final String key;
  final String? name;
  final BillCycle? cycle;

  /// What a charge usually is (positive).
  final int? amountCents;

  /// "Not a bill": the app guessed wrong.
  final bool ignored;

  /// Null: the app decides.
  final bool? subscription;

  /// On the cancel list.
  final bool toCancel;

  /// When it went on the cancel list; charges after this mean it's still
  /// active.
  final DateTime? cancelSince;
  final String? cancelUrl;

  /// Added by hand (rent paid by check, a bill from an account that isn't
  /// linked). Needs [cycle], [amountCents] and [nextDue].
  final bool manual;

  /// For a manual bill: one due date; the rest follow from [cycle].
  final DateTime? nextDue;
  final String? categoryId;

  /// Phone reminder before it's due.
  final bool remind;

  bool get isEmpty =>
      !manual &&
      name == null &&
      cycle == null &&
      amountCents == null &&
      !ignored &&
      subscription == null &&
      !toCancel &&
      cancelUrl == null &&
      categoryId == null &&
      remind;

  BillOverride copyWith({
    String? name,
    BillCycle? cycle,
    int? amountCents,
    bool? ignored,
    bool? subscription,
    bool? toCancel,
    DateTime? cancelSince,
    String? cancelUrl,
    DateTime? nextDue,
    String? categoryId,
    bool? remind,
    bool clearName = false,
    bool clearAmount = false,
    bool clearCycle = false,
    bool clearUrl = false,
  }) => BillOverride(
    key: key,
    name: clearName ? null : name ?? this.name,
    cycle: clearCycle ? null : cycle ?? this.cycle,
    amountCents: clearAmount ? null : amountCents ?? this.amountCents,
    ignored: ignored ?? this.ignored,
    subscription: subscription ?? this.subscription,
    toCancel: toCancel ?? this.toCancel,
    cancelSince: (toCancel ?? this.toCancel) ? cancelSince ?? this.cancelSince : null,
    cancelUrl: clearUrl ? null : cancelUrl ?? this.cancelUrl,
    manual: manual,
    nextDue: nextDue ?? this.nextDue,
    categoryId: categoryId ?? this.categoryId,
    remind: remind ?? this.remind,
  );

  Map<String, Object?> toMap() => {
    'name': name,
    'cycle': cycle?.name,
    'amountCents': amountCents,
    'ignored': ignored,
    'subscription': subscription,
    'toCancel': toCancel,
    'cancelSince': cancelSince == null ? null : dayKey(cancelSince!),
    'cancelUrl': cancelUrl,
    'manual': manual,
    'nextDue': nextDue == null ? null : dayKey(nextDue!),
    'categoryId': categoryId,
    'remind': remind,
  };

  factory BillOverride.fromMap(String key, Map<String, Object?> m) {
    String? text(String k) => (m[k] as String?)?.trim().isEmpty ?? true ? null : (m[k] as String).trim();
    return BillOverride(
      key: key,
      name: text('name'),
      cycle: BillCycle.fromName(m['cycle'] as String?),
      amountCents: (m['amountCents'] as num?)?.toInt(),
      ignored: (m['ignored'] as bool?) ?? false,
      subscription: m['subscription'] as bool?,
      toCancel: (m['toCancel'] as bool?) ?? false,
      cancelSince: parseDay(m['cancelSince'] as String?),
      cancelUrl: text('cancelUrl'),
      manual: (m['manual'] as bool?) ?? false,
      nextDue: parseDay(m['nextDue'] as String?),
      categoryId: text('categoryId'),
      remind: (m['remind'] as bool?) ?? true,
    );
  }
}
