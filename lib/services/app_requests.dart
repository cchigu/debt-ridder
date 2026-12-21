import 'package:flutter/foundation.dart';

export '../logic/reminders.dart' show addScorePayload;

/// Something to open when the app is reached from outside: a tapped
/// notification or a picture shared to it.
sealed class AppRequest {
  const AppRequest();
}

/// Add this month's credit score, reading it from [imagePath] if given.
class AddScoreRequest extends AppRequest {
  const AddScoreRequest({this.imagePath});

  final String? imagePath;
}

/// The latest request, until the signed-in app handles it (then null).
final appRequests = ValueNotifier<AppRequest?>(null);
