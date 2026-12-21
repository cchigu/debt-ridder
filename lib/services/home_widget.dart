import 'package:home_widget/home_widget.dart';

import '../logic/widget_summary.dart';

/// The home-screen widget (safe to spend and the next bill).
abstract class WidgetService {
  /// Saves [s] for the widget and redraws it.
  Future<void> show(WidgetSummary s);
}

class HomeScreenWidget implements WidgetService {
  /// The Android class that draws it (android/app/src/main/kotlin/...).
  static const _android = 'com.cchigu.debt_ridder.SafeToSpendWidget';

  @override
  Future<void> show(WidgetSummary s) async {
    for (final e in s.toMap().entries) {
      await HomeWidget.saveWidgetData<String>(e.key, e.value);
    }
    await HomeWidget.updateWidget(qualifiedAndroidName: _android);
  }
}
