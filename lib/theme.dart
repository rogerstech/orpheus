import 'package:flutter/material.dart';

/// Orpheus is dark everywhere: no pure white, no bright surfaces, a muted gold accent.
class OrpheusColors {
  static const bg = Color(0xFF0B0C0F); // app background (near black, not pure)
  static const surface = Color(0xFF14161B); // cards, bars
  static const surfaceHigh = Color(0xFF1C1F26); // raised surfaces, dialogs
  static const line = Color(0xFF262A33);
  static const text = Color(0xFFD5D8DE); // soft white: easy on the eyes
  static const dim = Color(0xFF8A909C);
  static const gold = Color(0xFFC9A24B); // Orpheus's lyre
  static const goldDim = Color(0xFF5E4C24);
  static const error = Color(0xFFE07A6E);
}

ThemeData orpheusTheme() {
  final scheme = const ColorScheme.dark(
    primary: OrpheusColors.gold,
    onPrimary: Color(0xFF1A1407),
    secondary: OrpheusColors.gold,
    onSecondary: Color(0xFF1A1407),
    surface: OrpheusColors.surface,
    onSurface: OrpheusColors.text,
    surfaceContainerLowest: OrpheusColors.bg,
    surfaceContainerLow: OrpheusColors.surface,
    surfaceContainer: OrpheusColors.surface,
    surfaceContainerHigh: OrpheusColors.surfaceHigh,
    surfaceContainerHighest: OrpheusColors.surfaceHigh,
    onSurfaceVariant: OrpheusColors.dim,
    outline: OrpheusColors.line,
    outlineVariant: OrpheusColors.line,
    error: OrpheusColors.error,
  );
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: OrpheusColors.bg,
    canvasColor: OrpheusColors.bg,
    dialogTheme: const DialogThemeData(backgroundColor: OrpheusColors.surfaceHigh),
    appBarTheme: const AppBarTheme(
      backgroundColor: OrpheusColors.bg,
      foregroundColor: OrpheusColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dividerTheme: const DividerThemeData(color: OrpheusColors.line, space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(iconColor: OrpheusColors.dim, textColor: OrpheusColors.text),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OrpheusColors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: OrpheusColors.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: OrpheusColors.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: OrpheusColors.gold)),
      labelStyle: const TextStyle(color: OrpheusColors.dim),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: OrpheusColors.surfaceHigh,
      contentTextStyle: TextStyle(color: OrpheusColors.text),
      actionTextColor: OrpheusColors.gold,
      behavior: SnackBarBehavior.floating,
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: OrpheusColors.gold,
      inactiveTrackColor: OrpheusColors.line,
      thumbColor: OrpheusColors.gold,
      overlayColor: Color(0x22C9A24B),
      trackHeight: 3,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: OrpheusColors.gold),
    textTheme: base.textTheme.apply(bodyColor: OrpheusColors.text, displayColor: OrpheusColors.text),
  );
}
