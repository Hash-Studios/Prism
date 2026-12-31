import 'package:flutter/material.dart';
import 'package:prism_design/src/theme/prism_colors.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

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
