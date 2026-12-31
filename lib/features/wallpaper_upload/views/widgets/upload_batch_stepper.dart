import 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// "Wallpaper 2 of 3" with one mark per image: sent, not sent, current or waiting.
class UploadBatchStepper extends StatelessWidget {
  const UploadBatchStepper({super.key, required this.batch});

  final UploadBatch batch;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String label = context.l10n.wallpaperUploadBatchPosition(batch.position, batch.total);
    return Semantics(
      label: context.l10n.wallpaperUploadBatchSubmitted(label, batch.submittedCount),
      excludeSemantics: true,
      child: Row(
        children: <Widget>[
          Text(label, style: PrismTextStyles.rowTitle(context).copyWith(color: colors.onSurface)),
          const SizedBox(width: 12),
          for (int i = 0; i < batch.total; i++) ...<Widget>[_mark(colors, i), const SizedBox(width: 6)],
        ],
      ),
    );
  }

  Widget _mark(ColorScheme colors, int i) {
    if (i == batch.index) return Icon(PrismIcons.radioButtonChecked, size: 16, color: colors.primary);
    return switch (batch.outcomes[i]) {
      UploadItemOutcome.submitted => Icon(PrismIcons.checkCircleFilled, size: 16, color: colors.primary),
      UploadItemOutcome.skipped => Icon(PrismIcons.removeCircle, size: 16, color: colors.onSurfaceVariant),
      UploadItemOutcome.failed => Icon(PrismIcons.error, size: 16, color: colors.error),
      UploadItemOutcome.pending => Icon(PrismIcons.radioButtonUnchecked, size: 16, color: colors.onSurfaceVariant),
    };
  }
}
