import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phone-only preferences (not synced).
class Settings extends ChangeNotifier {
  Settings(this._prefs) : _themeMode = _readTheme(_prefs);

  static Future<Settings> load() async => Settings(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: {_themeKey}),
    ),
  );

  static const _themeKey = 'themeMode';
  final SharedPreferencesWithCache _prefs;
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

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
