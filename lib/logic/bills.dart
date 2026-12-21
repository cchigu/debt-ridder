import '../models/bill.dart';
import '../models/transaction.dart';
import 'categorize.dart';
import 'income.dart' show incomeKey;

/// Categories where a bill's amount can change from month to month
/// (electricity, water, a phone bill with extras).
const variableBillCategories = {'housing', 'utilities', 'insurance', 'phone_internet', 'health'};

/// Categories that are bills rather than subscriptions.
const _billCategories = {'housing', 'utilities', 'insurance', 'phone_internet', 'health', 'car'};

/// Words in card descriptions that don't name the merchant, on top of the
/// ones income keys skip.
const _merchantNoise = {
  'com',
  'www',
  'net',
  'debit',
  'pmt',
  'purchase',
  'pos',
  'recurring',
  'usa',
  'us',
  'autopay',
  'auto',
  'bill',
  'sq',
  'tst',
  'paypal',
};

/// US state codes, which banks add after the merchant ("NETFLIX.COM CA").
const _states = {
  'al',
  'ak',
  'az',
  'ar',
  'ca',
  'co',
  'ct',
  'de',
  'fl',
  'ga',
  'hi',
  'id',
  'il',
  'in',
  'ia',
  'ks',
  'ky',
  'la',
  'me',
  'md',
  'ma',
  'mi',
  'mn',
  'ms',
  'mo',
  'mt',
  'ne',
  'nv',
  'nh',
  'nj',
  'nm',
  'ny',
  'nc',
  'nd',
  'oh',
  'ok',
  'or',
  'pa',
  'ri',
  'sc',
  'sd',
  'tn',
  'tx',
  'ut',
  'vt',
  'va',
  'wa',
  'wv',
  'wi',
  'wy',
  'dc',
};

