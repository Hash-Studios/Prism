import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// A text field with its label above it. The look comes from the theme's input decoration.
class PrismTextField extends StatelessWidget {
  const PrismTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.helper,
    this.error,
    this.prefixIcon,
    this.prefixText,
    this.suffix,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.obscureText = false,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? helper;

  /// Shown in the error colour under the field. Says what is wrong and how to fix it.
  final String? error;
  final IconData? prefixIcon;

  /// Fixed text before the value, for example '@'.
  final String? prefixText;
  final Widget? suffix;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final bool autocorrect;
  final bool enableSuggestions;

  /// Hides the typed text, for a password.
  final bool obscureText;

  static InputBorder? _corner(InputBorder? border) => border is OutlineInputBorder
      ? border.copyWith(borderRadius: const BorderRadius.all(Radius.circular(PrismRadius.card)))
      : border;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final InputDecorationThemeData theme = Theme.of(context).inputDecorationTheme;
    final bool tall = maxLines != 1;
    final Widget field = TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: enabled,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      obscureText: obscureText,
      maxLines: maxLines,
      minLines: minLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: PrismTextStyles.rowTitle(context).copyWith(fontSize: 16, fontWeight: FontWeight.w500),
      cursorColor: cs.primary,
      decoration: InputDecoration(
        hintText: hint,
        helperText: helper,
        helperMaxLines: 8,
        errorText: error,
        errorMaxLines: 8,
        prefixIcon: prefixIcon == null ? null : Icon(prefixIcon, size: 20),
        prefixText: prefixText,
        prefixStyle: PrismTextStyles.body(context).copyWith(fontSize: 16),
        suffixIcon: suffix,
        // The full round corner of a one-line field would cut into a taller one.
        border: tall ? _corner(theme.border) : null,
        enabledBorder: tall ? _corner(theme.enabledBorder) : null,
        focusedBorder: tall ? _corner(theme.focusedBorder) : null,
        errorBorder: tall ? _corner(theme.errorBorder) : null,
        focusedErrorBorder: tall ? _corner(theme.focusedErrorBorder) : null,
        disabledBorder: tall ? _corner(theme.disabledBorder) : null,
      ),
    );
    if (label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsetsDirectional.only(start: PrismSpace.md, bottom: PrismSpace.xs),
          child: Text(
            label!,
            style: PrismTextStyles.caption(context).copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        field,
      ],
    );
  }
}
