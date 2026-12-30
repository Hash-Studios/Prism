import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/widgets/cosmetics/profile_frame.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// A quiet empty or error state for one section of a page that already shows Glint elsewhere.
class PrismInlineState extends StatelessWidget {
  const PrismInlineState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PrismSpace.md),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 28, color: cs.onSurfaceVariant),
          const SizedBox(height: PrismSpace.xs),
          Text(title, textAlign: TextAlign.center, style: PrismTextStyles.rowTitle(context)),
          if (body != null) ...<Widget>[
            const SizedBox(height: PrismSpace.xxs),
            Text(body!, textAlign: TextAlign.center, style: PrismTextStyles.body(context)),
          ],
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            PrismButton(
              label: actionLabel!,
              onPressed: onAction,
              variant: PrismButtonVariant.tonal,
              size: PrismButtonSize.compact,
            ),
          ],
        ],
      ),
    );
  }
}

/// Meaning of a [PrismTag]'s colour.
enum PrismTone { neutral, accent, success, warning, danger }

/// A small status label: "Pending", "Pro", "New". Not tappable.
class PrismTag extends StatelessWidget {
  const PrismTag({super.key, required this.label, this.tone = PrismTone.neutral, this.icon, this.maxLines = 2});

  final String label;
  final PrismTone tone;
  final IconData? icon;

  /// Null lets a label that holds a date or a time wrap at large text, so no part of it is cut.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color c = switch (tone) {
      PrismTone.neutral => cs.onSurface,
      PrismTone.accent => cs.primary,
      PrismTone.success => PrismColors.success,
      PrismTone.warning => PrismColors.warning,
      PrismTone.danger => cs.error,
    };
    final Color fg = cs.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xs, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(PrismRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: maxLines,
              overflow: maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
              style: PrismTextStyles.caption(context).copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Normalizes Google avatar URLs (`lh3.googleusercontent.com`) to a crisp 128px WebP square (`=s128-c-rw`)
/// when unsized or using the default `=s96-c` suffix. Leaves other URLs unchanged.
String normalizeAvatarUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return trimmed;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.toLowerCase() != 'lh3.googleusercontent.com' ||
      uri.path.isEmpty) {
    return trimmed;
  }
  final String path = uri.path;
  final int lastSlash = path.lastIndexOf('/');
  final String lastSegment = lastSlash >= 0 ? path.substring(lastSlash + 1) : path;
  if (lastSegment.isEmpty) return trimmed;
  if (path.endsWith('=s96-c')) {
    return uri.replace(path: '${path.substring(0, path.length - '=s96-c'.length)}=s128-c-rw').toString();
  }
  if (!lastSegment.contains('=')) {
    return uri.replace(path: '$path=s128-c-rw').toString();
  }
  return trimmed;
}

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
            ? Icon(Icons.person_rounded, size: size * 0.5, color: cs.onSurface.withValues(alpha: 0.5))
            : Text(initial, style: PrismTextStyles.cardTitle(context).copyWith(fontSize: size * 0.4)),
      ),
    );
    final String? rawSrc = url?.trim();
    final String? src = rawSrc == null || rawSrc.isEmpty ? null : normalizeAvatarUrl(rawSrc);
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

/// A row of two to four exclusive choices with a thumb that slides to the selected one. The thumb is a raised
/// neutral surface, as on iOS, so it never competes with the accent. It is 44 points high (48 on Android).
class PrismSegmented<T> extends StatelessWidget {
  const PrismSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T>? onChanged;
  final IconData? Function(T)? iconOf;

  static const double _inset = 3;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int index = values.indexOf(selected).clamp(0, values.length - 1);
    final double x = values.length == 1 ? 0 : -1 + 2 * index / (values.length - 1);
    final Color thumb = cs.brightness == Brightness.dark ? cs.surfaceContainerHighest : cs.surface;
    final double minHeight = prismTapTarget(context);
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(PrismRadius.pill),
      ),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(_inset),
              child: AnimatedAlign(
                alignment: AlignmentDirectional(x, 0),
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.move,
                child: FractionallySizedBox(
                  widthFactor: 1 / values.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: thumb,
                      borderRadius: BorderRadius.circular(PrismRadius.pill),
                      boxShadow: <BoxShadow>[
                        BoxShadow(color: cs.shadow.withValues(alpha: 0.12), blurRadius: 4, offset: const Offset(0, 1)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // The segments take the full height, so the tap target is the whole control and not only the thumb.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _inset),
            child: Row(
              children: <Widget>[
                for (final T value in values)
                  Expanded(
                    child: Semantics(
                      container: true,
                      button: true,
                      selected: value == selected,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onChanged == null || value == selected
                            ? null
                            : () {
                                PrismHaptics.selection();
                                onChanged!(value);
                              },
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: 44, minHeight: minHeight),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                if (iconOf?.call(value) != null) ...<Widget>[
                                  TweenAnimationBuilder<Color?>(
                                    tween: ColorTween(end: value == selected ? cs.onSurface : cs.onSurfaceVariant),
                                    duration: context.motion(PrismDurations.fast),
                                    curve: PrismCurves.enter,
                                    builder: (_, c, _) => Icon(iconOf!(value), size: 16, color: c),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: AnimatedDefaultTextStyle(
                                    duration: context.motion(PrismDurations.fast),
                                    style: PrismTextStyles.rowTitle(context).copyWith(
                                      fontSize: 14,
                                      fontWeight: value == selected ? FontWeight.w700 : FontWeight.w600,
                                      color: value == selected ? cs.onSurface : cs.onSurfaceVariant,
                                    ),
                                    child: _SegmentLabel(labelOf(value)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wraps labels at spaces onto two lines and shrinks them when needed to keep localized choices readable.
class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final TextStyle style = DefaultTextStyle.of(context).style;
      final double fontSize = style.fontSize ?? 14;
      final double reader = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
      final TextDirection direction = Directionality.of(context);
      bool fits(double scale) {
        final TextPainter words = TextPainter(
          text: TextSpan(text: label.replaceAll(' ', '\n'), style: style),
          textDirection: direction,
          textScaler: TextScaler.linear(scale),
        )..layout();
        final TextPainter lines = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: direction,
          textScaler: TextScaler.linear(scale),
          maxLines: 2,
        )..layout(maxWidth: constraints.maxWidth);
        final bool ok = words.width <= constraints.maxWidth && !lines.didExceedMaxLines;
        words.dispose();
        lines.dispose();
        return ok;
      }

      double scale = reader;
      for (int i = 0; i < 12 && !fits(scale); i++) {
        scale *= 0.92;
      }
      return Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        textScaler: scale == reader ? null : TextScaler.linear(scale),
      );
    },
  );
}
