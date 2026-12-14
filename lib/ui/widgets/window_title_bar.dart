import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/raphlex_theme.dart';

/// Titelleiste im App-Design (Windows): Minimieren, Maximieren, Schließen
/// direkt auf dem App-Hintergrund. An der Leiste lässt sich das Fenster verschieben, Doppelklick
/// maximiert. Im Vollbild (Player) wird sie ausgeblendet.
class WindowTitleBar extends StatefulWidget {
  const WindowTitleBar({super.key, required this.child});

  final Widget child;

  static const height = 34.0;

  @override
  State<WindowTitleBar> createState() => _WindowTitleBarState();
}

class _WindowTitleBarState extends State<WindowTitleBar> with WindowListener {
  bool _maximized = false;
  bool _fullscreen = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _refresh();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final max = await windowManager.isMaximized();
    final full = await windowManager.isFullScreen();
    if (mounted) {
      setState(() {
        _maximized = max;
        _fullscreen = full;
      });
    }
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);
  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);
  @override
  void onWindowEnterFullScreen() => setState(() => _fullscreen = true);
  @override
  void onWindowLeaveFullScreen() => setState(() => _fullscreen = false);

  @override
  Widget build(BuildContext context) {
    if (_fullscreen) return widget.child;
    return Column(
      children: [
        ExcludeFocus(
          child: SizedBox(
            height: WindowTitleBar.height,
            child: Row(
              children: [
                Expanded(
                  // Leere Fläche zum Verschieben; Logo und Name zeigt die App selbst.
                  child: DragToMoveArea(child: SizedBox.expand()),
                ),
                _CaptionButton(
                  icon: Icons.remove_rounded,
                  tooltip: 'Minimieren',
                  onPressed: windowManager.minimize,
                ),
                _CaptionButton(
                  icon: _maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
                  iconSize: _maximized ? 13 : 15,
                  tooltip: _maximized ? 'Verkleinern' : 'Maximieren',
                  onPressed: () =>
                      _maximized ? windowManager.unmaximize() : windowManager.maximize(),
                ),
                _CaptionButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Schließen',
                  danger: true,
                  onPressed: windowManager.close,
                ),
              ],
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.danger = false,
    this.iconSize = 16,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool danger;
  final double iconSize;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = !_hover
        ? Colors.transparent
        : (widget.danger ? const Color(0xFFE5484D) : const Color(0x1FFFFFFF));
    // Kein Tooltip: die Leiste liegt über dem Navigator (ohne Overlay).
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 46,
            height: WindowTitleBar.height,
            color: bg,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hover ? Colors.white : RaphlexColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
