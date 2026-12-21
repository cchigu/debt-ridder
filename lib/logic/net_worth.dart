import '../models/account.dart';
import '../models/net_worth.dart';
import '../models/transaction.dart';
import 'monthly.dart';

/// What's owned and owed right now, from accounts that aren't archived.
NetWorthSnapshot currentNetWorth(Iterable<Account> accounts, DateTime now) {
  var cash = 0, assets = 0, cards = 0, loans = 0;
  for (final a in accounts) {
    if (a.archived) continue;
    switch (a.kind) {
      case AccountKind.cash:
        cash += a.balanceCents;
      case AccountKind.asset:
        assets += a.balanceCents;
      case AccountKind.card:
        cards += a.balanceCents;
      case AccountKind.loan:
        loans += a.balanceCents;
    }
  }
  return NetWorthSnapshot(
    month: Month.of(now),
    cashCents: cash,
    assetCents: assets,
    cardCents: cards,
    loanCents: loans,
    updatedAt: now,
  );
}

/// One month of net worth.
class NetWorthPoint {
  const NetWorthPoint(this.snapshot, {required this.estimated});

  final NetWorthSnapshot snapshot;

  /// Worked back from today's balances and the transactions since, because
  /// the app wasn't opened that month.
  final bool estimated;

  Month get month => snapshot.month;
  int get netCents => snapshot.netCents;
}

class NetWorthHistory {
  const NetWorthHistory(this.points);

  /// Oldest first; the last one is now.
  final List<NetWorthPoint> points;

  NetWorthPoint get now => points.last;
  bool get anyEstimated => points.any((p) => p.estimated);

  /// The change since [months] months ago, or null without that month.
  int? changeSince(int months) {
    final i = points.length - 1 - months;
    if (months <= 0 || i < 0) return null;
    return now.netCents - points[i].netCents;
  }

  /// The last [count] months (fewer with less history).
  NetWorthHistory last(int count) =>
      NetWorthHistory(points.length <= count ? points : points.sublist(points.length - count));
}

/// Net worth for each month from the oldest saved month or transaction
/// (up to [months] months back) through this month. Months the app saved
/// use what it saw then; the rest are estimated by undoing the transactions
/// since that month's end. Investments and property without transactions
/// stay at today's value in estimates.
NetWorthHistory netWorthHistory({
  required List<Account> accounts,
  required Iterable<Txn> txns,
  required Map<String, NetWorthSnapshot> snapshots,
  required DateTime today,
  int months = 24,
}) {
  final thisMonth = Month.of(today);
  final open = accounts.where((a) => !a.archived).toList();
  final byId = {for (final a in open) a.id: a};

  Month? first;
  for (final s in snapshots.values) {
    if (first == null || s.month.compareTo(first) < 0) first = s.month;
  }
  final posted = [
    for (final x in txns)
      if (!x.pending && byId.containsKey(x.accountId)) x,
  ]..sort((a, b) => b.date.compareTo(a.date));
  if (posted.isNotEmpty) {
    final m = Month.of(posted.last.date);
    if (first == null || m.compareTo(first) < 0) first = m;
  }
  final oldest = thisMonth.plus(-(months - 1));
  if (first == null || first.compareTo(thisMonth) > 0) first = thisMonth;
  if (first.compareTo(oldest) < 0) first = oldest;

  // Walk back from today: each month's end balance = today's balance with
  // the later transactions undone.
  final balances = {for (final a in open) a.id: a.balanceCents};
  final points = <NetWorthPoint>[NetWorthPoint(currentNetWorth(open, today), estimated: false)];
  var i = 0;
  for (var m = thisMonth.plus(-1); m.compareTo(first) >= 0; m = m.plus(-1)) {
    final cutoff = m.end;
    while (i < posted.length && !posted[i].date.isBefore(cutoff)) {
      final x = posted[i++];
      final a = byId[x.accountId]!;
      // Money out lowered a cash balance and raised what's owed on a card.
      balances[a.id] = balances[a.id]! + (a.isDebt ? -x.amountCents : x.amountCents);
    }
    final saved = snapshots[m.toString()];
    if (saved != null) {
      points.add(NetWorthPoint(saved, estimated: false));
      continue;
    }
    var cash = 0, assets = 0, cards = 0, loans = 0;
    for (final a in open) {
      final b = balances[a.id]!;
      switch (a.kind) {
        case AccountKind.cash:
          cash += b;
        case AccountKind.asset:
          assets += b;
        case AccountKind.card:
          cards += b < 0 ? 0 : b;
        case AccountKind.loan:
          loans += b < 0 ? 0 : b;
      }
    }
    points.add(
      NetWorthPoint(
        NetWorthSnapshot(month: m, cashCents: cash, assetCents: assets, cardCents: cards, loanCents: loans),
        estimated: true,
      ),
    );
  }
  return NetWorthHistory(points.reversed.toList());
}
