import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/widgets/cosmetics/profile_frame.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// A round profile picture with a hairline ring. Shows the first letter of [name] when there is no image.
class PrismAvatar extends StatelessWidget {
  const PrismAvatar({super.key, this.url, this.name, this.size = 44, this.frameId, this.premium = false});

  final String? url;
  final String? name;
  final double size;

  /// The equipped frame id. [size] stays the whole footprint, ring included.
  final String? frameId;

  /// A Pro frame draws only while this is true.
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String initial = (name ?? '').trim().isEmpty ? '' : name!.trim().characters.first.toUpperCase();
    final Widget fallback = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(
        child: initial.isEmpty
            ? Icon(PrismIcons.person, size: size * 0.5, color: cs.onSurface.withValues(alpha: 0.5))
            : Text(initial, style: PrismTextStyles.cardTitle(context).copyWith(fontSize: size * 0.4)),
      ),
    );
    final String? src = url?.trim();
    final int decodeWidth = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
    final Widget avatar = Container(
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.1)),
      ),
      child: ClipOval(
        child: src == null || src.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: src,
                cacheManager: PrismImageCache.instance,
                memCacheWidth: decodeWidth,
                fit: BoxFit.cover,
                fadeInDuration: context.motion(PrismDurations.fast),
                placeholder: (_, _) => fallback,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
    return ProfileFrame(frameId: frameId, premium: premium, size: size, child: avatar);
  }
}
