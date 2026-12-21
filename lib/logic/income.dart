import '../models/income_override.dart';
import '../models/transaction.dart';
import 'categorize.dart';

/// One deposit (same-day deposits from one source are added together).
class Payment {
  const Payment(this.date, this.cents, this.txnIds, {this.extra = false});

  final DateTime date;

  /// Positive.
  final int cents;
  final List<String> txnIds;

  /// Far from the usual amount (a bonus, an expense refund): left out of
  /// the schedule and the usual amount.
  final bool extra;
}

/// Somewhere money comes from: a job's paychecks, interest, benefits.
class IncomeSource {
  const IncomeSource({
    required this.key,
    required this.name,
    required this.categoryId,
    required this.payments,
    required this.detectedSchedule,
    required this.schedule,
    required this.typicalCents,
    required this.active,
    required this.nextPay,
    required this.monthlyCents,
    this.override,
    this.nextPayFrom,
  });

  /// Stable id for the source, from its name.
  final String key;
  final String name;
  final String categoryId;

  /// Newest first, from the last 12 months.
  final List<Payment> payments;
  final PaySchedule detectedSchedule;

  /// The person's choice if they made one, else [detectedSchedule].
  final PaySchedule schedule;
  final int typicalCents;

  /// Still paying: the last payment isn't long overdue.
  final bool active;

  /// When the next payment should land; null if there's no schedule or it
  /// stopped.
  final DateTime? nextPay;

  /// When pay comes anywhere in a window of days (the 1st–8th, say): the
  /// earliest it could come. [nextPay] is the latest, so plans don't count
  /// on it early. Null when it comes on one day.
  final DateTime? nextPayFrom;

  /// Expected per month; 0 when stopped, ignored or one-off.
  final int monthlyCents;
  final IncomeOverride? override;

  bool get ignored => override?.ignored ?? false;
  DateTime get lastPaid => payments.first.date;
  bool get counted => active && !ignored && monthlyCents > 0;
}

class IncomePlan {
  const IncomePlan(this.sources);

  /// Counted sources first, biggest first.
  final List<IncomeSource> sources;

  int get monthlyCents => sources.where((s) => s.counted).fold(0, (sum, s) => sum + s.monthlyCents);

  /// The soonest expected payment from a counted source.
  IncomeSource? get nextPaycheck {
    IncomeSource? best;
    for (final s in sources) {
      if (!s.counted || s.nextPay == null) continue;
      if (best == null || s.nextPay!.isBefore(best.nextPay!)) best = s;
    }
    return best;
  }

  IncomeSource? byKey(String key) => sources.where((s) => s.key == key).firstOrNull;
}

