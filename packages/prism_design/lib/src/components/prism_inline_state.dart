import 'package:flutter/material.dart';
import 'package:prism_design/src/components/prism_button.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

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
