import '../models/account.dart';

/// Totals for the Home screen, from the accounts that aren't archived.
class Summary {
  Summary._({
    required this.cashCents,
    required this.assetCents,
    required this.cardDebtCents,
    required this.loanDebtCents,
    required this.cardLimitCents,
    required this.limitedCardBalanceCents,
    required this.minimumsCents,
    required this.upcoming,
  });

  factory Summary.of(Iterable<Account> accounts, DateTime today) {
    var cash = 0, assets = 0, cards = 0, loans = 0, limits = 0, minimums = 0;
    var limitedCardBalances = 0;
    final upcoming = <DueItem>[];
    for (final a in accounts) {
      if (a.archived) continue;
      switch (a.kind) {
        case AccountKind.cash:
          cash += a.balanceCents;
        case AccountKind.asset:
          assets += a.balanceCents;
        case AccountKind.card:
          cards += a.balanceCents;
          final limit = a.creditLimitCents;
          if (limit != null && limit > 0) {
            limits += limit;
            limitedCardBalances += a.balanceCents;
          }
        case AccountKind.loan:
          loans += a.balanceCents;
      }
      if (a.isDebt && a.balanceCents > 0) {
        minimums += a.minPaymentCents ?? 0;
        final day = a.dueDay;
        if (day != null) {
          upcoming.add(DueItem(a, nextDueDate(day, today)));
        }
      }
    }
    upcoming.sort((x, y) => x.date.compareTo(y.date));
    return Summary._(
      cashCents: cash,
      assetCents: assets,
      cardDebtCents: cards,
      loanDebtCents: loans,
      cardLimitCents: limits,
      limitedCardBalanceCents: limitedCardBalances,
      minimumsCents: minimums,
      upcoming: upcoming,
    );
  }

  final int cashCents;

  /// Investments and property.
  final int assetCents;
  final int cardDebtCents;
  final int loanDebtCents;

  /// Sum of limits of cards that have one.
  final int cardLimitCents;

  /// Minimum payments due this month across cards and loans with a balance.
  final int minimumsCents;

  /// Cards and loans with a balance and a due day, soonest first.
  final List<DueItem> upcoming;

  /// Balances of just the cards that have a limit.
  final int limitedCardBalanceCents;

  int get debtCents => cardDebtCents + loanDebtCents;

  /// Cash and assets minus all debt.
  int get netCents => cashCents + assetCents - debtCents;

  /// Overall card balance as a share of overall limit, counting only cards
  /// with a limit. Null when no card has one.
  double? get utilization => cardLimitCents <= 0 ? null : limitedCardBalanceCents / cardLimitCents;
}

class DueItem {
  const DueItem(this.account, this.date);
  final Account account;
  final DateTime date;
}

/// The next date, on or after [today], that falls on day [dueDay] of a month.
/// Months shorter than [dueDay] use their last day (due on the 31st → Feb 28).
DateTime nextDueDate(int dueDay, DateTime today) {
  final day = dueDay.clamp(1, 31);
  final t = DateTime(today.year, today.month, today.day);
  final thisMonth = DateTime(t.year, t.month, _clampDay(t.year, t.month, day));
  if (!thisMonth.isBefore(t)) return thisMonth;
  final ny = t.month == 12 ? t.year + 1 : t.year;
  final nm = t.month == 12 ? 1 : t.month + 1;
  return DateTime(ny, nm, _clampDay(ny, nm, day));
}

int _clampDay(int year, int month, int day) {
  final last = DateTime(year, month + 1, 0).day;
  return day > last ? last : day;
}

/// Whole days from [today] to [date] (0 = today).
int daysUntil(DateTime date, DateTime today) {
  final a = DateTime.utc(today.year, today.month, today.day);
  final b = DateTime.utc(date.year, date.month, date.day);
  return b.difference(a).inDays;
}

/// How a credit-use share reads: under 10% is great, under 30% is fine.
enum UtilizationLevel { good, ok, high }

UtilizationLevel utilizationLevel(double u) =>
    u < 0.10 ? UtilizationLevel.good : (u < 0.30 ? UtilizationLevel.ok : UtilizationLevel.high);
