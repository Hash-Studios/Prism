import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/reject_reasons.dart';
import 'package:Prism/features/admin_review/views/widgets/desktop_submission_card.dart';
import 'package:Prism/features/admin_review/views/widgets/reject_reason_sheet.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The Desktop tab: pending desktop versions, each approved or rejected from its card.
class DesktopSubmissionQueue extends StatefulWidget {
  const DesktopSubmissionQueue({
    super.key,
    required this.repository,
    this.cubit,
    this.queueStream,
    this.onRetry,
    this.onHiddenIdsChanged,
    this.rejectionDrafts,
  });

  final DesktopSubmissionRepository repository;
  final DesktopReviewQueueCubit? cubit;
  final Stream<List<DesktopSubmission>>? queueStream;
  final VoidCallback? onRetry;
  final ValueChanged<Set<String>>? onHiddenIdsChanged;
  final Map<String, RejectReasonDraft>? rejectionDrafts;

  @override
  State<DesktopSubmissionQueue> createState() => _DesktopSubmissionQueueState();
}

class _DesktopSubmissionQueueState extends State<DesktopSubmissionQueue> {
  late DesktopReviewQueueCubit _queue;
  late bool _ownsCubit;
  final Map<String, RejectReasonDraft> _localRejectionDrafts = {};

  @override
  void initState() {
    super.initState();
    _initCubit();
  }

  void _initCubit() {
    final DesktopReviewQueueCubit? external = widget.cubit;
    if (external != null) {
      _queue = external;
      _ownsCubit = false;
    } else {
      _queue = DesktopReviewQueueCubit(
        widget.repository,
        queueStream: widget.queueStream,
        onHiddenIdsChanged: (Set<String> hiddenIds) => widget.onHiddenIdsChanged?.call(hiddenIds),
      )..start();
      _ownsCubit = true;
    }
  }

  @override
  void didUpdateWidget(covariant DesktopSubmissionQueue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      if (_ownsCubit) {
        unawaited(_queue.close());
      }
      _initCubit();
    } else if (_ownsCubit && oldWidget.queueStream != widget.queueStream) {
      _queue.updateStream(widget.queueStream);
    }
  }

  @override
  void dispose() {
    if (_ownsCubit) {
      unawaited(_queue.close());
    }
    super.dispose();
  }

  void _retry() {
    PrismHaptics.tap();
    final VoidCallback? onRetry = widget.onRetry;
    if (onRetry != null) {
      onRetry();
    } else {
      _queue.retry();
    }
  }

  Future<void> _approve(DesktopSubmission submission) {
    final AppLocalizations l10n = context.l10n;
    PrismHaptics.tap();
    toasts.success(l10n.adminDesktopApproved);
    unawaited(
      _queue.approve(submission).then((DesktopReviewOutcome outcome) {
        switch (outcome) {
          case DesktopReviewOutcome.done:
            unawaited(analytics.track(DesktopUploadApprovedEvent(wallId: submission.shareId)));
          case DesktopReviewOutcome.wallUnavailable:
            toasts.error(l10n.adminDesktopWallUnavailable);
          case DesktopReviewOutcome.failed:
            toasts.error(l10n.coreSomethingWentWrong);
        }
      }),
    );
    return Future<void>.value();
  }

  Future<void> _reject(DesktopSubmission submission) {
    final AppLocalizations l10n = context.l10n;
    final drafts = widget.rejectionDrafts ?? _localRejectionDrafts;
    return showRejectReasonSheet(
      context,
      title: l10n.adminDesktopRejectTitle,
      confirmLabel: l10n.adminDesktopRejectTitle,
      draft: drafts[submission.id],
      onSubmit: (String reason, RejectReason? picked) {
        final String reasonCode = picked?.name ?? 'other';
        drafts[submission.id] = (reason: reason, picked: picked);
        PrismHaptics.tap();
        toasts.success(l10n.adminDesktopRejected);
        unawaited(
          _queue
              .reject(submission, reason: reason, reasonCode: reasonCode)
              .then((_) {
                drafts.remove(submission.id);
                unawaited(analytics.track(DesktopUploadRejectedEvent(wallId: submission.shareId, reason: reasonCode)));
              })
              .catchError((Object _, StackTrace _) {
                toasts.error(l10n.adminRejectSaveFailed);
              }),
        );
        return Future<void>.value();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DesktopReviewQueueCubit, DesktopReviewQueueState>(
      bloc: _queue,
      builder: (BuildContext context, DesktopReviewQueueState queue) {
        if (queue.error) {
          return GlintState(
            kind: GlintStateKind.error,
            title: context.l10n.adminDesktopLoadError,
            body: context.l10n.adminCheckConnectionRetry,
            actionLabel: context.l10n.adminTryAgain,
            onAction: _retry,
          );
        }
        final List<DesktopSubmission>? loaded = queue.submissions;
        if (loaded == null) {
          return PrismSkeleton.cards(height: 240);
        }
        if (loaded.isEmpty) {
          return GlintState(
            kind: GlintStateKind.nothingNew,
            title: context.l10n.adminDesktopEmptyTitle,
            body: context.l10n.adminDesktopEmptyBody,
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xxl),
          itemCount: loaded.length,
          separatorBuilder: (_, _) => const SizedBox(height: PrismSpace.sm),
          findItemIndexCallback: (Key key) {
            final int index = loaded.indexWhere(
              (DesktopSubmission s) => 'desktop-${s.id}' == (key as ValueKey<String>).value,
            );
            return index < 0 ? null : index;
          },
          itemBuilder: (BuildContext context, int index) {
            final DesktopSubmission submission = loaded[index];
            return KeyedSubtree(
              key: ValueKey<String>('desktop-${submission.id}'),
              child: DesktopSubmissionCard(
                submission: submission,
                onApprove: () => _approve(submission),
                onReject: () => _reject(submission),
              ),
            );
          },
        );
      },
    );
  }
}
