import 'package:material_ui/material_ui.dart';

/// Farbpalette & Theme von Raphlex (Dark Mode, 10-Fuß-tauglich).
/// Design-Variante (zur Build-Zeit festgelegt).
enum SkinVariant { neon, clean, aurora }

const kSkin = SkinVariant.aurora;

const _clean = kSkin == SkinVariant.clean;
const _aurora = kSkin == SkinVariant.aurora;

abstract final class RaphlexColors {
  static const background =
      _clean ? Color(0xFF0E0F13) : (_aurora ? Color(0xFF0A0718) : Color(0xFF04050D));
  static const surface =
      _clean ? Color(0xFF191B22) : (_aurora ? Color(0xFF161230) : Color(0xFF0D1124));
  static const surfaceHigh =
      _clean ? Color(0xFF23262F) : (_aurora ? Color(0xFF221C44) : Color(0xFF161C38));
  static const glass = Color(0x1AFFFFFF);
  static const glassBorder = _clean ? Color(0x14FFFFFF) : Color(0x33A9B8FF);

  /// Hauptakzent und Zweitakzent.
  static const accent =
      _clean ? Color(0xFF4F8CFF) : (_aurora ? Color(0xFF5EEAD4) : Color(0xFF00E5FF));
  static const accentSoft =
      _clean ? Color(0xFF8A6CFF) : (_aurora ? Color(0xFFC084FC) : Color(0xFFFF2BD6));
  static const violet = _aurora ? Color(0xFF818CF8) : Color(0xFF7C4DFF);
  static const focus = _clean ? Color(0xFFFFFFFF) : accent;
  static const textPrimary = Color(0xFFEFF3FF);
  static const textSecondary = _clean ? Color(0xFF9AA0AE) : Color(0xFF8C96BC);
  static const success = Color(0xFF39FFB0);
  static const warning = Color(0xFFFFC93C);

  static const accentGradient = LinearGradient(
    colors: _clean ? [accent, accentSoft] : [accent, violet, accentSoft],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Schriften: Orbitron für Überschriften, Exo 2 für Fließtext.
abstract final class RaphlexFonts {
  static const display = kSkin == SkinVariant.neon ? 'Orbitron' : 'Exo2';
  static const body = 'Exo2';
}

/// Neon-Leuchten für fokussierte/aktive Elemente.
List<BoxShadow> neonGlow([Color color = RaphlexColors.accent, double strength = 1]) => _clean
    ? [BoxShadow(color: Colors.black.withValues(alpha: 0.5 * strength), blurRadius: 16)]
    : [
      BoxShadow(color: color.withValues(alpha: 0.55 * strength), blurRadius: 18, spreadRadius: 1),
      BoxShadow(color: color.withValues(alpha: 0.25 * strength), blurRadius: 42, spreadRadius: 4),
    ];

/// App-weiter Hintergrund: Weltraum-Verlauf mit Leuchtflecken und Perspektiv-Raster.
class FuturisticBackdrop extends StatelessWidget {
  const FuturisticBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(child: CustomPaint(painter: _BackdropPainter())),
        child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF070A1C), RaphlexColors.background, Color(0xFF080414)],
        ).createShader(rect),
    );
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final m = size.shortestSide;
    if (_clean) return;
    if (_aurora) {
      glow(Offset(size.width * 0.15, size.height * 0.0), m * 1.1, const Color(0x405EEAD4));
      glow(Offset(size.width * 0.85, size.height * 0.1), m * 1.0, const Color(0x40C084FC));
      glow(Offset(size.width * 0.5, size.height * 1.1), m * 1.0, const Color(0x30818CF8));
      // Feine Lichtpunkte (deterministisch verteilt).
      final dot = Paint();
      var seed = 7;
      double rnd() {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed / 0x7fffffff;
      }
      for (var i = 0; i < 70; i++) {
        final o = Offset(rnd() * size.width, rnd() * size.height);
        final r = 0.6 + rnd() * 1.4;
        dot.color = Color.fromRGBO(170, 230, 255, 0.10 + rnd() * 0.30);
        canvas.drawCircle(o, r, dot);
      }
      return;
    }
    glow(Offset(size.width * 0.08, size.height * 0.02), m * 0.9, const Color(0x3300E5FF));
    glow(Offset(size.width * 0.95, size.height * 0.15), m * 0.75, const Color(0x2E7C4DFF));
    glow(Offset(size.width * 0.75, size.height * 1.05), m * 0.9, const Color(0x26FF2BD6));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Text mit Neon-Verlauf (z. B. Logo-Schriftzug).
class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, required this.style, this.gradient = RaphlexColors.accentGradient});

  final String text;
  final TextStyle style;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => _clean
            ? const LinearGradient(colors: [Colors.white, Colors.white]).createShader(r)
            : gradient.createShader(r),
        child: Text(text, style: style, overflow: TextOverflow.ellipsis, maxLines: 1),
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
    fontFamily: RaphlexFonts.body,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: RaphlexColors.background,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
  );

  return base.copyWith(
    textTheme: _textTheme(base.textTheme),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: RaphlexColors.surface.withValues(alpha: 0.85),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: RaphlexColors.glassBorder),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: RaphlexColors.surfaceHigh.withValues(alpha: 0.8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: RaphlexColors.glassBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: RaphlexColors.glassBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: RaphlexColors.focus, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(RaphlexColors.accent),
        foregroundColor: WidgetStatePropertyAll(_clean ? Colors.white : const Color(0xFF02121A)),
        textStyle: const WidgetStatePropertyAll(
            TextStyle(fontFamily: RaphlexFonts.body, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        side: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused)
                ? const BorderSide(color: Colors.white, width: 2)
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: RaphlexColors.glassBorder),
      ),
      titleTextStyle: const TextStyle(
          fontFamily: RaphlexFonts.display, fontSize: 18, fontWeight: FontWeight.w700,
          color: RaphlexColors.textPrimary, letterSpacing: 0.8),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: RaphlexColors.accent),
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

TextTheme _textTheme(TextTheme t) {
  TextStyle? d(TextStyle? s) => s?.copyWith(fontFamily: RaphlexFonts.display, letterSpacing: 0.8);
  return t
      .copyWith(
        displayLarge: d(t.displayLarge),
        displayMedium: d(t.displayMedium),
        displaySmall: d(t.displaySmall),
        headlineLarge: d(t.headlineLarge),
        headlineMedium: d(t.headlineMedium),
        headlineSmall: d(t.headlineSmall),
      )
      .apply(bodyColor: RaphlexColors.textPrimary, displayColor: RaphlexColors.textPrimary);
}
