import '../logic/monthly.dart';

/// A monthly limit for one category, stored at
/// users/{uid}/budgets/{categoryId}.
class Budget {
  const Budget({
    required this.categoryId,
    required this.limitCents,
    this.rollover = false,
    this.since,
    this.carryInCents = 0,
  });

  final String categoryId;

  /// Per month, positive.
  final int limitCents;

  /// Unspent money (or overspending) carries into next month.
  final bool rollover;

  /// The month the current limit and rollover setting started. Months
  /// before it are summed up in [carryInCents], so changing the limit
  /// doesn't rewrite the past.
  final Month? since;

  /// What had carried over by the start of [since].
  final int carryInCents;

  Map<String, Object?> toMap() => {
    'limitCents': limitCents,
    'rollover': rollover,
    'since': since?.toString(),
    'carryInCents': carryInCents,
  };

  factory Budget.fromMap(String id, Map<String, Object?> m) => Budget(
    categoryId: id,
    limitCents: (m['limitCents'] as num?)?.toInt() ?? 0,
    rollover: (m['rollover'] as bool?) ?? false,
    since: parseMonth(m['since'] as String?),
    carryInCents: (m['carryInCents'] as num?)?.toInt() ?? 0,
  );
}

/// "2026-12" → Month(2026, 12).
Month? parseMonth(String? s) {
  final m = s == null ? null : RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s);
  return m == null ? null : Month(int.parse(m.group(1)!), int.parse(m.group(2)!));
}

/// Choices saved with the account (users/{uid}.prefs), so they reach the
/// server too.
class UserPrefs {
  const UserPrefs({this.everyDollar = false, this.budgetAlerts = false, this.utcOffsetMinutes});

  /// Give every dollar a job: budget all expected income.
  final bool everyDollar;

  /// Phone notifications at 80% and 100% of a budget.
  final bool budgetAlerts;

  /// The phone's time zone, so the server knows when a month starts.
  final int? utcOffsetMinutes;

  UserPrefs copyWith({bool? everyDollar, bool? budgetAlerts, int? utcOffsetMinutes}) => UserPrefs(
    everyDollar: everyDollar ?? this.everyDollar,
    budgetAlerts: budgetAlerts ?? this.budgetAlerts,
    utcOffsetMinutes: utcOffsetMinutes ?? this.utcOffsetMinutes,
  );

  Map<String, Object?> toMap() => {
    'everyDollar': everyDollar,
    'budgetAlerts': budgetAlerts,
    'utcOffsetMinutes': utcOffsetMinutes,
  };

  factory UserPrefs.fromMap(Map<String, Object?>? m) => UserPrefs(
    everyDollar: (m?['everyDollar'] as bool?) ?? false,
    budgetAlerts: (m?['budgetAlerts'] as bool?) ?? false,
    utcOffsetMinutes: (m?['utcOffsetMinutes'] as num?)?.toInt(),
  );
}
