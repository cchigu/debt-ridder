enum PaySchedule {
  weekly('Every week', 7),
  biweekly('Every 2 weeks', 14),
  semimonthly('Twice a month', 15),
  monthly('Once a month', 30),
  irregular('No set schedule', 0);

  const PaySchedule(this.label, this.days);
  final String label;

  /// About how many days apart payments are; 0 when there's no schedule.
  final int days;

  /// Payments per month, on average.
  double get perMonth => switch (this) {
    weekly => 52 / 12,
    biweekly => 26 / 12,
    semimonthly => 2,
    monthly => 1,
    irregular => 0,
  };

  static PaySchedule? fromName(String? s) => values.where((p) => p.name == s).firstOrNull;
}

/// The person's corrections to an income source the app found, stored at
/// users/{uid}/incomeSources/{source key}.
class IncomeOverride {
  const IncomeOverride({required this.key, this.name, this.schedule, this.amountCents, this.ignored = false});

  final String key;
  final String? name;
  final PaySchedule? schedule;

  /// A usual paycheck, in cents (positive).
  final int? amountCents;

  /// Left out of expected income and the pay schedule.
  final bool ignored;

  bool get isEmpty => name == null && schedule == null && amountCents == null && !ignored;

  Map<String, Object?> toMap() => {
    'name': name,
    'schedule': schedule?.name,
    'amountCents': amountCents,
    'ignored': ignored,
  };

  factory IncomeOverride.fromMap(String key, Map<String, Object?> m) => IncomeOverride(
    key: key,
    name: (m['name'] as String?)?.trim().isEmpty ?? true ? null : (m['name'] as String).trim(),
    schedule: PaySchedule.fromName(m['schedule'] as String?),
    amountCents: (m['amountCents'] as num?)?.toInt(),
    ignored: (m['ignored'] as bool?) ?? false,
  );
}