/// Stable id for a merchant: "NETFLIX.COM 866-579 CA" and "Netflix" →
/// "netflix". The server has a copy (functions/src/bills.ts).
String merchantKey(String title) {
  final words = title
      .toLowerCase()
      .replaceAll(RegExp('[^a-z]+'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty && !_merchantNoise.contains(w))
      .toList();
  final kept = [
    for (final (i, w) in words.indexed)
      if (i == 0 || !_states.contains(w)) w,
  ];
  return incomeKey(kept.join(' '), fallback: 'charge');
}

/// One charge (same-day charges from one merchant added together).
class Charge {
  const Charge(this.date, this.cents, this.txnIds, this.accountId);

  final DateTime date;

  /// Positive.
  final int cents;
  final List<String> txnIds;
  final String accountId;
}

/// The schedule that fits [dates] (newest first), or null if the charges
/// don't repeat on one. Needs three charges, or two a year apart.
BillCycle? detectCycle(List<DateTime> dates) {
  if (dates.length < 2) return null;
  final recent = dates.take(8).toList();
  final gaps = [for (var i = 0; i < recent.length - 1; i++) recent[i].difference(recent[i + 1]).inDays];
  if (gaps.length == 1) return gaps.first >= 350 && gaps.first <= 380 ? BillCycle.yearly : null;
  final m = median(gaps);
  bool fits(int lo, int hi, int coreLo, int coreHi) {
    if (m < coreLo || m > coreHi) return false;
    final inside = gaps.where((g) => g >= lo && g <= hi).length;
    // One odd gap is fine (a charge moved by a weekend or a holiday) once
    // there are enough charges to see the pattern.
    return inside == gaps.length || (gaps.length >= 4 && inside >= gaps.length - 1);
  }

  if (fits(5, 9, 6, 8)) return BillCycle.weekly;
  if (fits(12, 17, 13, 15)) return BillCycle.biweekly;
  if (fits(24, 38, 27, 33)) return BillCycle.monthly;
  if (fits(80, 102, 85, 97)) return BillCycle.quarterly;
  if (fits(350, 380, 355, 375)) return BillCycle.yearly;
  return null;
}

/// A price change: the newest charge against the steady price before it.
class PriceChange {
  const PriceChange(this.fromCents, this.toCents, this.date);

  final int fromCents;
  final int toCents;
  final DateTime date;

  int get diffCents => toCents - fromCents;
  bool get isIncrease => diffCents > 0;
}

/// [amounts] newest first. The newest differs from a steady price (up to
/// three charges before it, all within 2% or 50¢) by at least 2% and 50¢.
/// The server has a copy of this (functions/src/bills.ts).
({int from, int to})? priceChange(List<int> amounts) {
  if (amounts.length < 3) return null;
  final before = amounts.skip(1).take(3).toList();
  final m = median(before);
  final tolerance = (m * 0.02).round() < 50 ? 50 : (m * 0.02).round();
  if (before.any((a) => (a - m).abs() > tolerance)) return null;
  final latest = amounts.first;
  if ((latest - m).abs() < tolerance) return null;
  return (from: m, to: latest);
}

/// A bill or subscription: found in the transactions, or added by hand.
class Bill {
  const Bill({
    required this.key,
    required this.name,
    required this.categoryId,
    required this.charges,
    required this.cycle,
    required this.amountCents,
    required this.variable,
    required this.active,
    required this.nextDue,
    required this.subscription,
    this.priceChange,
    this.override,
    this.looksCanceled = false,
  });

  final String key;
  final String name;
  final String categoryId;

  /// Newest first. Empty for a bill added by hand.
  final List<Charge> charges;
  final BillCycle cycle;

  /// What the next charge should be.
  final int amountCents;

  /// The amount changes from charge to charge (a utility bill).
  final bool variable;

  /// Still being charged: the last charge isn't long overdue.
  final bool active;

  /// When the next charge is expected; may be a few days ago if it hasn't
  /// posted yet. Null once it stopped.
  final DateTime? nextDue;
  final bool subscription;
  final PriceChange? priceChange;
  final BillOverride? override;

  /// On the cancel list, and an expected charge didn't come.
  final bool looksCanceled;

  bool get manual => override?.manual ?? false;
  bool get toCancel => override?.toCancel ?? false;
  bool get remind => override?.remind ?? true;
  DateTime? get lastCharged => charges.isEmpty ? null : charges.first.date;
  String? get accountId => charges.isEmpty ? null : charges.first.accountId;
  int get monthlyCents => active ? (amountCents * cycle.perMonth).round() : 0;
  int get yearlyCents => active ? (amountCents * cycle.perMonth * 12).round() : 0;

  /// The expected charge is past due and hasn't posted.
  bool isLate(DateTime today) => nextDue != null && nextDue!.isBefore(DateTime(today.year, today.month, today.day));

  /// Charged after it went on the cancel list.
  bool get chargedSinceCancel {
    final since = override?.cancelSince;
    return toCancel && since != null && lastCharged != null && lastCharged!.isAfter(since);
  }

  /// Due dates from [from] through [to] (inclusive), for the calendar.
  List<DateTime> dueBetween(DateTime from, DateTime to) {
    final d0 = nextDue;
    if (d0 == null) return const [];
    final out = <DateTime>[];
    final day = d0.day;
    for (var d = d0; !d.isAfter(to); d = cycle.after(d, day: day)) {
      if (!d.isBefore(from)) out.add(d);
      if (out.length > 60) break;
    }
    return out;
  }
}

class BillPlan {
  const BillPlan(this.bills);

  /// Active ones by next due date, then stopped ones.
  final List<Bill> bills;

  List<Bill> get active => bills.where((b) => b.active).toList();
  List<Bill> get subscriptions => active.where((b) => b.subscription).toList();
  List<Bill> get regular => active.where((b) => !b.subscription).toList();
  List<Bill> get stopped => bills.where((b) => !b.active && !b.manual).toList();
  List<Bill> get cancelList => bills.where((b) => b.toCancel).toList();

  int get monthlyCents => active.fold(0, (s, b) => s + b.monthlyCents);
  int get subscriptionsMonthlyCents => subscriptions.fold(0, (s, b) => s + b.monthlyCents);

  /// Price increases charged on or after [since], newest first.
  List<Bill> increasesSince(DateTime since) =>
      active
          .where((b) => b.priceChange != null && b.priceChange!.isIncrease && !b.priceChange!.date.isBefore(since))
          .toList()
        ..sort((a, b) => b.priceChange!.date.compareTo(a.priceChange!.date));

  /// Expected charges from [from] through [to], soonest first.
  List<({DateTime date, Bill bill})> dueBetween(DateTime from, DateTime to) {
    final out = [
      for (final b in active)
        for (final d in b.dueBetween(from, to)) (date: d, bill: b),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  Bill? byKey(String key) => bills.where((b) => b.key == key).firstOrNull;
}

/// Finds charges that repeat on a schedule in the last 13 months of
/// spending, and adds bills the person typed in.
BillPlan detectBills(
  Categorizer cz,
  Iterable<Txn> txns,
  DateTime today, {
  Map<String, BillOverride> overrides = const {},
}) {
  final t = DateTime(today.year, today.month, today.day);
  final since = DateTime(t.year - 1, t.month - 1, t.day);
  final groups = <String, List<(Txn, int, String, String)>>{};
  for (final x in txns) {
    if (x.pending || x.amountCents <= 0 || x.date.isBefore(since)) continue;
    final ct = cz.of(x);
    for (final s in ct.splits) {
      if (s.amountCents <= 0 || !cz.isSpending(s.categoryId) || s.categoryId == interestFeesId) continue;
      groups.putIfAbsent(merchantKey(ct.title), () => []).add((x, s.amountCents, s.categoryId, ct.title));
    }
  }

  final bills = <Bill>[];
  for (final MapEntry(:key, value: list) in groups.entries) {
    final o = overrides[key];
    if (o?.ignored ?? false) continue;
    final byDay = <DateTime, Charge>{};
    for (final (x, cents, _, _) in list) {
      final c = byDay[x.date];
      byDay[x.date] = Charge(x.date, (c?.cents ?? 0) + cents, [...?c?.txnIds, x.id], x.accountId);
    }
    final charges = byDay.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    list.sort((a, b) => b.$1.date.compareTo(a.$1.date));
    final categoryId = o?.categoryId ?? list.first.$3;
    final detected = detectCycle([for (final c in charges) c.date]);
    final cycle = o?.cycle ?? detected;
    if (cycle == null) continue;

    final amounts = [for (final c in charges.take(6)) c.cents];
    final m = median(amounts);
    final steady = amounts.where((a) => (a - m).abs() <= m * 0.03 || (a - m).abs() <= 100).length;
    final change = priceChange(amounts);
    final variableOk = variableBillCategories.contains(categoryId);
    // Steady prices are recurring anywhere; changing amounts only for
    // bills like utilities. Weekly and biweekly need a steady price, so
    // the same coffee shop every Monday isn't a bill unless it's the same
    // amount.
    final isSteady = steady >= amounts.length - 1 || change != null;
    final isVariableBill = variableOk && cycle.months > 0 && _countWithin(amounts, m, 0.6) >= amounts.length - 1;
    if (o == null && !(isSteady || isVariableBill)) continue;
    if (o == null && cycle.months == 0 && !isSteady) continue;

    final variable = !isSteady;
    final amount = o?.amountCents ?? (variable ? median(amounts.take(3).toList()) : charges.first.cents);
    final last = charges.first.date;
    final grace = cycle == BillCycle.yearly ? 30 : (cycle.days * 0.5).round() + 7;
    final active = t.difference(last).inDays <= cycle.days + grace;
    final anchorDay = median([for (final c in charges.take(3)) c.date.day]);
    final firstDue = cycle.after(last, day: cycle.months > 0 ? anchorDay : null);
    final since0 = o?.cancelSince;
    final canceled =
        (o?.toCancel ?? false) &&
        since0 != null &&
        !last.isAfter(since0) &&
        (!active || firstDue.isBefore(t.subtract(const Duration(days: 3))));
    DateTime? next;
    if (active) {
      next = cycle.after(last, day: cycle.months > 0 ? anchorDay : null);
      while (next!.isBefore(t.subtract(const Duration(days: 3)))) {
        next = cycle.after(next, day: cycle.months > 0 ? anchorDay : null);
      }
    }
    bills.add(
      Bill(
        key: key,
        name: o?.name ?? list.first.$4,
        categoryId: categoryId,
        charges: charges,
        cycle: cycle,
        amountCents: amount,
        variable: variable,
        active: active,
        nextDue: next,
        subscription: o?.subscription ?? !_billCategories.contains(categoryId),
        priceChange: change == null ? null : PriceChange(change.from, change.to, last),
        override: o,
        looksCanceled: canceled,
      ),
    );
  }

  for (final o in overrides.values) {
    if (!o.manual || o.ignored || o.cycle == null || o.amountCents == null || o.nextDue == null) continue;
    var next = o.nextDue!;
    final day = next.day;
    while (next.isBefore(t)) {
      next = o.cycle!.after(next, day: day);
    }
    bills.add(
      Bill(
        key: o.key,
        name: o.name ?? 'Bill',
        categoryId: o.categoryId ?? uncategorizedId,
        charges: const [],
        cycle: o.cycle!,
        amountCents: o.amountCents!,
        variable: false,
        active: true,
        nextDue: next,
        subscription: o.subscription ?? false,
        override: o,
      ),
    );
  }

  bills.sort((a, b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    final ad = a.nextDue ?? a.lastCharged ?? t, bd = b.nextDue ?? b.lastCharged ?? t;
    final c = a.active ? ad.compareTo(bd) : bd.compareTo(ad);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return BillPlan(bills);
}

int _countWithin(List<int> amounts, int m, double pct) => amounts.where((a) => (a - m).abs() <= m * pct).length;

int median(List<int> values) {
  if (values.isEmpty) return 0;
  final s = [...values]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : ((s[mid - 1] + s[mid]) / 2).round();
}

/// Where to cancel well-known subscriptions; others get a web search.
const _cancelPages = {
  'netflix': 'https://www.netflix.com/cancelplan',
  'spotify': 'https://www.spotify.com/account/subscription/',
  'hulu': 'https://secure.hulu.com/account',
  'disney': 'https://www.disneyplus.com/account/subscription',
  'max': 'https://auth.max.com/subscription',
  'hbo': 'https://auth.max.com/subscription',
  'paramount': 'https://www.paramountplus.com/account/',
  'peacock': 'https://www.peacocktv.com/account/plans',
  'youtube': 'https://www.youtube.com/paid_memberships',
  'google': 'https://play.google.com/store/account/subscriptions',
  'apple': 'https://apps.apple.com/account/subscriptions',
  'amazon': 'https://www.amazon.com/mc',
  'prime': 'https://www.amazon.com/mc',
  'audible': 'https://www.audible.com/account/overview',
  'adobe': 'https://account.adobe.com/plans',
  'microsoft': 'https://account.microsoft.com/services',
  'dropbox': 'https://www.dropbox.com/account/plan',
  'openai': 'https://chatgpt.com/#settings/Subscription',
  'chatgpt': 'https://chatgpt.com/#settings/Subscription',
  'siriusxm': 'https://care.siriusxm.com/',
  'planet': 'https://www.planetfitness.com/my-account',
};

/// The page to cancel [b]: the person's link, a known page, or a search.
Uri cancelLink(Bill b) {
  final own = b.override?.cancelUrl;
  if (own != null) {
    final u = Uri.tryParse(own.contains('://') ? own : 'https://$own');
    if (u != null && u.host.isNotEmpty) return u;
  }
  final first = b.key.split('_').first;
  final known = _cancelPages[first];
  if (known != null) return Uri.parse(known);
  return Uri.https('www.google.com', '/search', {'q': 'how to cancel ${b.name}'});
}
