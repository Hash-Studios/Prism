import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/content_reports/content_report_repository.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Reason keys must match Cloud Function [ALLOWED_REASONS].
const List<String> kContentReportReasons = <String>['copyright', 'harassment', 'sexual', 'spam', 'other'];

String? _cachedContentReportAppVersion;
Future<String>? _pendingContentReportAppVersion;

Future<String> _resolveContentReportAppVersion() {
  final String? cached = _cachedContentReportAppVersion;
  if (cached != null) return Future<String>.value(cached);
  return _pendingContentReportAppVersion ??= PackageInfo.fromPlatform()
      .then((PackageInfo info) {
        final String version = '${info.version}+${info.buildNumber}';
        _cachedContentReportAppVersion = version;
        return version;
      })
      .catchError((Object error, StackTrace stackTrace) {
        logger.w('Could not read app version for content report', error: error, stackTrace: stackTrace);
        return '';
      })
      .whenComplete(() => _pendingContentReportAppVersion = null);
}

String _contentReportReasonLabel(String wire, AppLocalizations l10n) => switch (wire) {
  'copyright' => l10n.coreReportReasonCopyright,
  'harassment' => l10n.coreReportReasonHarassment,
  'sexual' => l10n.coreReportReasonSexual,
  'spam' => l10n.coreReportReasonSpam,
  _ => l10n.coreReportReasonOther,
};

/// Opens the report sheet. A guest gets the sign-in sheet first, and the report sheet opens again after sign-in.
///
/// [onBlockCreator] adds "Also block this creator" to the "Report sent" snackbar. [onSubmitted] runs after the server
/// accepts the report.
Future<void> showContentReportSheet(
  BuildContext context, {
  required String contentType,
  required String targetFirestoreDocId,
  String? subtitle,
  VoidCallback? onBlockCreator,
  VoidCallback? onSubmitted,
  String? initialReason,
  String? initialDetails,
}) async {
  if (!context.mounted) {
    return;
  }
  // The server takes reports about public content from real accounts only.
  final bool ownContent = const <String>{'aiGeneration', 'photoJob'}.contains(contentType);
  if (!FirebaseInit.hasDefaultApp ||
      FirebaseAuth.instance.currentUser == null ||
      (app_state.prismUser.nameless && !ownContent)) {
    toasts.error(context.l10n.coreSignInToReportContent);
    googleSignInPopUp(context, () {
      if (!context.mounted) return;
      unawaited(
        showContentReportSheet(
          context,
          contentType: contentType,
          targetFirestoreDocId: targetFirestoreDocId,
          subtitle: subtitle,
          onBlockCreator: onBlockCreator,
          onSubmitted: onSubmitted,
          initialReason: initialReason,
          initialDetails: initialDetails,
        ),
      );
    }, triggerSource: 'content_report.$contentType');
    return;
  }

  PrismHaptics.tap();
  await showPrismSheet<void>(
    context,
    routeName: 'content_report_sheet',
    dismissKeyboardOnDrag: true,
    builder: (BuildContext sheetContext) {
      return ContentReportSheetBody(
        contentType: contentType,
        targetFirestoreDocId: targetFirestoreDocId,
        subtitle: subtitle,
        onBlockCreator: onBlockCreator,
        onSubmitted: onSubmitted,
        initialReason: initialReason,
        initialDetails: initialDetails,
      );
    },
  );
}

/// The content of the report sheet. Exposed so tests can pump it without signing in.
@visibleForTesting
class ContentReportSheetBody extends StatefulWidget {
  const ContentReportSheetBody({
    required this.contentType,
    required this.targetFirestoreDocId,
    this.subtitle,
    this.onBlockCreator,
    this.onSubmitted,
    this.initialReason,
    this.initialDetails,
  });

  final String contentType;
  final String targetFirestoreDocId;
  final String? subtitle;
  final VoidCallback? onBlockCreator;
  final VoidCallback? onSubmitted;

  /// Preselected reason. Ignored unless it is in [kContentReportReasons].
  final String? initialReason;
  final String? initialDetails;

  @override
  State<ContentReportSheetBody> createState() => ContentReportSheetBodyState();
}

String _contentTypeLabel(String contentType, AppLocalizations l10n) {
  switch (contentType) {
    case 'user':
      return l10n.coreContentReportUser;
    case 'comment':
      return l10n.coreContentReportComment;
    case 'place':
      return l10n.placeTitle;
    default:
      return l10n.coreContentReportWallpaper;
  }
}

@visibleForTesting
class ContentReportSheetBodyState extends State<ContentReportSheetBody> {
  late String? _selectedWire = kContentReportReasons.contains(widget.initialReason) ? widget.initialReason : null;
  late final TextEditingController _details = TextEditingController(text: widget.initialDetails);
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  bool _submitting = false;
  bool _submitAttempted = false;

