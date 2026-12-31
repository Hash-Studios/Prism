import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_duo_composition.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

class AiDuoFields extends StatelessWidget {
  const AiDuoFields({super.key, required this.folded, required this.revealed, required this.enabled});

  final TextEditingController folded;
  final TextEditingController revealed;
  final bool enabled;

  static InputBorder? _multilineCorner(InputBorder? border) => border is OutlineInputBorder
      ? border.copyWith(borderRadius: const BorderRadius.all(Radius.circular(PrismRadius.card)))
      : border;

  static InputDecoration _decoration(BuildContext context, {required String label, required String hint}) {
    final InputDecorationThemeData theme = Theme.of(context).inputDecorationTheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      border: _multilineCorner(theme.border),
      enabledBorder: _multilineCorner(theme.enabledBorder),
      focusedBorder: _multilineCorner(theme.focusedBorder),
      errorBorder: _multilineCorner(theme.errorBorder),
      focusedErrorBorder: _multilineCorner(theme.focusedErrorBorder),
      disabledBorder: _multilineCorner(theme.disabledBorder),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(l10n.duoPresetNotice, style: PrismTextStyles.caption(context)),
        const SizedBox(height: PrismSpace.md),
        TextField(
          controller: folded,
          enabled: enabled,
          maxLength: AiDuoComposition.maxPromptChars,
          minLines: 2,
          maxLines: 4,
          decoration: _decoration(context, label: l10n.duoFoldedPromptLabel, hint: l10n.duoFoldedPromptExample),
        ),
        const SizedBox(height: PrismSpace.sm),
        TextField(
          controller: revealed,
          enabled: enabled,
          maxLength: AiDuoComposition.maxPromptChars,
          minLines: 2,
          maxLines: 4,
          decoration: _decoration(context, label: l10n.duoRevealedPromptLabel, hint: l10n.duoRevealedPromptExample),
        ),
      ],
    );
  }
}
