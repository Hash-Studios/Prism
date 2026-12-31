import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

class LiveStylePicker<T> extends StatelessWidget {
  const LiveStylePicker({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.isLocked,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final bool Function(T value) isLocked;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final Color selectedInk = Theme.of(context).colorScheme.onPrimaryContainer;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        for (final T value in values)
          ChoiceChip(
            avatar: isLocked(value) ? Icon(PrismIcons.lock, color: value == selected ? selectedInk : null) : null,
            label: Text(label(value)),
            selected: value == selected,
            onSelected: (_) {
              PrismHaptics.selection();
              onSelected(value);
            },
          ),
      ],
    );
  }
}
