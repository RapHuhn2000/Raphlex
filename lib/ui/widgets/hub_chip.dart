import 'package:material_ui/material_ui.dart';

import '../theme/raphlex_theme.dart';
import 'focusable.dart';

/// Auswahlknopf mit gut sichtbarem Fokus (Fernbedienung): Lokal/NAS,
/// Aufnahmen/Filme/Serien, Speicherziele. Ersetzt `ChoiceChip`, dessen Fokus
/// auf dem TV kaum zu erkennen ist.
class HubChip extends StatelessWidget {
  const HubChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.icon,
    this.big = false,
    this.autofocus = false,
  });

  final IconData? icon;
  final String label;
  final bool selected;
  final bool big;
  final bool autofocus;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.black : Colors.white;
    return Focusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(24),
      onPressed: onPressed,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: big ? 26 : 16, vertical: big ? 14 : 9),
        color: selected ? RaphlexColors.accent : Colors.white.withValues(alpha: 0.1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: big ? 22 : 18, color: color),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: big ? 16 : 14,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
