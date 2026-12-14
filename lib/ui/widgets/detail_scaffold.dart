import 'package:material_ui/material_ui.dart';

import '../theme/raphlex_theme.dart';
import 'focusable.dart';
import 'net_image.dart';

/// Detailseite mit Hintergrundbild, Cover, Titel und Metadaten.
class DetailScaffold extends StatelessWidget {
  const DetailScaffold({
    super.key,
    required this.title,
    required this.poster,
    required this.backdrop,
    required this.meta,
    required this.actions,
    this.plot,
    this.extra = const [],
    this.below,
  });

  final String title;
  final String? poster;
  final String? backdrop;
  final List<String> meta;
  final String? plot;
  final List<(String, String)> extra;
  final List<Widget> actions;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 700;
    return Scaffold(
      body: BackKeyScope(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: 0.35,
              child: NetImage(backdrop ?? poster, cacheWidth: 800),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [RaphlexColors.background, Color(0xCC0B0B12), Color(0x660B0B12)],
                ),
              ),
            ),
            SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(narrow ? 16 : 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Flex(
                      direction: narrow ? Axis.vertical : Axis.horizontal,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: narrow ? 140 : 240,
                            height: narrow ? 210 : 360,
                            child: NetImage(poster,
                                cacheWidth: 300,
                                placeholderIcon: Icons.movie_outlined,
                                placeholderLabel: title),
                          ),
                        ),
                        SizedBox(width: narrow ? 0 : 36, height: narrow ? 20 : 0),
                        Flexible(
                          fit: narrow ? FlexFit.loose : FlexFit.tight,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium
                                      ?.copyWith(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 14,
                                runSpacing: 6,
                                children: [
                                  for (final m in meta)
                                    Text(m,
                                        style: const TextStyle(
                                            color: RaphlexColors.textSecondary,
                                            fontWeight: FontWeight.w600)),
                                ],
                              ),
                              const SizedBox(height: 20),
                              FocusTraversalGroup(
                                child: Wrap(spacing: 12, runSpacing: 12, children: actions),
                              ),
                              if (plot != null) ...[
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 820),
                                  child: Text(plot!,
                                      style: const TextStyle(fontSize: 16, height: 1.45)),
                                ),
                              ],
                              for (final (label, value) in extra) ...[
                                const SizedBox(height: 10),
                                RichText(
                                  text: TextSpan(
                                    style: const TextStyle(color: RaphlexColors.textPrimary),
                                    children: [
                                      TextSpan(
                                          text: '$label: ',
                                          style: const TextStyle(
                                              color: RaphlexColors.textSecondary,
                                              fontWeight: FontWeight.w700)),
                                      TextSpan(text: value),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (below != null) ...[const SizedBox(height: 28), below!],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Großer Aktionsknopf für Detailseiten (D-Pad-tauglich).
class ActionPill extends StatelessWidget {
  const ActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Focusable(
      autofocus: autofocus,
      onPressed: onPressed,
      borderRadius: BorderRadius.circular(30),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        decoration: BoxDecoration(
          gradient: primary ? RaphlexColors.accentGradient : null,
          color: primary ? null : Colors.white.withValues(alpha: 0.12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
