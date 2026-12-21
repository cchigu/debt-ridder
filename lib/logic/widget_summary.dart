import 'package:intl/intl.dart';

import 'bill_calendar.dart';
import 'budget.dart';
import 'forecast.dart';
import 'money.dart';
import 'reminders.dart';
import 'summary.dart';

/// What the home-screen widget shows, as ready-to-draw text.
class WidgetSummary {
  const WidgetSummary({
    required this.title,
    required this.amount,
    required this.perDay,
    required this.negative,
    required this.nextBill,
    required this.warning,
    required this.updated,
  });

  /// "Safe to spend until payday, Fri"
  final String title;

  /// "$420"
  final String amount;

  /// "about $35/day", or "".
  final String perDay;

  /// The amount is below zero (shown in red).
  final bool negative;

  /// "Rent $1,500 · Mon, Dec 28", or "No bills in the next 45 days".
  final String nextBill;

  /// "Checking may go below $0 on Mon, Dec 28", or "".
  final String warning;

  /// "Updated 9:12 AM"
  final String updated;

  Map<String, String> toMap() => {
    'title': title,
    'amount': amount,
    'perDay': perDay,
    'negative': negative ? '1' : '0',
    'nextBill': nextBill,
    'warning': warning,
    'updated': updated,
  };

  /// Everything but the time, to tell whether the widget needs redrawing.
  String get signature => [title, amount, perDay, negative, nextBill, warning].join('|');

  /// [items] are the calendar's bills and card or loan payments; the first
  /// unpaid one from today on is shown.
  factory WidgetSummary.of({
    required SafeToSpend? safe,
    required List<CalendarItem> items,
    required CashForecast? forecast,
    required DateTime now,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    String day(DateTime d) {
      final n = daysUntil(d, today);
      return n <= 0 ? 'today' : (n == 1 ? 'tomorrow' : DateFormat('EEE, MMM d').format(d));
    }

    final next = items.where((i) => !i.paid && !i.date.isBefore(today)).firstOrNull;
    final short = forecast?.firstShort;
    return WidgetSummary(
      title: safe == null
          ? 'Debt Ridder'
          : 'Safe to spend ${safe.untilPayday ? 'until payday, ${day(safe.until)}' : 'this month'}',
      amount: safe == null ? 'Add a checking account' : formatCents(safe.safeCents, showCents: false),
      perDay: safe != null && safe.perDayCents > 0
          ? 'about ${formatCents(safe.perDayCents, showCents: false)}/day'
          : '',
      negative: (safe?.safeCents ?? 0) < 0,
      nextBill: next == null
          ? 'No bills in the next 45 days'
          : 'Next: ${next.name} ${next.estimate ? '~' : ''}${formatCents(next.cents, showCents: false)} · ${day(next.date)}',
      warning: short != null && daysUntil(short, today) <= overdraftNoticeDays
          ? 'Checking may go below \$0 ${daysUntil(short, today) <= 1 ? day(short) : 'on ${day(short)}'}'
          : '',
      updated: 'Updated ${DateFormat.jm().format(now)}',
    );
  }
}
