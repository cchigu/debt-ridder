import 'bills.dart';
import 'credit_score.dart';
import 'debt_plan.dart';
import 'forecast.dart';
import 'money.dart';

/// Notification payload that opens the credit score entry.
const addScorePayload = 'addCreditScore';

/// One phone reminder.
class Reminder {
  const Reminder({required this.id, required this.at, required this.title, required this.body, this.payload});

  /// Stable for the same bill and due date, so rescheduling replaces it.
  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// What tapping it opens (see `app_requests.dart`); null = the app.
  final String? payload;

  String get signature => '$id@${at.toIso8601String()}|$title|$body|$payload';
}

/// The hour reminders go off.
const reminderHour = 9;

/// Reminders for the next [days] days: bills and subscriptions (not weekly
/// ones), and this cycle's card and loan payments that aren't paid yet.
/// [daysBefore] = 0 reminds on the due day.
List<Reminder> buildReminders({
  required BillPlan bills,
  required DebtPlan? debts,
  required DateTime now,
  int daysBefore = 2,
  int days = 45,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(today.year, today.month, today.day + days);
  final out = <Reminder>[];

  DateTime? when(DateTime due) {
    final at = DateTime(due.year, due.month, due.day - daysBefore, reminderHour);
    return at.isAfter(now) ? at : null;
  }

  String whenText(DateTime due) => switch (daysBefore) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'in $daysBefore days',
  };

  for (final (date: due, :bill) in bills.dueBetween(today, end)) {
    if (!bill.remind || bill.cycle.months == 0 || bill.looksCanceled) continue;
    final at = when(due);
    if (at == null) continue;
    final amount = '${bill.variable ? 'about ' : ''}${formatCents(bill.amountCents)}';
    out.add(
      Reminder(
        id: _id('bill:${bill.key}:${due.year}-${due.month}-${due.day}'),
        at: at,
        title: '${bill.name} is due ${whenText(due)}',
        body: bill.toCancel
            ? '$amount. It\'s on your cancel list: cancel before it charges.'
            : '$amount${bill.manual ? '' : ' will be charged'}.',
      ),
    );
  }

  for (final r in debts?.rows ?? const <DebtRow>[]) {
    final due = r.payBy ?? r.due;
    if (due == null || r.done || r.leftCents <= 0 || due.isAfter(end)) continue;
    final at = when(due);
    if (at == null) continue;
    out.add(
      Reminder(
        id: _id('debt:${r.account.id}:${due.year}-${due.month}-${due.day}'),
        at: at,
        title: 'Pay ${formatCents(r.leftCents)} on ${r.account.name} ${whenText(due)}',
        body: r.payBy != null
            ? 'Before the statement closes, so a lower balance is reported. Pay it in your bank\'s app.'
            : 'Due ${due.month}/${due.day}. Pay it in your bank\'s app.',
      ),
    );
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  // Android keeps a limited number of alarms per app.
  return out.take(60).toList();
}

/// How far ahead an overdraft is worth a notification.
const overdraftNoticeDays = 7;

/// A heads-up at the next [reminderHour] when checking is forecast to go
/// below \$0 within [overdraftNoticeDays] days; null otherwise.
Reminder? overdraftReminder(CashForecast f, DateTime now) {
  final short = f.firstShort;
  if (short == null || short.difference(f.today).inDays > overdraftNoticeDays) return null;
  var at = DateTime(now.year, now.month, now.day, reminderHour);
  if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, reminderHour);
  if (at.isAfter(DateTime(short.year, short.month, short.day, 23))) return null;
  final low = f.balanceOn(short);
  return Reminder(
    id: _id('overdraft:${short.year}-${short.month}-${short.day}'),
    at: at,
    title: 'Checking may go below \$0 on ${short.month}/${short.day}',
    body: 'The forecast shows ${formatCents(low)} that day. Move money into checking before then.',
  );
}

/// The next three monthly reminders, on [day] at [reminderHour], to add a
/// credit score; this month's is left out once its score is in.
List<Reminder> scoreReminders({required ScoreHistory history, required DateTime now, required int day}) {
  final out = <Reminder>[];
  for (var i = 0; out.length < 3 && i < 4; i++) {
    final at = DateTime(now.year, now.month + i, day.clamp(1, 28), reminderHour);
    if (!at.isAfter(now) || !history.dueFor(at)) continue;
    out.add(
      Reminder(
        id: _id('score:${at.year}-${at.month}'),
        at: at,
        title: 'Time to add your credit score',
        body: 'Take a screenshot of it in your card\'s app or Credit Karma, then share it to Debt Ridder.',
        payload: addScorePayload,
      ),
    );
  }
  return out;
}

/// A positive 31-bit id from [s] (FNV-1a), the same on every run.
int _id(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}
