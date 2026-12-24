import 'dart:async';

import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/reject_reasons.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/material.dart';

typedef RejectReasonDraft = ({String reason, RejectReason? picked});

/// Asks for a reason, then runs [onSubmit] with it. The sheet stays open, with the reason kept, when saving fails.
Future<void> showRejectReasonSheet(
  BuildContext context, {
  required Future<void> Function(String reason, RejectReason? picked) onSubmit,
  String? title,
  String? confirmLabel,
  RejectReasonDraft? draft,
}) {
  return showPrismSheet<void>(
    context,
    swipeDismissible: false,
    dismissKeyboardOnDrag: true,
    builder: (_) => _RejectReasonSheet(
      title: title ?? context.l10n.adminRejectWallpaper,
      confirmLabel: confirmLabel ?? context.l10n.adminRejectWallpaper,
      onSubmit: onSubmit,
      draft: draft,
    ),
  );
}

class _RejectReasonSheet extends StatefulWidget {
  const _RejectReasonSheet({required this.title, required this.confirmLabel, required this.onSubmit, this.draft});

  final String title;
  final String confirmLabel;
  final Future<void> Function(String reason, RejectReason? picked) onSubmit;
  final RejectReasonDraft? draft;

  @override
  State<_RejectReasonSheet> createState() => _RejectReasonSheetState();
}

class _RejectReasonSheetState extends State<_RejectReasonSheet> {
  late final TextEditingController _controller = TextEditingController(text: widget.draft?.reason);
  bool _isSaving = false;
  String? _errorMessage;
  late RejectReason? _picked = widget.draft?.picked;

  String _reasonLabel(RejectReason reason) => switch (reason) {
    RejectReason.lowResolution => context.l10n.adminReasonLowResolution,
    RejectReason.watermark => context.l10n.adminReasonWatermark,
    RejectReason.blurry => context.l10n.adminReasonBlurry,
    RejectReason.copyright => context.l10n.adminReasonCopyright,
    RejectReason.duplicate => context.l10n.adminReasonDuplicate,
    RejectReason.notWallpaper => context.l10n.adminReasonNotWallpaper,
    RejectReason.other => context.l10n.adminReasonOther,
  };

  String _reasonText(RejectReason reason) => switch (reason) {
    RejectReason.lowResolution => context.l10n.adminReasonLowResolutionBody,
    RejectReason.watermark => context.l10n.adminReasonWatermarkBody,
    RejectReason.blurry => context.l10n.adminReasonBlurryBody,
    RejectReason.copyright => context.l10n.adminReasonCopyrightBody,
    RejectReason.duplicate => context.l10n.adminReasonDuplicateBody,
    RejectReason.notWallpaper => context.l10n.adminReasonNotWallpaperBody,
    RejectReason.other => '',
  };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// A preset fills the creator-facing text. "Other" clears it.
  void _pick(RejectReason reason) {
    PrismHaptics.selection();
    setState(() {
      _picked = reason;
      _controller.text = _reasonText(reason);
      _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
      _errorMessage = null;
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final String reason = _controller.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorMessage = context.l10n.adminRejectReasonRequired);
      return;
    }
    _isSaving = true;
    bool settled = false;
    final Future<void> submission = Future<void>.sync(() => widget.onSubmit(reason, _picked));
    final Future<void> handling = submission.then(
      (_) {
        settled = true;
        if (mounted) Navigator.of(context).pop();
      },
      onError: (Object error, StackTrace stackTrace) {
        settled = true;
        logger.e('Admin reject failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
        if (mounted) {
          setState(() {
            _isSaving = false;
            _errorMessage = context.l10n.adminRejectSaveFailed;
          });
        }
      },
    );
    // Defer showing the loading spinner by one microtask so synchronous/optimistic callbacks
    // pop immediately without flashing a loading state, while async submissions still show progress.
    scheduleMicrotask(() {
      if (!settled && mounted) {
        setState(() => _errorMessage = null);
      }
    });
    await handling;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSaving,
      child: PrismSheetBody(
        title: widget.title,
        message: context.l10n.adminCreatorWillSeeFeedback,
        actions: <Widget>[
          PrismButton(label: widget.confirmLabel, expand: true, loading: _isSaving, onPressed: _submit),
          PrismButton(
            label: context.l10n.adminCancel,
            expand: true,
            variant: PrismButtonVariant.ghost,
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: PrismSpace.xs,
              runSpacing: PrismSpace.xs,
              children: <Widget>[
                for (final RejectReason reason in rejectReasons)
                  PrismChip(
                    label: _reasonLabel(reason),
                    selected: _picked == reason,
                    onTap: _isSaving ? null : () => _pick(reason),
                  ),
              ],
            ),
            const SizedBox(height: PrismSpace.md),
            PrismTextField(
              controller: _controller,
              label: context.l10n.adminReasonLabel,
              hint: context.l10n.adminReasonHint,
              error: _errorMessage,
              enabled: !_isSaving,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {
                _picked = null;
                _errorMessage = null;
              }),
            ),
          ],
        ),
      ),
    );
  }
}
