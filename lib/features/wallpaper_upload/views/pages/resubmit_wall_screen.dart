import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/wallpaper_upload/biz/resubmission_cubit.dart';
import 'package:Prism/features/wallpaper_upload/biz/resubmission_seed.dart';
import 'package:Prism/features/wallpaper_upload/biz/submission_metadata.dart';
import 'package:Prism/features/wallpaper_upload/data/resubmission_repository.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/rejection_feedback.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/submission_metadata_form.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

class ResubmitWallScreen extends StatefulWidget {
  const ResubmitWallScreen({super.key, required this.rejectedDocId, this.cubit});
  final String rejectedDocId;
  final ResubmissionCubit? cubit;

  @override
  State<ResubmitWallScreen> createState() => _ResubmitWallScreenState();
}

class _ResubmitWallScreenState extends State<ResubmitWallScreen> {
  late final cubit =
      widget.cubit ??
      ResubmissionCubit(
        ResubmissionRepository(firestoreClient),
        uid: app_state.prismUser.id,
        email: app_state.prismUser.email,
      );
  final formKey = GlobalKey<SubmissionMetadataFormState>();
  SubmissionMetadata? metadata;
  bool picking = false;
  bool _trackedLoadResult = false;
  int? _used;

  @override
  void initState() {
    super.initState();
    unawaited(analytics.track(ResubmitWallActionEvent(action: 'opened', wallDocId: widget.rejectedDocId)));
    if (widget.cubit == null) cubit.load(widget.rejectedDocId);
    unawaited(_loadAttempts());
  }

  Future<void> _loadAttempts() async {
    final UploadLimits? limits = await UploadLimits.load(rejectedDocId: widget.rejectedDocId);
    if (mounted && limits != null) setState(() => _used = limits.resubmissionsUsed);
  }

  void _uploadNew() =>
      showPrismSheet<void>(context, routeName: 'upload_bottom_panel', builder: (_) => const UploadBottomPanel());

  @override
  void dispose() {
    if (widget.cubit == null) cubit.close();
    super.dispose();
  }

  Future<void> _choose() async {
    if (picking) return;
    FocusScope.of(context).unfocus();
    setState(() => picking = true);
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (mounted && picked != null && app_state.prismUser.id == cubit.uid) {
        unawaited(
          analytics.track(
            ResubmitWallActionEvent(action: 'image_replaced', imageState: 'replaced', wallDocId: widget.rejectedDocId),
          ),
        );
        cubit.chooseImage(File(picked.path));
      }
    } catch (_) {
      if (mounted) toasts.error(context.l10n.wallResubmitUnavailable);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _continue(ResubmissionPreparation preparation) async {
    if (app_state.prismUser.id != cubit.uid || preparation.original == null) return;
    if (formKey.currentState?.flush() == false) return;
    FocusScope.of(context).unfocus();
    final seed = preparation.seed;
    unawaited(analytics.track(ResubmitWallActionEvent(action: 'continued', wallDocId: seed.rejectedDocId)));
    await context.router.push(
      UploadWallRoute(
        image: preparation.original!,
        resubmission: ResubmissionSeed(
          rejectedDocId: seed.rejectedDocId,
          metadata: metadata ?? seed.metadata,
          previousReason: seed.previousReason,
        ),
      ),
    );
    if (mounted) unawaited(_loadAttempts());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ResubmissionCubit, ResubmissionState>(
    bloc: cubit,
    builder: (context, state) {
      final preparation = state.preparation;
      if (!state.loading && !_trackedLoadResult) {
        _trackedLoadResult = true;
        if (state.failed || preparation == null) {
          unawaited(analytics.track(ResubmitWallActionEvent(action: 'load_failed', wallDocId: widget.rejectedDocId)));
        } else {
          final String imageState = preparation.original != null
              ? 'kept'
              : preparation.unsupportedSource
              ? 'unsupported'
              : 'missing';
          unawaited(
            analytics.track(
              ResubmitWallActionEvent(action: 'loaded', imageState: imageState, wallDocId: widget.rejectedDocId),
            ),
          );
        }
      }
      if (_used case final int used when used >= maxResubmissions) {
        return PrismPage(
          title: context.l10n.wallResubmitTitle,
          body: GlintState(
            kind: GlintStateKind.empty,
            title: context.l10n.wallResubmitNoneLeft,
            body: context.l10n.wallResubmitLimit,
            actionLabel: context.l10n.wallResubmitUploadNew,
            onAction: _uploadNew,
          ),
        );
      }
      return PrismPage(
        title: context.l10n.wallResubmitTitle,
        bottomBar: preparation?.original == null
            ? null
            : PrismButton(label: context.l10n.wallpaperSave, expand: true, onPressed: () => _continue(preparation!)),
        body: state.loading
            ? PrismSkeleton.rows()
            : state.failed || preparation == null
            ? GlintState(
                kind: GlintStateKind.error,
                title: context.l10n.wallResubmitUnavailable,
                actionLabel: context.l10n.wallpaperTryAgain,
                onAction: () {
                  _trackedLoadResult = false;
                  unawaited(analytics.track(ResubmitWallActionEvent(action: 'retry', wallDocId: widget.rejectedDocId)));
                  cubit.load(widget.rejectedDocId);
                  unawaited(_loadAttempts());
                },
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(PrismSpace.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_used case final int used) ...<Widget>[
                      Text(
                        context.l10n.wallResubmitAttempt(used + 1, maxResubmissions),
                        style: PrismTextStyles.rowTitle(context),
                      ),
                      const SizedBox(height: PrismSpace.sm),
                    ],
                    RejectionFeedback(reason: preparation.seed.previousReason),
                    const SizedBox(height: PrismSpace.md),
                    Text(
                      preparation.original != null
                          ? context.l10n.wallResubmitImageKept
                          : preparation.unsupportedSource
                          ? context.l10n.wallResubmitUnsupported
                          : context.l10n.wallResubmitImageMissing,
                      style: PrismTextStyles.body(context),
                    ),
                    PrismButton(
                      label: context.l10n.wallResubmitChooseImage,
                      variant: PrismButtonVariant.ghost,
                      loading: picking,
                      onPressed: picking ? null : _choose,
                    ),
                    const SizedBox(height: PrismSpace.lg),
                    SubmissionMetadataForm(
                      key: formKey,
                      initial: preparation.seed.metadata,
                      onChanged: (value) => metadata = value,
                    ),
                  ],
                ),
              ),
      );
    },
  );
}
