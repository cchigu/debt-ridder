import 'package:flutter/services.dart';

import 'app_requests.dart';

/// Pictures shared to the app from another app (Android's share sheet)
/// become requests to add a credit score from them.
class ShareReceiver {
  static const _channel = MethodChannel('debt_ridder/share');

  /// Call once at app start.
  static Future<void> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'image' && call.arguments is String) {
        appRequests.value = AddScoreRequest(imagePath: call.arguments as String);
      }
    });
    final path = await _channel.invokeMethod<String>('initial');
    if (path != null) appRequests.value = AddScoreRequest(imagePath: path);
  }
}