/// Finds income sources in the last 12 months of money coming in that is
/// in an income category, and works out each one's pay schedule.
IncomePlan detectIncome(
  Categorizer cz,
  Iterable<Txn> txns,
  DateTime today, {
  Map<String, IncomeOverride> overrides = const {},
}) {
  final day0 = DateTime(today.year, today.month, today.day);
  final since = DateTime(today.year - 1, today.month, today.day);
  final groups = <String, List<(Txn, int, String)>>{};
  for (final t in txns) {
    if (t.pending || t.date.isBefore(since)) continue;
    final ct = cz.of(t);
    for (final s in ct.splits) {
      if (!cz.isIncome(s.categoryId) || s.amountCents >= 0) continue;
      final key = incomeKey(ct.title, fallback: s.categoryId);
      groups.putIfAbsent(key, () => []).add((t, -s.amountCents, s.categoryId));
    }
  }

  final sources = <IncomeSource>[];
  for (final MapEntry(:key, value: list) in groups.entries) {
    final byDay = <DateTime, (int, List<String>)>{};
    for (final (t, cents, _) in list) {
      final (sum, ids) = byDay[t.date] ?? (0, <String>[]);
      byDay[t.date] = (sum + cents, [...ids, t.id]);
    }
    final all = [for (final e in byDay.entries) Payment(e.key, e.value.$1, e.value.$2)]
      ..sort((a, b) => b.date.compareTo(a.date));
    // Bonuses and expense refunds stand out from the usual amount.
    final usual = _median([for (final p in all.take(8)) p.cents]);
    bool isExtra(Payment p) => all.length >= 4 && (p.cents < usual * 0.6 || p.cents > usual * 1.6);
    final payments = [for (final p in all) isExtra(p) ? Payment(p.date, p.cents, p.txnIds, extra: true) : p];
    final regular = payments.where((p) => !p.extra).toList();
    // The newest transaction's name, so renames show up.
    list.sort((a, b) => b.$1.date.compareTo(a.$1.date));
    final o = overrides[key];
    final dates = [for (final p in regular) p.date];
    final detected = detectSchedule(dates);
    final schedule = o?.schedule ?? detected;
    final typical = o?.amountCents ?? _median([for (final p in regular.take(6)) p.cents]);
    final last = regular.first.date;
    final gapAllowed = schedule == PaySchedule.irregular ? 75 : schedule.days * 2 + 5;
    final active = day0.difference(last).inDays <= gapAllowed;

    int monthly;
    if (!active) {
      monthly = 0;
    } else if (schedule == PaySchedule.irregular) {
      // Average of the last 6 months, if it comes often enough to count on.
      final recent = payments.where((p) => day0.difference(p.date).inDays <= 183).toList();
      monthly = recent.length >= 3 ? (recent.fold(0, (s, p) => s + p.cents) / 6).round() : 0;
    } else {
      monthly = (typical * schedule.perMonth).round();
    }
    final next = active ? nextPayDate(schedule, dates, day0) : null;
    sources.add(
      IncomeSource(
        key: key,
        name: o?.name ?? cz.of(list.first.$1).title,
        categoryId: list.first.$3,
        payments: payments,
        detectedSchedule: detected,
        schedule: schedule,
        typicalCents: typical,
        active: active,
        nextPay: next,
        nextPayFrom: next == null ? null : payWindowStart(schedule, dates, next, day0),
        monthlyCents: monthly,
        override: o,
      ),
    );
  }
  sources.sort((a, b) {
    if (a.counted != b.counted) return a.counted ? -1 : 1;
    final m = b.monthlyCents.compareTo(a.monthlyCents);
    return m != 0 ? m : b.lastPaid.compareTo(a.lastPaid);
  });
  return IncomePlan(sources);
}

const _noise = {
  'des',
  'id',
  'indn',
  'ppd',
  'ccd',
  'web',
  'co',
  'ach',
  'dir',
  'dep',
  'direct',
  'deposit',
  'payroll',
  'pay',
  'payment',
  'the',
  'inc',
  'llc',
  'corp',
  'ltd',
  'from',
  'transfer',
  'credit',
  'online',
  'electronic',
};

/// "ACME CORP DES:PAYROLL ID:123 PPD" and "Acme Payroll 12/15" both → "acme".
String incomeKey(String title, {String fallback = 'income'}) {
  final words = title
      .toLowerCase()
      .replaceAll(RegExp('[^a-z]+'), ' ')
      .split(' ')
      .where((w) => w.length > 1 && !_noise.contains(w))
      .take(2)
      .toList();
  return words.isEmpty ? fallback : words.join('_');
}

/// The schedule that fits [dates] (newest first). Needs 3 payments.
PaySchedule detectSchedule(List<DateTime> dates) {
  if (dates.length < 3) return PaySchedule.irregular;
  final recent = dates.take(8).toList();
  final gaps = [for (var i = 0; i < recent.length - 1; i++) recent[i].difference(recent[i + 1]).inDays];
  final median = _median(gaps);
  bool allIn(int lo, int hi) => gaps.every((g) => g >= lo && g <= hi);
  if (median >= 6 && median <= 8 && allIn(5, 9)) return PaySchedule.weekly;
  final exact = gaps.where((g) => g == 14).length;
  if (allIn(12, 16) && exact >= gaps.length * 0.7) return PaySchedule.biweekly;
  // Twice a month, each in its own window of days (the 1st–8th and the
  // 15th–23rd, say). One odd gap (a missed or late paycheck) is allowed.
  final odd = gaps.where((g) => g < 6 || g > 25).length;
  if (median >= 12 && median <= 18 && odd <= (gaps.length >= 4 ? 1 : 0) && _payWindows(recent) != null) {
    return PaySchedule.semimonthly;
  }
  if (median >= 26 && median <= 34 && allIn(24, 37)) return PaySchedule.monthly;
  return PaySchedule.irregular;
}

