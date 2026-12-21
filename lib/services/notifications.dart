import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../data/repository.dart';

/// Phone notifications for budget alerts. The server sends them after a
/// bank sync; this asks permission and tells the server where to send.
abstract class NotificationService {
  /// Asks for permission if needed. True when notifications can be shown.
  Future<bool> enable(FinanceRepository repo);

  /// Refreshes this phone's address (it can change) without asking.
  Future<void> register(FinanceRepository repo);

  /// Asks the server to send a sample alert. Returns how many phones it
  /// went to.
  Future<int> sendTest();
}

class PushNotifications implements NotificationService {
  PushNotifications(this.messenger);

  /// Shows alerts that arrive while the app is open (the phone only shows
  /// them itself when the app is in the background).
  final GlobalKey<ScaffoldMessengerState> messenger;
  StreamSubscription<RemoteMessage>? _onMessage;
  StreamSubscription<String>? _onToken;

  FirebaseMessaging get _fm => FirebaseMessaging.instance;

  @override
  Future<int> sendTest() async {
    final res = await FirebaseFunctions.instance.httpsCallable('sendTestAlert').call<Map<String, dynamic>>();
    return (res.data['phones'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<bool> enable(FinanceRepository repo) async {
    final settings = await _fm.requestPermission();
    final ok =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
    if (ok) await register(repo);
    return ok;
  }

  @override
  Future<void> register(FinanceRepository repo) async {
    // The token API is deprecated in favor of installation-id sends, but the
    // server's firebase-admin sends to tokens, so keep using it for now.
    // ignore: deprecated_member_use
    final token = await _fm.getToken();
    if (token != null) await repo.saveDevice(token);
    unawaited(_onToken?.cancel());
    // ignore: deprecated_member_use
    _onToken = _fm.onTokenRefresh.listen((t) => unawaited(repo.saveDevice(t)));
    _onMessage ??= FirebaseMessaging.onMessage.listen((m) {
      final n = m.notification;
      if (n == null) return;
      messenger.currentState?.showSnackBar(
        SnackBar(content: Text([n.title, n.body].whereType<String>().join('\n')), duration: const Duration(seconds: 6)),
      );
    });
  }
}
