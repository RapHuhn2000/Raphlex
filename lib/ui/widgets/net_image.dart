import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/raphlex_theme.dart';

/// Netzwerkbild mit Cache, Platzhalter und reduzierter Dekodiergröße
/// (spart RAM auf Fire TV Sticks).
class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.cacheWidth = 300,
    this.placeholderIcon = Icons.image_outlined,
    this.placeholderLabel,
  });

  final String? url;
  final BoxFit fit;
  final int cacheWidth;
  final IconData placeholderIcon;
  final String? placeholderLabel;

  @override
  Widget build(BuildContext context) {
    final u = url;
    final placeholder = _Placeholder(icon: placeholderIcon, label: placeholderLabel);
    if (u == null || u.isEmpty || !(u.startsWith('http://') || u.startsWith('https://'))) {
      return placeholder;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return CachedNetworkImage(
      imageUrl: u,
      fit: fit,
      memCacheWidth: (cacheWidth * dpr).round(),
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.icon, this.label});

  final IconData icon;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: RaphlexColors.surfaceHigh,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: label != null
          ? Text(
              label!,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: RaphlexColors.textSecondary,
                  fontWeight: FontWeight.w600),
            )
          : Icon(icon, color: Colors.white24, size: 32),
    );
  }
}