/// Twice-a-month paydays split into their two windows of days of the month,
/// e.g. ([1, 3, 8], [15, 20, 23]); null if the days don't fall into two
/// windows of at most 10 days each.
(List<int>, List<int>)? _payWindows(List<DateTime> dates) {
  final sorted = [for (final d in dates.take(12)) d.day]..sort();
  if (sorted.length < 2) return null;
  var cut = 0, gap = -1;
  for (var i = 0; i < sorted.length - 1; i++) {
    if (sorted[i + 1] - sorted[i] > gap) {
      gap = sorted[i + 1] - sorted[i];
      cut = i + 1;
    }
  }
  if (gap < 5) return null;
  final early = sorted.sublist(0, cut), late = sorted.sublist(cut);
  if (early.last - early.first > 10 || late.last - late.first > 10) return null;
  return (early, late);
}

/// The earliest day the payment on [next] has come in its window, if that's
/// earlier (not before [today]); null when it comes on one day.
DateTime? payWindowStart(PaySchedule schedule, List<DateTime> dates, DateTime next, DateTime today) {
  if (schedule != PaySchedule.semimonthly && schedule != PaySchedule.monthly) return null;
  final List<int> window;
  if (schedule == PaySchedule.monthly) {
    window = [for (final d in dates.take(6)) d.day];
  } else {
    final w = _payWindows(dates.take(6).toList());
    if (w == null) return null;
    window = next.day > w.$1.last ? w.$2 : w.$1;
  }
  if (window.isEmpty) return null;
  final first = window.reduce((a, b) => a < b ? a : b);
  if (first >= next.day) return null;
  final from = DateTime(next.year, next.month, first);
  if (!from.isAfter(today)) return today.isBefore(next) ? today : null;
  return from;
}

/// The next expected payment after [today] (or today, if one is due and
/// hasn't come). [dates] newest first.
DateTime? nextPayDate(PaySchedule schedule, List<DateTime> dates, DateTime today) {
  if (dates.isEmpty) return null;
  final last = dates.first;
  switch (schedule) {
    case PaySchedule.irregular:
      return null;
    case PaySchedule.weekly:
    case PaySchedule.biweekly:
      var d = last;
      while (d.isBefore(today) || !d.isAfter(last)) {
        d = DateTime(d.year, d.month, d.day + schedule.days);
      }
      return d;
    case PaySchedule.semimonthly:
      return _nextTwiceMonthly(dates, today);
    case PaySchedule.monthly:
      final recent = dates.take(6).map((d) => d.day).toList();
      final days = [_median(recent)];
      // Paid a few days early (weekends) still counts as that payday.
      final after = DateTime(last.year, last.month, last.day + 10);
      final from = after.isAfter(today) ? after : today;
      for (var m = 0; m < 3; m++) {
        for (final day in days) {
          final base = DateTime(from.year, from.month + m);
          final dim = DateTime(base.year, base.month + 1, 0).day;
          final d = DateTime(base.year, base.month, day >= 28 ? dim : (day > dim ? dim : day));
          if (!d.isBefore(from)) return d;
        }
      }
      return null;
  }
}

/// Twice a month: the latest day each window's paycheck has come, after the
/// last one; the window the last one fell in isn't expected again that
/// month. A payday up to 3 days late is expected today.
DateTime? _nextTwiceMonthly(List<DateTime> dates, DateTime today) {
  final last = dates.first;
  final w = _payWindows(dates.take(6).toList());
  final List<int> days;
  final int lastWindow;
  if (w == null) {
    final d = last.day;
    days = d <= 15 ? [d, d + 15] : [d - 15, d];
    lastWindow = d <= 15 ? 0 : 1;
  } else {
    days = [w.$1.last, w.$2.last];
    lastWindow = last.day > w.$1.last ? 1 : 0;
  }
  DateTime on(int year, int month, int day) {
    final dim = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day >= 28 || day > dim ? dim : day);
  }

  for (var m = 0; m < 4; m++) {
    for (final (i, day) in days.indexed) {
      if (m == 0 && i <= lastWindow) continue;
      final d = on(last.year, last.month + m, day);
      if (!d.isAfter(last)) continue;
      if (d.isBefore(today)) {
        if (today.difference(d).inDays <= 3) return today;
        continue;
      }
      return d;
    }
  }
  return null;
}

int _median(List<int> values) {
  if (values.isEmpty) return 0;
  final s = [...values]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : ((s[mid - 1] + s[mid]) / 2).round();
}
