import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';
import '../theme/raphlex_theme.dart';

/// Macht Textfelder auf Android TV / Fire TV mit der Fernbedienung bedienbar.
///
/// Auf dem TV wird das Feld beim Navigieren nur markiert – geschrieben wird
/// erst nach OK. Hoch/Runter verlässt das Feld wieder, Zurück beendet das
/// Schreiben. Auf Handy und PC wird [child] unverändert angezeigt.
class TvTextGate extends ConsumerStatefulWidget {
  const TvTextGate({super.key, required this.child, this.autofocus = false});

  /// Ein Textfeld (oder ein Teilbaum mit genau einem Textfeld).
  final Widget child;

  /// Markiert das Feld beim Öffnen des Bildschirms (ohne Tastatur).
  final bool autofocus;

  @override
  ConsumerState<TvTextGate> createState() => _TvTextGateState();
}

class _TvTextGateState extends ConsumerState<TvTextGate> {
  final _node = FocusNode(debugLabel: 'TvTextGate');
  bool _editing = false;
  bool _focused = false;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  static bool _isSelect(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  void _startEditing() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final d in _node.descendants) {
        if (d.canRequestFocus && !d.skipTraversal) {
          d.requestFocus();
          SystemChannels.textInput.invokeMethod<void>('TextInput.show');
          return;
        }
      }
    });
  }

  void _stopEditing({TraversalDirection? move}) {
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    setState(() => _editing = false);
    _node.requestFocus();
    if (move != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _node.focusInDirection(move);
      });
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (!_editing) {
      if (_node.hasPrimaryFocus && _isSelect(key)) {
        if (event is KeyDownEvent) _startEditing();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      _stopEditing();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _stopEditing(move: TraversalDirection.up);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _stopEditing(move: TraversalDirection.down);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(deviceTypeProvider) != DeviceType.tv) return widget.child;
    final highlighted = _focused && !_editing;
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      onFocusChange: (has) {
        setState(() {
          _focused = _node.hasPrimaryFocus;
          if (!has) _editing = false;
        });
        if (_node.hasPrimaryFocus) {
          Scrollable.ensureVisible(context, alignment: 0.5);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _editing ? null : _startEditing,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted ? RaphlexColors.focus : Colors.transparent,
              width: 2,
            ),
            boxShadow: highlighted
                ? [BoxShadow(color: RaphlexColors.focus.withValues(alpha: 0.35), blurRadius: 14)]
                : null,
          ),
          child: ExcludeFocus(
            excluding: !_editing,
            child: IgnorePointer(ignoring: !_editing, child: widget.child),
          ),
        ),
      ),
    );
  }
}
