import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// The search field of the wallpaper and creator search pages: a 48 point pill with a search icon, and a clear button
/// once there is text. Clearing calls [onChanged] with an empty string.
class PrismSearchField extends StatefulWidget {
  const PrismSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  State<PrismSearchField> createState() => _PrismSearchFieldState();
}

class _PrismSearchFieldState extends State<PrismSearchField> {
  FocusNode? _ownFocus;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final TextStyle text = PrismTextStyles.rowTitle(context);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => AnimatedContainer(
        duration: context.motion(PrismDurations.fast),
        curve: PrismCurves.enter,
        height: 48,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(PrismRadius.search),
          border: Border.all(color: _focus.hasFocus ? cs.primary : cs.surfaceContainerHighest),
        ),
        child: child,
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(width: PrismSpace.md),
          Icon(PrismIcons.search, size: 22, color: cs.onSurfaceVariant),
          const SizedBox(width: PrismSpace.xs),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              textInputAction: TextInputAction.search,
              textAlignVertical: TextAlignVertical.center,
              cursorColor: cs.primary,
              style: text,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              decoration: InputDecoration(
                // The theme pads fields 16 by 15. In a 48 pill that keeps the text off centre.
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: widget.hint,
                hintStyle: text.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox(width: PrismSpace.md)
                : PrismIconButton(
                    icon: PrismIcons.close,
                    tooltip: context.l10n.accountClearSearch,
                    iconSize: 20,
                    filled: false,
                    onPressed: _clear,
                  ),
          ),
        ],
      ),
    );
  }
}
