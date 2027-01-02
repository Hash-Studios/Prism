import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Asks which app, launcher or icon look it is: a short list, or any name the user types.
Future<SetupPart?> showSetupPartSheet(
  BuildContext context, {
  required String title,
  required String hint,
  required List<SetupPart> suggestions,
  required String Function(SetupPart part) labelOf,
  SetupPart? selected,
}) => showPrismSheet<SetupPart>(
  context,
  routeName: 'setup_part_sheet',
  dismissKeyboardOnDrag: true,
  builder: (_) => _PartSheet(title: title, hint: hint, suggestions: suggestions, labelOf: labelOf, selected: selected),
);

class _PartSheet extends StatefulWidget {
  const _PartSheet({
    required this.title,
    required this.hint,
    required this.suggestions,
    required this.labelOf,
    required this.selected,
  });

  final String title;
  final String hint;
  final List<SetupPart> suggestions;
  final String Function(SetupPart part) labelOf;
  final SetupPart? selected;

  @override
  State<_PartSheet> createState() => _PartSheetState();
}

class _PartSheetState extends State<_PartSheet> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(SetupPart part) {
    PrismHaptics.selection();
    Navigator.of(context).pop(part);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String typed = _name.text.trim();
    final String query = typed.toLowerCase();
    final List<SetupPart> shown = <SetupPart>[
      ...widget.suggestions.where((SetupPart part) => widget.labelOf(part).toLowerCase().contains(query)),
    ];
    final bool known = shown.any((SetupPart part) => widget.labelOf(part).toLowerCase() == query);
    return PrismSheetBody(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismTextField(
            controller: _name,
            hint: widget.hint,
            prefixIcon: PrismIcons.search,
            maxLength: setupMaxPart,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (setupWords(typed).isNotEmpty) _pick(known ? shown.first : SetupPart(typed));
            },
          ),
          const SizedBox(height: PrismSpace.sm),
          PrismGroup(
            children: <Widget>[
              if (setupWords(typed).isNotEmpty && !known)
                PrismRow(icon: PrismIcons.add, title: l10n.setupsUseName(typed), onTap: () => _pick(SetupPart(typed))),
              for (final SetupPart part in shown)
                PrismRow(
                  icon: part.builtIn ? PrismIcons.smartphone : PrismIcons.shop,
                  title: widget.labelOf(part),
                  subtitle: part.builtIn ? l10n.setupsOnPhone : l10n.setupsFromStore,
                  trailing: part == widget.selected
                      ? Icon(PrismIcons.check, color: Theme.of(context).colorScheme.primary)
                      : const SizedBox.shrink(),
                  onTap: () => _pick(part),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
