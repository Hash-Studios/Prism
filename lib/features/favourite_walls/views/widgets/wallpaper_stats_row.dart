import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Favourites and views for a wallpaper. A zero count is noise: views hide at 0, and the heart shows without a number
/// until someone favourites the wall. Screen readers still hear the favourite count.
///
/// With [onFavouriteTap] it is only the heart toggle for a wallpaper tile: a white 18 point glyph on a 32 point black
/// circle in a 44 point target, drawn on the image. Tiles show no counts.
class WallpaperStatsRow extends StatelessWidget {
  const WallpaperStatsRow({
    super.key,
    this.favourites,
    this.views,
    this.onFavouriteTap,
    this.favouriteEnabled = true,
    this.favouriteActionLabel,
    this.favouriteSaved = false,
    this.favouriteIcon,
  });

  final int? favourites;
  final int? views;
  final VoidCallback? onFavouriteTap;
  final bool favouriteEnabled;
  final String? favouriteActionLabel;
  final bool favouriteSaved;
  final IconData? favouriteIcon;

  static const BoxDecoration _heartBackdrop = BoxDecoration(
    color: Color.from(alpha: 0.5, red: 0, green: 0, blue: 0),
    shape: BoxShape.circle,
  );
  static final Map<String, NumberFormat> _compactFormatters = <String, NumberFormat>{};

  static NumberFormat _compactFormatter(String localeName) => _compactFormatters.putIfAbsent(
    localeName,
    () => NumberFormat.compact(locale: localeName)..maximumFractionDigits = 1,
  );

  @override
  Widget build(BuildContext context) {
    final int? safeFavourites = favourites != null && favourites! >= 0 ? favourites : null;
    final int? safeViews = views != null && views! > 0 ? views : null;
    if (safeFavourites == null && safeViews == null && onFavouriteTap == null) return const SizedBox.shrink();

    if (onFavouriteTap != null) {
      final String? favouriteLabel = safeFavourites == null
          ? null
          : context.l10n.wallpaperFavouriteCount(safeFavourites);
      final String semanticsLabel = favouriteLabel == null
          ? (favouriteActionLabel ?? '')
          : favouriteActionLabel == null
          ? favouriteLabel
          : '$favouriteActionLabel, $favouriteLabel';
      return Tooltip(
        message: favouriteActionLabel ?? '',
        child: Semantics(
          container: true,
          button: true,
          enabled: favouriteEnabled,
          toggled: favouriteSaved,
          label: semanticsLabel,
          onTap: favouriteEnabled ? onFavouriteTap : null,
          child: ExcludeSemantics(
            // Its own transparent Material, so the ink shows over the image, not on the page under it.
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: favouriteEnabled ? onFavouriteTap : null,
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: _heartBackdrop,
                      child: Icon(favouriteIcon ?? PrismIcons.favoriteFilled, size: 18, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final TextStyle style = PrismTextStyles.caption(context).copyWith(fontSize: 13, fontWeight: FontWeight.w600);
    final NumberFormat formatter = _compactFormatter(l10n.localeName);
    final favouriteLabel = safeFavourites == null ? null : l10n.wallpaperFavouriteCount(safeFavourites);
    final viewLabel = safeViews == null ? null : l10n.wallpaperViewCount(safeViews);
    final String? favouriteCount = safeFavourites == null || safeFavourites == 0
        ? null
        : formatter.format(safeFavourites);
    final Widget favourite = Semantics(
      container: true,
      label: favouriteLabel,
      child: ExcludeSemantics(
        child: _Stat(
          icon: favouriteIcon ?? PrismIcons.favoriteFilled,
          count: favouriteCount,
          iconColor: scheme.onSurfaceVariant,
          style: style,
        ),
      ),
    );

    return Row(
      children: [
        if (safeFavourites != null) Flexible(child: favourite),
        if (safeFavourites != null && safeViews != null) const SizedBox(width: 4),
        if (safeViews != null)
          Flexible(
            child: Semantics(
              container: true,
              label: viewLabel,
              child: ExcludeSemantics(
                child: _Stat(
                  icon: PrismIcons.barChart,
                  count: formatter.format(safeViews),
                  iconColor: scheme.onSurfaceVariant,
                  style: style,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.count, required this.iconColor, required this.style});

  final IconData? icon;
  final String? count;
  final Color iconColor;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null) ...[Icon(icon, size: 17, color: iconColor), if (count != null) const SizedBox(width: 4)],
      if (count != null)
        Flexible(
          child: Text(count!, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
    ],
  );
}
