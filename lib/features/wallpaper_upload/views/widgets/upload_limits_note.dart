import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/upload/upload_failure.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// The upload rules a person needs before they pick a photo: free uploads left this week and the file size limit.
class UploadLimitsNote extends StatelessWidget {
  const UploadLimitsNote({super.key, required this.remainingFree, required this.isExact});

  /// Free uploads left this week, or null for an account without a weekly limit.
  final int? remainingFree;

  /// False while the server count is unknown. The note then shows the written rule, unless this device alone already used
  /// every upload.
  final bool isExact;

  @override
  Widget build(BuildContext context) {
    final TextStyle caption = PrismTextStyles.caption(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (remainingFree case final int remaining) ...<Widget>[
          Text(
            isExact || remaining == 0
                ? context.l10n.wallpaperUploadQuotaRemaining(remaining, UploadQuota.freeUploadsPerWeek)
                : context.l10n.wallpaperUploadFreeQuotaMessage(UploadQuota.freeUploadsPerWeek),
            style: PrismTextStyles.body(context).copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: PrismSpace.xxs),
          if (remaining == 0) Text(context.l10n.uploadQuotaResetNote, style: caption),
        ],
        Text(context.l10n.uploadPhotoSizeLimit(maxUploadBytes ~/ (1024 * 1024)), style: caption),
      ],
    );
  }
}
