import 'bills.dart';
import 'debt_plan.dart';

enum DueKind { bill, subscription, debt }

/// One thing on the bill calendar: a charge that posted, one that's
/// expected, or a card or loan payment due.
class CalendarItem {
  const CalendarItem({
    required this.date,
    required this.name,
    required this.cents,
    required this.kind,
    required this.paid,
    this.bill,
    this.debt,
    this.estimate = false,
  });

  final DateTime date;
  final String name;

  /// Positive.
  final int cents;
  final DueKind kind;

  /// Already charged (a bill) or paid (a card or loan).
  final bool paid;
  final Bill? bill;
  final DebtRow? debt;

  /// The amount varies, so this is a guess.
  final bool estimate;
}

/// Everything due or charged from [from] through [to], by date. Card and
/// loan payments come from this cycle's plan.
List<CalendarItem> calendarItems({
  required BillPlan bills,
  required DebtPlan? debts,
  required DateTime from,
  required DateTime to,
}) {
  final out = <CalendarItem>[];
  bool inRange(DateTime d) => !d.isBefore(from) && !d.isAfter(to);
  for (final b in bills.bills) {
    final kind = b.subscription ? DueKind.subscription : DueKind.bill;
    for (final c in b.charges) {
      if (c.date.isBefore(from)) break;
      if (inRange(c.date)) {
        out.add(CalendarItem(date: c.date, name: b.name, cents: c.cents, kind: kind, paid: true, bill: b));
      }
    }
    if (!b.active) continue;
    for (final d in b.dueBetween(from, to)) {
      out.add(
        CalendarItem(
          date: d,
          name: b.name,
          cents: b.amountCents,
          kind: kind,
          paid: false,
          bill: b,
          estimate: b.variable,
        ),
      );
    }
  }
  for (final r in debts?.rows ?? const <DebtRow>[]) {
    final d = r.due;
    if (d == null || !inRange(d) || r.plannedCents <= 0) continue;
    out.add(
      CalendarItem(
        date: d,
        name: r.account.name,
        cents: r.done ? r.plannedCents : r.leftCents,
        kind: DueKind.debt,
        paid: r.done,
        debt: r,
      ),
    );
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return out;
}
