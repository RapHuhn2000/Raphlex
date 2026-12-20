import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';
import '../theme/raphlex_theme.dart';

/// Fokussierbares Element für D-Pad, Tastatur, Maus und Touch.
///
/// * Fokus: sanfter Zoom + weißer Rahmen + Schatten
/// * OK/Enter/Leertaste/Klick: [onPressed]
/// * Menü-Taste, langes Drücken, Rechtsklick: [onLongPress]
/// * Scrollt sich beim Fokussieren automatisch in den sichtbaren Bereich.
class Focusable extends StatefulWidget {
  const Focusable({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.onFocusChange,
    this.focusNode,
    this.onKey,
    this.autofocus = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.focusScale = 1.06,
    this.showBorder = true,
    this.focusColor,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onFocusChange;
  final FocusNode? focusNode;

  /// Eigene Tastenbehandlung vor der Standard-Navigation (z. B. am Listenende umbrechen).
  final KeyEventResult Function(KeyEvent event)? onKey;
  final bool autofocus;
  final BorderRadius borderRadius;
  final double focusScale;
  final bool showBorder;
  final Color? focusColor;

  @override
  State<Focusable> createState() => _FocusableState();
}

class _FocusableState extends State<Focusable> {
  bool _focused = false;
  bool _hovered = false;
  // Nach Tippen/Klicken soll der Fokus-Schein nicht hängen bleiben (nur Tastatur/D-Pad).
  bool _highlight = true;

  late final Map<Type, Action<Intent>> _actions = {
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
      widget.onPressed?.call();
      return null;
    }),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) {
      widget.onPressed?.call();
      return null;
    }),
    _ContextMenuIntent: CallbackAction<_ContextMenuIntent>(onInvoke: (_) {
      widget.onLongPress?.call();
      return null;
    }),
  };

  static const _shortcuts = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.contextMenu): _ContextMenuIntent(),
    SingleActivator(LogicalKeyboardKey.f10, shift: true): _ContextMenuIntent(),
  };

  void _handleFocus(bool focused) {
    setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
    if (focused) {
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: Duration(milliseconds: isTvDevice(context) ? 120 : 220),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focused && (_highlight || isTvDevice(context));
    final active = focused || _hovered;
    final color = widget.focusColor ?? RaphlexColors.focus;
    // Schwache TV-Chips: Rahmen und Schein sofort setzen statt weiche Schatten
    // Bild für Bild zu überblenden – der Fokus folgt der Fernbedienung direkter.
    final tv = isTvDevice(context);
    final detector = FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      actions: _actions,
      shortcuts: _shortcuts,
      mouseCursor: widget.onPressed != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onShowFocusHighlight: (v) => setState(() => _highlight = v),
      onFocusChange: _handleFocus,
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        child: AnimatedScale(
          scale: focused ? widget.focusScale : (_hovered ? 1.02 : 1.0),
          duration: Duration(milliseconds: tv ? 90 : 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: tv ? Duration.zero : const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              border: widget.showBorder
                  ? Border.all(
                      color: focused
                          ? color
                          : (_hovered ? color.withValues(alpha: 0.45) : Colors.transparent),
                      width: 2.5,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    )
                  : null,
              boxShadow: active && widget.showBorder
                  ? neonGlow(color, focused ? 1 : 0.4)
                  : const [],
            ),
            child: ClipRRect(
              borderRadius: widget.borderRadius,
              // Der Inhalt bleibt beim Fokuswechsel unverändert.
              child: RepaintBoundary(child: widget.child),
            ),
          ),
        ),
      ),
    );
    if (widget.onKey == null) return detector;
    // Eltern-Fokus sieht die Tasten zuerst nach dem fokussierten Element (Bubbling).
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => widget.onKey!(e),
      child: detector,
    );
  }
}

class _ContextMenuIntent extends Intent {
  const _ContextMenuIntent();
}

/// Kehrt bei Zurück/Escape zur vorherigen Seite zurück.
///
/// Auf Android meldet das System die Zurück-Taste der Fernbedienung selbst als „eine Seite
/// zurück“. Reagiert die App zusätzlich auf das Tastenereignis, geht es zwei Seiten zurück
/// (oft bis zur Startseite). Deshalb wird die Taste dort nicht noch einmal ausgewertet.
class BackKeyScope extends StatelessWidget {
  const BackKeyScope({super.key, required this.child, this.onBack});

  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    void back() => onBack != null ? onBack!() : Navigator.maybePop(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): back,
        if (defaultTargetPlatform != TargetPlatform.android)
          const SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false): back,
      },
      child: child,
    );
  }
}
