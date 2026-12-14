import 'package:material_ui/material_ui.dart';

/// Farbpalette & Theme von Raphlex (Dark Mode, 10-Fuß-tauglich).
abstract final class RaphlexColors {
  static const background = Color(0xFF0B0B12);
  static const surface = Color(0xFF151520);
  static const surfaceHigh = Color(0xFF1E1E2C);
  static const accent = Color(0xFFE50914);
  static const accentSoft = Color(0xFFFF5C38);
  static const focus = Color(0xFFFFFFFF);
  static const textPrimary = Color(0xFFF5F5F7);
  static const textSecondary = Color(0xFFA0A0B2);
  static const success = Color(0xFF2ECC71);
  static const warning = Color(0xFFF5A623);

  static const accentGradient = LinearGradient(
    colors: [accent, accentSoft],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildRaphlexTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: RaphlexColors.accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: RaphlexColors.accent,
    secondary: RaphlexColors.accentSoft,
    surface: RaphlexColors.surface,
    onSurface: RaphlexColors.textPrimary,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: RaphlexColors.background,
    canvasColor: RaphlexColors.background,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: RaphlexColors.textPrimary,
      displayColor: RaphlexColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      scrolledUnderElevation: 0,
    ),
    cardTheme: const CardThemeData(
      color: RaphlexColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: RaphlexColors.surfaceHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: RaphlexColors.focus, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        side: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused)
                ? const BorderSide(color: RaphlexColors.focus, width: 2)
                : BorderSide.none),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: states.contains(WidgetState.focused)
                  ? RaphlexColors.focus
                  : Colors.white24,
              width: states.contains(WidgetState.focused) ? 2 : 1,
            )),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      selectedColor: RaphlexColors.textPrimary,
      iconColor: RaphlexColors.textSecondary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Colors.white : Colors.white54),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? RaphlexColors.accent
              : RaphlexColors.surfaceHigh),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: RaphlexColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: RaphlexColors.surfaceHigh,
      contentTextStyle: TextStyle(color: RaphlexColors.textPrimary),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
