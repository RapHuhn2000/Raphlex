import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Farbpalette & Theme von Raphlex (Dark Mode, 10-Fuß-tauglich).
/// Design-Variante (zur Build-Zeit festgelegt).
enum SkinVariant { neon, clean, aurora, chill }

/// Look der App. Standard ist der ruhige, warme „Chill“-Look; ein Build kann mit
/// `--dart-define=RAPHLEX_SKIN=aurora` den früheren Aurora-Look wählen.
const _skinName = String.fromEnvironment('RAPHLEX_SKIN');
const kSkin = _skinName == 'aurora' ? SkinVariant.aurora : SkinVariant.chill;

const _clean = kSkin == SkinVariant.clean;
const _aurora = kSkin == SkinVariant.aurora;
const _chill = kSkin == SkinVariant.chill;

abstract final class RaphlexColors {
  static const background =
      _chill ? Color(0xFF15101E) : (_clean ? Color(0xFF0E0F13) : (_aurora ? Color(0xFF0A0718) : Color(0xFF04050D)));
  static const surface =
      _chill ? Color(0xFF1F1931) : (_clean ? Color(0xFF191B22) : (_aurora ? Color(0xFF161230) : Color(0xFF0D1124)));
  static const surfaceHigh =
      _chill ? Color(0xFF2B2342) : (_clean ? Color(0xFF23262F) : (_aurora ? Color(0xFF221C44) : Color(0xFF161C38)));
  static const glass = Color(0x1AFFFFFF);
  static const glassBorder =
      _chill ? Color(0x33E8C9B0) : (_clean ? Color(0x14FFFFFF) : Color(0x33A9B8FF));

  /// Hauptakzent und Zweitakzent.
  static const accent =
      _chill ? Color(0xFFF2A65A) : (_clean ? Color(0xFF4F8CFF) : (_aurora ? Color(0xFF5EEAD4) : Color(0xFF00E5FF)));
  static const accentSoft =
      _chill ? Color(0xFFE88FB0) : (_clean ? Color(0xFF8A6CFF) : (_aurora ? Color(0xFFC084FC) : Color(0xFFFF2BD6)));
  static const violet = _chill ? Color(0xFFA78BFA) : (_aurora ? Color(0xFF818CF8) : Color(0xFF7C4DFF));
  static const focus = _clean ? Color(0xFFFFFFFF) : accent;
  static const textPrimary = _chill ? Color(0xFFF5EFE8) : Color(0xFFEFF3FF);
  static const textSecondary =
      _chill ? Color(0xFFB8ABC4) : (_clean ? Color(0xFF9AA0AE) : Color(0xFF8C96BC));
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
  const FuturisticBackdrop({super.key, required this.child, this.brightness = 2});

  final Widget child;

  /// 0 (sehr dunkel) bis 4 (sehr hell), 2 = Standard.
  final int brightness;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _CachedBackdropPainter(brightness, MediaQuery.devicePixelRatioOf(context)),
          ),
        ),
        child,
      ],
    );
  }
}

/// Zeichnet den Hintergrund einmal in ein Bild und kopiert danach nur noch
/// dieses. Sonst würden die Linien, Punkte und Verläufe bei jedem Videobild und
/// jeder Fokus-Animation neu berechnet.
class _CachedBackdropPainter extends CustomPainter {
  const _CachedBackdropPainter(this.brightness, this.pixelRatio);

  final int brightness;
  final double pixelRatio;

  static ui.Image? _image;
  static (Size, double, int)? _key;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final key = (size, pixelRatio, brightness);
    if (_key != key) {
      final recorder = ui.PictureRecorder();
      final target = Canvas(recorder)..scale(pixelRatio);
      _BackdropPainter(brightness).paint(target, size);
      final picture = recorder.endRecording();
      _image?.dispose();
      _image = picture.toImageSync(
        (size.width * pixelRatio).ceil(),
        (size.height * pixelRatio).ceil(),
      );
      picture.dispose();
      _key = key;
    }
    canvas.drawImageRect(
      _image!,
      Offset.zero & (size * pixelRatio),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _CachedBackdropPainter oldDelegate) =>
      oldDelegate.brightness != brightness || oldDelegate.pixelRatio != pixelRatio;
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter(this.brightness);

  final int brightness;

  /// Verstärkung von Lichtern und Netz je Helligkeitsstufe.
  double get _boost => const [0.45, 0.75, 1.0, 1.35, 1.75][brightness.clamp(0, 4)];

