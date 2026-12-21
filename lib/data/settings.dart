import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phone-only preferences (not synced).
class Settings extends ChangeNotifier {
  Settings(this._prefs) : _themeMode = _readTheme(_prefs), _appLock = _prefs.getBool(_lockKey) ?? false;

  static Future<Settings> load() async => Settings(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: {_themeKey, _lockKey}),
    ),
  );

  static const _themeKey = 'themeMode';
  static const _lockKey = 'appLock';
  final SharedPreferencesWithCache _prefs;
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

  bool _appLock;

  /// Ask for a fingerprint (or the phone's PIN) to open the app.
  bool get appLock => _appLock;

  Future<void> setAppLock(bool on) async {
    if (on == _appLock) return;
    _appLock = on;
    notifyListeners();
    await _prefs.setBool(_lockKey, on);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    await _prefs.setString(_themeKey, mode.name);
  }

  static ThemeMode _readTheme(SharedPreferencesWithCache prefs) {
    final name = prefs.getString(_themeKey);
    return ThemeMode.values.firstWhere((m) => m.name == name, orElse: () => ThemeMode.system);
  }
}
