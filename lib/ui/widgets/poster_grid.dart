import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../device.dart';
import '../theme/raphlex_theme.dart';
import 'focusable.dart';
import 'net_image.dart';

class PosterData {
  const PosterData({
    required this.title,
    required this.image,
    this.rating,
    this.progress,
    this.favorite = false,
    this.subtitle,
  });

  /// Zeile unter dem Titel, z. B. das Erscheinungsjahr.
  final String? subtitle;
  final String title;
  final String? image;
  final double? rating;
  final double? progress;
  final bool favorite;
}

/// Cover-Gitter (2:3) für Filme und Serien.
class PosterGrid extends StatelessWidget {
  const PosterGrid({
    super.key,
    required this.items,
    required this.onPressed,
    this.onLongPress,
    this.autofocusFirst = true,
    this.maxExtent = 170,
  });

  final List<PosterData> items;
  final ValueChanged<int> onPressed;
  final ValueChanged<int>? onLongPress;
  final bool autofocusFirst;
  final double maxExtent;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      child: GridView.builder(
        // Neue Kategorie/Sortierung/Suche: Cover bauen sich wieder sanft auf.
        key: ValueKey('${items.length}|${items.isEmpty ? '' : items.first.title}'),
        padding: const EdgeInsets.fromLTRB(12, 8, 24, 32),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: maxExtent,
          childAspectRatio: 2 / 3.75,
          crossAxisSpacing: 16,
          mainAxisSpacing: 18,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => _FadeSlideIn(
          // Nur die ersten sichtbaren Cover nacheinander; später nachladende erscheinen sofort.
          delay: i < 24 ? Duration(milliseconds: 25 * i) : Duration.zero,
          child: PosterTile(
            data: items[i],
            autofocus: autofocusFirst && i == 0 && isTvDevice(context),
            onPressed: () => onPressed(i),
            onLongPress: onLongPress == null ? null : () => onLongPress!(i),
          ),
        ),
      ),
    );
  }
}

/// Blendet das Kind nach [delay] ein und schiebt es dabei leicht von unten herein.
class _FadeSlideIn extends StatefulWidget {
  const _FadeSlideIn({required this.child, required this.delay});

  final Widget child;
  final Duration delay;

  @override
  State<_FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.value = 1;
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(offset: Offset(0, 14 * (1 - _curve.value)), child: child),
      ),
    );
  }
}

class PosterTile extends StatelessWidget {
  const PosterTile({
    super.key,
    required this.data,
    required this.onPressed,
    this.onLongPress,
    this.autofocus = false,
  });

  final PosterData data;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Focusable(
            autofocus: autofocus,
            onPressed: onPressed,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(10),
            focusScale: 1.07,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(data.image,
                    cacheWidth: 220,
                    placeholderIcon: Icons.movie_outlined,
                    placeholderLabel: data.title),
                if (data.rating != null && data.rating! > 0)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded, size: 12, color: RaphlexColors.warning),
                          const SizedBox(width: 2),
                          Text(data.rating!.toStringAsFixed(1),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                if (data.favorite)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(Icons.favorite_rounded, size: 18, color: RaphlexColors.accentSoft),
                  ),
                if (data.progress != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: data.progress,
                      minHeight: 4,
                      color: RaphlexColors.accent,
                      backgroundColor: Colors.black54,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(data.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        if (data.subtitle != null)
          Text(data.subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: RaphlexColors.textSecondary)),
      ],
    );
  }
}

extension CatalogSortLabel on CatalogSort {
  String get label => switch (this) {
        CatalogSort.server => 'Standard',
        CatalogSort.newest => 'Neueste',
        CatalogSort.rating => 'Bewertung',
        CatalogSort.nameAsc => 'A–Z',
      };
}

/// Jahr aus einem Titel wie „Dune (2021)“ oder `null`.
String? yearInTitle(String name) =>
    RegExp(r'[\(\[]((?:19|20)\d{2})[\)\]]').firstMatch(name)?.group(1);
