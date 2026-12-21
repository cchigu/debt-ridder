import 'package:flutter/material.dart';

/// Money green.
const brandColor = Color(0xFF2E7D5B);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: brandColor, brightness: brightness);
  final dark = brightness == Brightness.dark;
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    // Pure black in dark mode suits the S23 Ultra's OLED screen.
    scaffoldBackgroundColor: dark ? Colors.black : scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? Colors.black : scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF0E0E0E) : scheme.surfaceContainer,
    ),
    cardTheme: CardThemeData(
      color: dark ? const Color(0xFF151515) : scheme.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF121212) : scheme.surface,
      showDragHandle: true,
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Colors for money: green for what you have, red for what you owe, amber in
/// between.
extension MoneyColors on ColorScheme {
  bool get _dark => brightness == Brightness.dark;
  Color get positive => _dark ? const Color(0xFF6FCF97) : const Color(0xFF1E7A4C);
  Color get negative => _dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828);
  Color get caution => _dark ? const Color(0xFFFFCC66) : const Color(0xFFB26A00);
}