  /// Grundfarbe zu Schwarz (negativ) oder zu hellem Violett (positiv) ziehen.
  Color _tone(Color c) {
    const lift = [-0.55, -0.28, 0.0, 0.10, 0.20];
    final t = lift[brightness.clamp(0, 4)];
    return t < 0
        ? Color.lerp(c, const Color(0xFF000000), -t)!
        : Color.lerp(c, const Color(0xFF2E2A5C), t)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final c in _chill
                ? const [Color(0xFF1B1328), Color(0xFF15101E), Color(0xFF110D1C)]
                : _aurora
                ? const [Color(0xFF05060C), Color(0xFF090A15), Color(0xFF0B0817)]
                : const [Color(0xFF070A1C), RaphlexColors.background, Color(0xFF080414)])
              _tone(c),
          ],
        ).createShader(rect),
    );
    void glow(Offset c, double r, Color base) {
      final color = base.withValues(alpha: (base.a * _boost).clamp(0.0, 1.0));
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
    if (_chill) {
      // Ruhige, warme Lichter wie ein Sonnenuntergang: Bernstein, Rosé und Lavendel.
      glow(Offset(size.width * -0.05, size.height * 1.05), m * 1.05, const Color(0x38F2A65A));
      glow(Offset(size.width * 1.05, size.height * -0.05), m * 0.95, const Color(0x30E88FB0));
      glow(Offset(size.width * 0.55, size.height * 0.5), m * 0.85, const Color(0x18A78BFA));
      return;
    }
    if (_aurora) {
      _paintNetwork(canvas, size, glow);
      return;
    }
    glow(Offset(size.width * 0.08, size.height * 0.02), m * 0.9, const Color(0x3300E5FF));
    glow(Offset(size.width * 0.95, size.height * 0.15), m * 0.75, const Color(0x2E7C4DFF));
    glow(Offset(size.width * 0.75, size.height * 1.05), m * 0.9, const Color(0x26FF2BD6));
  }

  /// Dunkler Grund mit weichen Randlichtern und feinem Netz aus Lichtpunkten.
  void _paintNetwork(
    Canvas canvas,
    Size size,
    void Function(Offset c, double r, Color color) glow,
  ) {
    final m = size.shortestSide;
    glow(Offset(-size.width * 0.05, size.height * 1.05), m * 0.9, const Color(0x2E2DD4BF));
    glow(Offset(size.width * 1.05, -size.height * 0.05), m * 0.9, const Color(0x337C3AED));
    glow(Offset(size.width * 0.55, size.height * 0.45), m * 0.8, const Color(0x0F818CF8));

    var seed = 11;
    double rnd() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    // Punkte gleichmäßig über ein Raster streuen, damit keine Klumpen entstehen.
    const cols = 11, rows = 7;
    final cw = size.width / cols, ch = size.height / rows;
    final nodes = <(Offset, double)>[];
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        if (rnd() < 0.18) continue;
        final o = Offset((x + 0.15 + rnd() * 0.7) * cw, (y + 0.15 + rnd() * 0.7) * ch);
        nodes.add((o, 1.2 + rnd() * 2.2));
      }
    }

    final maxDist = (cw + ch) * 0.75;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (var i = 0; i < nodes.length; i++) {
      for (var j = i + 1; j < nodes.length; j++) {
        final d = (nodes[i].$1 - nodes[j].$1).distance;
        if (d > maxDist) continue;
        final a = ((1 - d / maxDist) * 0.16 * _boost).clamp(0.0, 1.0);
        line.color = Color.fromRGBO(120, 200, 230, a);
        canvas.drawLine(nodes[i].$1, nodes[j].$1, line);
      }
    }

    final halo = Paint();
    final dot = Paint();
    for (final (o, r) in nodes) {
      final bright = r > 2.8;
      halo.color = Color.fromRGBO(110, 200, 230, ((bright ? 0.10 : 0.05) * _boost).clamp(0.0, 1.0));
      canvas.drawCircle(o, r * 3.2, halo);
      dot.color = Color.fromRGBO(150, 215, 240, ((bright ? 0.55 : 0.32) * _boost).clamp(0.0, 1.0));
      canvas.drawCircle(o, r, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.brightness != brightness;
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
      TargetPlatform.android: _BackdropFadeTransitionsBuilder(),
      TargetPlatform.iOS: _BackdropFadeTransitionsBuilder(),
      TargetPlatform.linux: _BackdropFadeTransitionsBuilder(),
      TargetPlatform.macOS: _BackdropFadeTransitionsBuilder(),
      TargetPlatform.windows: _BackdropFadeTransitionsBuilder(),
    }),
  );
}

/// Kurzes Überblenden ohne eigene Hintergrundfläche, damit der App-Hintergrund
/// beim Seitenwechsel durchgehend sichtbar bleibt: erst verschwindet die alte
/// Seite, dann erscheint die neue (die Seiten sind durchsichtig).
class _BackdropFadeTransitionsBuilder extends PageTransitionsBuilder {
  const _BackdropFadeTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: const Interval(0.35, 1, curve: Curves.easeOut))),
      // Neue Seite gleitet beim Einblenden minimal von unten und wächst auf Normalgröße.
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero)
              .chain(CurveTween(curve: Curves.easeOutCubic)),
        ),
        child: ScaleTransition(
          scale: animation.drive(
            Tween<double>(begin: 0.985, end: 1).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: FadeTransition(
            opacity: secondaryAnimation.drive(
              Tween<double>(begin: 1, end: 0).chain(CurveTween(curve: const Interval(0, 0.35))),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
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
