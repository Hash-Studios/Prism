import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/accent_contrast.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// The labelled accent button at the end of the action row on the wallpaper detail screen. A spinner takes the place
/// of the label while [isLoading], and the button keeps its width.
class PrimaryActionPill extends StatelessWidget {
  const PrimaryActionPill({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.isLoading,
    this.cost,
    this.note,
  });

  final String label;
  final String semanticLabel;
  final bool isLoading;

  /// Coins the action spends, shown after the label with a coin icon.
  final int? cost;

  /// A short second line, such as the free saves left.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final Color background = Theme.of(context).colorScheme.primary;
    final Color foreground = onColor(background);
    final TextStyle style = TextStyle(
      color: foreground,
      fontFamily: PrismFonts.proximaNova,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: background,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(PrismRadius.md))),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: note == null ? 13 : 6),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Opacity(
                opacity: isLoading ? 0 : 1,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            label,
                            style: style,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (cost case final int cost) ...<Widget>[
                          const SizedBox(width: PrismSpace.xs),
                          const PrismCoinIcon(size: 14),
                          const SizedBox(width: PrismSpace.xxs),
                          Text('$cost', style: style, maxLines: 1, softWrap: false),
                        ],
                      ],
                    ),
                    if (note case final String note)
                      Text(
                        note,
                        style: style.copyWith(fontSize: 12, height: 1.2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (isLoading)
                Positioned.fill(
                  child: Center(child: PrismSpinner(size: 16, color: foreground)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