  @visibleForTesting
  static void resetAppVersionCache() {
    _cachedContentReportAppVersion = null;
    _pendingContentReportAppVersion = null;
  }

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
    unawaited(analytics.track(ContentReportOpenedEvent(contentType: widget.contentType)));
  }

  @override
  void dispose() {
    if (!_submitAttempted) {
      unawaited(
        analytics.track(
          ContentReportDismissedEvent(
            contentType: widget.contentType,
            hadReason: _selectedWire != null,
            durationMs: _dwell.finish(),
          ),
        ),
      );
    }
    _dwell.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final AppLocalizations l10n = context.l10n;
    final String? reason = _selectedWire;
    if (reason == null || reason.isEmpty) {
      toasts.error(l10n.coreChooseReportReason);
      return;
    }
    setState(() => _submitting = true);
    _submitAttempted = true;
    final String contentType = widget.contentType;
    final String targetFirestoreDocId = widget.targetFirestoreDocId;
    final String details = _details.text;
    final VoidCallback? onSubmitted = widget.onSubmitted;
    final ContentReportRepository repo = getIt<ContentReportRepository>();

    final String appVersion = await _resolveContentReportAppVersion();
    final Result<void> result;
    try {
      result = await repo.submitReport(
        contentType: contentType,
        targetFirestoreDocId: targetFirestoreDocId,
        reason: reason,
        details: details,
        appVersion: appVersion,
      );
    } catch (error, stackTrace) {
      logger.w('Content report submit threw', error: error, stackTrace: stackTrace);
      unawaited(
        analytics.track(
          ContentReportSubmitEvent(
            contentType: contentType,
            result: BinaryResultValue.failure,
            reason: analyticsErrorCode(error),
          ),
        ),
      );
      if (mounted) setState(() => _submitting = false);
      toasts.error(l10n.coreReportCouldNotSubmit);
      return;
    }

    // The user can close the sheet while the report is on its way.
    result.fold(
      onFailure: (f) => analytics.track(
        ContentReportSubmitEvent(
          contentType: contentType,
          result: BinaryResultValue.failure,
          reason: analyticsErrorCode(f),
        ),
      ),
      onSuccess: (_) {
        analytics.track(
          ContentReportSubmitEvent(contentType: contentType, result: BinaryResultValue.success, reason: reason),
        );
        onSubmitted?.call();
      },
    );
    if (!mounted) return;
    setState(() => _submitting = false);

    result.fold(
      onFailure: (_) => toasts.error(l10n.coreReportCouldNotSubmit),
      onSuccess: (_) {
        final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
        final VoidCallback? blockCreator = widget.onBlockCreator;
        Navigator.of(context).pop();
        if (messenger == null || blockCreator == null) {
          toasts.success(l10n.coreReportSent);
        } else {
          // The snackbar plays no haptic, unlike toasts.success.
          PrismHaptics.success();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(l10n.coreReportSent),
                action: SnackBarAction(label: l10n.coreBlockCreatorAfterReport, onPressed: blockCreator),
              ),
            );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String label = _contentTypeLabel(widget.contentType, l10n);
    final String? subtitle = widget.subtitle;
    return PrismSheetBody(
      title: l10n.coreReport,
      // Some languages need the article to agree with "folder", so the folder prompt is its own sentence.
      message: widget.contentType == 'folder'
          ? l10n.coreContentReportWhyFolder
          : subtitle == null || subtitle.isEmpty
          ? l10n.coreContentReportWhy(label)
          : l10n.coreContentReportWhyWithDetails(label, subtitle),
      actions: <Widget>[
        PrismButton(label: l10n.coreSendReport, expand: true, haptic: false, loading: _submitting, onPressed: _submit),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PrismGroup(
            children: <Widget>[
              for (final String wire in kContentReportReasons)
                Semantics(
                  inMutuallyExclusiveGroup: true,
                  selected: _selectedWire == wire,
                  child: PrismRow(
                    title: _contentReportReasonLabel(wire, l10n),
                    trailing: _ReasonTick(selected: _selectedWire == wire),
                    onTap: _submitting
                        ? null
                        : () {
                            PrismHaptics.selection();
                            setState(() => _selectedWire = wire);
                          },
                  ),
                ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          PrismTextField(
            controller: _details,
            enabled: !_submitting,
            label: l10n.coreReportDetailsOptional,
            hint: l10n.coreReportDetailsHint,
            minLines: 3,
            maxLines: 3,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
          ),
        ],
      ),
    );
  }
}

/// The round tick at the end of a reason row.
class _ReasonTick extends StatelessWidget {
  const _ReasonTick({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: context.motion(PrismDurations.fast),
      curve: PrismCurves.enter,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? cs.primary : Colors.transparent,
        border: Border.all(color: selected ? cs.primary : cs.onSurface.withValues(alpha: 0.25), width: 1.5),
      ),
      child: AnimatedOpacity(
        duration: context.motion(PrismDurations.fast),
        opacity: selected ? 1 : 0,
        child: Icon(Icons.check_rounded, size: 16, color: cs.onPrimary),
      ),
    );
  }
}
