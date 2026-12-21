import '../logic/monthly.dart';
import '../logic/payoff.dart';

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
  const UserPrefs({
    this.everyDollar = false,
    this.budgetAlerts = false,
    this.utcOffsetMinutes,
    this.debtMonthlyCents,
    this.debtStrategy = Strategy.avalanche,
    this.creditScoreMode = false,
    this.windfalls = const [],
  });

  /// Give every dollar a job: budget all expected income.
  final bool everyDollar;

  /// Phone notifications at 80% and 100% of a budget.
  final bool budgetAlerts;

  /// The phone's time zone, so the server knows when a month starts.
  final int? utcOffsetMinutes;

  /// What the person puts toward debt each month; null = the minimums.
  final int? debtMonthlyCents;
  final Strategy debtStrategy;

  /// Pay cards down to 30% of their limit before the statement closes.
  final bool creditScoreMode;

  /// One-time extra payments planned for later months.
  final List<Windfall> windfalls;

  UserPrefs copyWith({
    bool? everyDollar,
    bool? budgetAlerts,
    int? utcOffsetMinutes,
    int? debtMonthlyCents,
    Strategy? debtStrategy,
    bool? creditScoreMode,
    List<Windfall>? windfalls,
  }) => UserPrefs(
    everyDollar: everyDollar ?? this.everyDollar,
    budgetAlerts: budgetAlerts ?? this.budgetAlerts,
    utcOffsetMinutes: utcOffsetMinutes ?? this.utcOffsetMinutes,
    debtMonthlyCents: debtMonthlyCents ?? this.debtMonthlyCents,
    debtStrategy: debtStrategy ?? this.debtStrategy,
    creditScoreMode: creditScoreMode ?? this.creditScoreMode,
    windfalls: windfalls ?? this.windfalls,
  );

  Map<String, Object?> toMap() => {
    'everyDollar': everyDollar,
    'budgetAlerts': budgetAlerts,
    'utcOffsetMinutes': utcOffsetMinutes,
    'debtMonthlyCents': debtMonthlyCents,
    'debtStrategy': debtStrategy.name,
    'creditScoreMode': creditScoreMode,
    'windfalls': [for (final w in windfalls) w.toMap()],
  };

  factory UserPrefs.fromMap(Map<String, Object?>? m) => UserPrefs(
    everyDollar: (m?['everyDollar'] as bool?) ?? false,
    budgetAlerts: (m?['budgetAlerts'] as bool?) ?? false,
    utcOffsetMinutes: (m?['utcOffsetMinutes'] as num?)?.toInt(),
    debtMonthlyCents: (m?['debtMonthlyCents'] as num?)?.toInt(),
    debtStrategy: Strategy.fromName(m?['debtStrategy'] as String?),
    creditScoreMode: (m?['creditScoreMode'] as bool?) ?? false,
    windfalls: [for (final w in (m?['windfalls'] as List?) ?? const []) ?Windfall.fromMap(w)],
  );
}
