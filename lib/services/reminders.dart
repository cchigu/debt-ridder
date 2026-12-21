import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../logic/reminders.dart';
import 'app_requests.dart';

/// Reminders the phone shows on its own, at a set time, even when the app
/// is closed.
abstract class ReminderService {
  /// Asks for permission to notify. True when reminders can be shown.
  Future<bool> enable();

  /// Replaces every scheduled reminder with [reminders].
  Future<void> replaceAll(List<Reminder> reminders);
}

class LocalReminders implements ReminderService {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'bill_reminders',
      'Bill reminders',
      channelDescription: 'Before bills and card or loan payments are due',
      importance: Importance.high,
      priority: Priority.high,
      color: Color(0xFF14533D),
    ),
  );

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_money')),
      onDidReceiveNotificationResponse: (r) => _opened(r.payload),
    );
  }

  static void _opened(String? payload) {
    if (payload == addScorePayload) appRequests.value = const AddScoreRequest();
  }

  /// Call at app start: listens for taps, and handles the one that opened
  /// the app.
  Future<void> start() async {
    await _init();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) _opened(launch!.notificationResponse?.payload);
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> enable() async {
    await _init();
    final android = _android;
    if (android == null) return false;
    if (await android.areNotificationsEnabled() ?? false) return true;
    return await android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        payload: r.payload,
        // The exact moment; the phone shows it in its own time zone.
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails: _details,
        // Within a few minutes is fine for a reminder, and needs no
        // exact-alarm permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
