import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show Color, Size;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/features/lock_screen_composer/domain/auto_frame_solver.dart';
import 'package:Prism/features/lock_screen_composer/domain/clock_zone_evaluator.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/readability/data/readability_tips.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:bloc/bloc.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, visibleForTesting;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'lock_screen_composer_event.j.dart';
part 'lock_screen_composer_state.j.dart';
part 'lock_screen_composer_bloc.j.freezed.dart';

@injectable
class LockScreenComposerBloc extends Bloc<LockScreenComposerEvent, LockScreenComposerState> {
  LockScreenComposerBloc() : super(LockScreenComposerState.initial()) {
    // One queue for every event. An evaluation takes time, and a later event must see and build on its result.
    on<LockScreenComposerEvent>(_onEvent, transformer: (events, mapper) => events.asyncExpand(mapper));
  }

  int _waiting = 0;
  Completer<void>? _settled;

  @override
  void add(LockScreenComposerEvent event) {
    super.add(event);
    _waiting++;
  }

  /// Completes when every edit made so far is in [state]. Set and Save wait for it, so they use the last tap.
  Future<void> settled() async {
    if (_waiting > 0 && !isClosed) await (_settled ??= Completer<void>()).future;
  }

  void _release() {
    _settled?.complete();
    _settled = null;
  }

  @override
  Future<void> close() {
    _release();
    return super.close();
  }

  Future<void> _onEvent(LockScreenComposerEvent event, Emitter<LockScreenComposerState> emit) async {
    try {
      switch (event) {
        case final _Started event:
          await _onStarted(event, emit);
        case final _CropChanged event:
          await _onCropChanged(event, emit);
        case final _DepthMapHydrated event:
          await _onDepthMapHydrated(event, emit);
        case final _FiltersChanged event:
          await _onFiltersChanged(event, emit);
        case final _AutoFrameTapped event:
          await _onAutoFrameTapped(event, emit);
        case final _ScrimChanged event:
          await _onScrimChanged(event, emit);
        case final _TiltPreviewToggled event:
          _onTiltPreviewToggled(event, emit);
        case final _CompareOriginalChanged event:
          _onCompareOriginalChanged(event, emit);
        case final _TrayToggled event:
          _onTrayToggled(event, emit);
        case final _ResetTapped event:
          await _onResetTapped(event, emit);
        case final _AndroidClockStyleChanged event:
          await _onAndroidClockStyleChanged(event, emit);
        case final _CommitRecorded event:
          _onCommitRecorded(event, emit);
      }
    } finally {
      if (--_waiting == 0) _release();
    }
  }

  /// False runs evaluation/solver on the calling isolate for deterministic widget tests.
  @visibleForTesting
  static bool useIsolate = true;

  String? _wallId;
  TargetPlatform _platform = TargetPlatform.android;
  Size _viewport = const Size(393, 852);
  double _topSafeInset = 0;
  AndroidClockStyle _androidClockStyle = AndroidClockStyle.standard;
  Color? _clockTextColor;
  WallDepthTier? _wallDepthTier;
  WallSpatial? _wallSpatial;
  ReadabilityFrame? _frame;
  DepthMapGrid? _depthMap;
  final Stopwatch _sessionWatch = Stopwatch();

  PlatformClockBox get _clockBox => PlatformClockBox.forPlatform(
    _platform,
    viewport: _viewport,
    topSafeInset: _topSafeInset,
    androidStyle: _androidClockStyle,
  );

  String? get _safeWallId => ReadabilityTips.sanitizeItemId(_wallId);

  Future<void> _onStarted(_Started event, Emitter<LockScreenComposerState> emit) async {
    _wallId = event.wallId;
    _platform = event.platform;
    _viewport = event.viewport;
    _topSafeInset = event.topSafeInset;
    _clockTextColor = event.clockTextColor;
    _wallDepthTier = event.wallDepthTier;
    _wallSpatial = event.wallSpatial;
    _frame = event.frame;
    _depthMap = event.depthMap;
    _androidClockStyle = event.androidClockStyle;
    _sessionWatch
      ..reset()
      ..start();

    final bool expectsDepth = event.depthMap == null && (event.wallSpatial?.mapUrl?.isNotEmpty ?? false);
    final ComposerHydration hydration = event.depthMap != null
        ? ComposerHydration.complete
        : expectsDepth
        ? ComposerHydration.loadingDepth
        : ComposerHydration.localOnly;
    // Nothing from the previous picture may show on this one while it is checked.
    emit(
      LockScreenComposerState(picture: event.picture, hydration: hydration, androidClockStyle: event.androidClockStyle),
    );

    final ({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs}) computed =
        await _evaluateAndSolve(transform: ComposerTransform.identity);
    if (isClosed) return;

    final LockScreenAssessment effectiveAssessment = _withProposalChip(computed.assessment, computed.proposal);
    emit(
      state.copyWith(
        assessment: effectiveAssessment,
        proposal: computed.proposal,
        transform: ComposerTransform.identity,
        hydration: hydration,
        hasDepthMap: _depthMap != null,
        fgThreshold: _depthMap?.fgThreshold ?? _wallSpatial?.clockProfile?.fgThreshold ?? 0.65,
        isTrayOpen: false,
        isTiltActive: false,
        isComparingOriginal: false,
        usedAutoFrame: false,
        evalMs: computed.evalMs,
        solveMs: computed.solveMs,
      ),
    );
    _trackAssessment(effectiveAssessment, computed.evalMs);
  }

  Future<void> _onDepthMapHydrated(_DepthMapHydrated event, Emitter<LockScreenComposerState> emit) async {
    _depthMap = event.depthMap;
    final ({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs}) computed =
        await _evaluateAndSolve(transform: state.transform);
    if (isClosed) return;

    final LockScreenAssessment effectiveAssessment = _withProposalChip(computed.assessment, computed.proposal);
    emit(
      state.copyWith(
        assessment: effectiveAssessment,
        proposal: computed.proposal,
        hydration: ComposerHydration.complete,
        hasDepthMap: true,
        fgThreshold: event.depthMap.fgThreshold,
        evalMs: computed.evalMs,
        solveMs: computed.solveMs,
      ),
    );
    _trackAssessment(effectiveAssessment, computed.evalMs);
  }

  Future<void> _onFiltersChanged(_FiltersChanged event, Emitter<LockScreenComposerState> emit) async {
    _frame = event.frame;
    final ({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs}) computed =
        await _evaluateAndSolve(transform: state.transform);
    if (isClosed) return;

    emit(
      state.copyWith(
        assessment: _withProposalChip(computed.assessment, computed.proposal),
        proposal: computed.proposal,
        evalMs: computed.evalMs,
        solveMs: computed.solveMs,
      ),
    );
  }

  Future<void> _onCropChanged(_CropChanged event, Emitter<LockScreenComposerState> emit) async {
    final ComposerTransform next = state.transform.copyWith(dx: event.dx, dy: event.dy, zoom: event.zoom);
    final ({LockScreenAssessment assessment, int evalMs}) evaluated = await _evaluateOnly(transform: next);
    if (isClosed) return;
    emit(state.copyWith(transform: next, assessment: evaluated.assessment, evalMs: evaluated.evalMs));
    unawaited(
      analytics.track(
        LscManualAdjustedEvent(
          wallId: _safeWallId,
          control: 'pan_zoom',
          value: '${next.dy.toStringAsFixed(2)}:${next.zoom.toStringAsFixed(2)}',
        ),
      ),
    );
  }

  Future<void> _onAutoFrameTapped(_AutoFrameTapped event, Emitter<LockScreenComposerState> emit) async {
    final AutoFrameProposal? proposal = state.proposal;
    if (proposal == null) return;
    final LockScreenAssessment? before = state.assessment;
    final ComposerTransform next = proposal.transform;
    final ({LockScreenAssessment assessment, int evalMs}) evaluated = await _evaluateOnly(transform: next);
    if (isClosed) return;
    emit(
      state.copyWith(
        transform: next,
        assessment: evaluated.assessment,
        isTrayOpen: true,
        usedAutoFrame: true,
        evalMs: evaluated.evalMs,
      ),
    );
    unawaited(
      analytics.track(
        LscAutoFrameAppliedEvent(
          wallId: _safeWallId,
          deltaYBucket: (next.dy * 100).round(),
          scalePercent: (next.zoom * 100).round(),
          scrimStrength: next.scrimStrength.name,
          depthAware: next.depthAwareScrim,
          beforeState: before?.chipKind.name ?? 'unknown',
          afterState: evaluated.assessment.chipKind.name,
          solveMs: state.solveMs,
        ),
      ),
    );
  }

  Future<void> _onScrimChanged(_ScrimChanged event, Emitter<LockScreenComposerState> emit) async {
    final ComposerTransform current = state.transform;
    ScrimStrength strength = event.strength ?? current.scrimStrength;
    // Behind subject needs a shade to work on.
    if (event.strength == null && (event.depthAware ?? false) && strength == ScrimStrength.off) {
      strength = ScrimStrength.soft;
    }
    final bool depthAware =
        (event.depthAware ?? current.depthAwareScrim) && _depthMap != null && strength != ScrimStrength.off;
    final ComposerTransform next = current.copyWith(scrimStrength: strength, depthAwareScrim: depthAware);
    final ({LockScreenAssessment assessment, int evalMs}) evaluated = await _evaluateOnly(transform: next);
    if (isClosed) return;
    // A second quick tap on the same shade changes nothing, but it is still a tap on the shade.
    final bool shadeTap = event.strength != null && (event.depthAware == null || strength != current.scrimStrength);
    emit(state.copyWith(transform: next, assessment: evaluated.assessment, evalMs: evaluated.evalMs));
    unawaited(
      analytics.track(
        LscManualAdjustedEvent(
          wallId: _safeWallId,
          control: shadeTap ? 'scrim' : 'depth_mask',
          value: depthAware ? '${strength.name}_depth' : strength.name,
        ),
      ),
    );
  }

  void _onTiltPreviewToggled(_TiltPreviewToggled event, Emitter<LockScreenComposerState> emit) {
    emit(state.copyWith(isTiltActive: event.enabled));
    unawaited(
      analytics.track(
        LscManualAdjustedEvent(wallId: _safeWallId, control: 'tilt', value: event.enabled ? 'on' : 'off'),
      ),
    );
  }

  void _onCompareOriginalChanged(_CompareOriginalChanged event, Emitter<LockScreenComposerState> emit) {
    emit(state.copyWith(isComparingOriginal: event.holding));
    if (event.holding) {
      unawaited(analytics.track(LscManualAdjustedEvent(wallId: _safeWallId, control: 'compare', value: 'hold')));
    }
  }

  void _onTrayToggled(_TrayToggled event, Emitter<LockScreenComposerState> emit) {
    final bool next = event.open ?? !state.isTrayOpen;
    emit(state.copyWith(isTrayOpen: next));
    if (next) {
      unawaited(
        analytics.track(
          LscChipTappedEvent(
            wallId: _safeWallId,
            chipState: state.assessment?.chipKind.name ?? 'unknown',
            entrySurface: event.entrySurface,
          ),
        ),
      );
    }
  }

  Future<void> _onResetTapped(_ResetTapped event, Emitter<LockScreenComposerState> emit) async {
    final ({LockScreenAssessment assessment, int evalMs}) evaluated = await _evaluateOnly(
      transform: ComposerTransform.identity,
    );
    if (isClosed) return;
    final LockScreenAssessment effective = _withProposalChip(evaluated.assessment, state.proposal);
    emit(
      state.copyWith(
        transform: ComposerTransform.identity,
        assessment: effective,
        isTiltActive: false,
        usedAutoFrame: false,
        evalMs: evaluated.evalMs,
      ),
    );
    unawaited(analytics.track(LscManualAdjustedEvent(wallId: _safeWallId, control: 'reset', value: 'identity')));
  }

  Future<void> _onAndroidClockStyleChanged(
    _AndroidClockStyleChanged event,
    Emitter<LockScreenComposerState> emit,
  ) async {
    _androidClockStyle = event.style;
    final ({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs}) computed =
        await _evaluateAndSolve(transform: state.transform);
    if (isClosed) return;
    emit(
      state.copyWith(
        androidClockStyle: event.style,
        assessment: _withProposalChip(computed.assessment, computed.proposal),
        proposal: computed.proposal,
        evalMs: computed.evalMs,
        solveMs: computed.solveMs,
      ),
    );
  }

  void _onCommitRecorded(_CommitRecorded event, Emitter<LockScreenComposerState> emit) {
    final LockScreenAssessment? current = state.assessment;
    unawaited(
      analytics.track(
        LscCommitCompletedEvent(
          wallId: _safeWallId,
          commitType: event.commitType,
          usedAutoFrame: state.usedAutoFrame,
          usedDepthScrim: state.transform.depthAwareScrim && state.transform.scrimStrength != ScrimStrength.off,
          finalReadability: current?.readability.name ?? 'unknown',
          finalDepth: current?.depthStatus?.name,
          finalSpatialTier: current?.spatialTier?.name,
          composerDurationMs: _sessionWatch.elapsedMilliseconds,
        ),
      ),
    );
  }

  LockScreenAssessment _withProposalChip(LockScreenAssessment assessment, AutoFrameProposal? proposal) {
    // The proposal is about the unedited wall. A clock that a shade already made readable needs no second one.
    if (assessment.readability == ClockReadabilityStatus.lowContrast && proposal != null && proposal.scrimOnly) {
      return LockScreenAssessment(
        readability: assessment.readability,
        clockLowContrastShare: assessment.clockLowContrastShare,
        clockEdgeShare: assessment.clockEdgeShare,
        topMeanLuminance: assessment.topMeanLuminance,
        isAmoledDark: assessment.isAmoledDark,
        isBrightMinimalist: assessment.isBrightMinimalist,
        depthStatus: assessment.depthStatus,
        depthOverlapTop75: assessment.depthOverlapTop75,
        spatialTier: assessment.spatialTier,
        spatialClockNearRatio: assessment.spatialClockNearRatio,
        chipKind: LockScreenChipKind.addTopShade,
      );
    }
    return assessment;
  }

  Future<({LockScreenAssessment assessment, int evalMs})> _evaluateOnly({required ComposerTransform transform}) async {
    final TargetPlatform platform = _platform;
    final PlatformClockBox clockBox = _clockBox;
    final ReadabilityFrame? frame = _frame;
    final DepthMapGrid? depthMap = _depthMap;
    final WallDepthTier? wallDepthTier = _wallDepthTier;
    final WallSpatial? wallSpatial = _wallSpatial;
    final Color? clockTextColor = _clockTextColor;
    final Size viewport = _viewport;

    ({LockScreenAssessment assessment, int evalMs}) run() {
      final Stopwatch sw = Stopwatch()..start();
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: platform,
        clockBox: clockBox,
        transform: transform,
        frame: frame,
        depthMap: depthMap,
        wallDepthTier: wallDepthTier,
        wallSpatial: wallSpatial,
        clockTextColor: clockTextColor,
        viewport: viewport,
      );
      sw.stop();
      return (assessment: assessment, evalMs: sw.elapsedMilliseconds);
    }

    return useIsolate ? Isolate.run(run) : run();
  }

  Future<({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs})> _evaluateAndSolve({
    required ComposerTransform transform,
  }) async {
    final TargetPlatform platform = _platform;
    final PlatformClockBox clockBox = _clockBox;
    final ReadabilityFrame? frame = _frame;
    final DepthMapGrid? depthMap = _depthMap;
    final WallDepthTier? wallDepthTier = _wallDepthTier;
    final WallSpatial? wallSpatial = _wallSpatial;
    final Color? clockTextColor = _clockTextColor;
    final Size viewport = _viewport;

    ({LockScreenAssessment assessment, AutoFrameProposal proposal, int evalMs, int solveMs}) run() {
      final Stopwatch evalSw = Stopwatch()..start();
      final LockScreenAssessment assessment = ClockZoneEvaluator.evaluate(
        platform: platform,
        clockBox: clockBox,
        transform: transform,
        frame: frame,
        depthMap: depthMap,
        wallDepthTier: wallDepthTier,
        wallSpatial: wallSpatial,
        clockTextColor: clockTextColor,
        viewport: viewport,
      );
      evalSw.stop();

      final Stopwatch solveSw = Stopwatch()..start();
      final AutoFrameProposal proposal = AutoFrameSolver.solve(
        platform: platform,
        clockBox: clockBox,
        frame: frame,
        depthMap: depthMap,
        wallDepthTier: wallDepthTier,
        wallSpatial: wallSpatial,
        clockTextColor: clockTextColor,
        viewport: viewport,
      );
      solveSw.stop();
      return (
        assessment: assessment,
        proposal: proposal,
        evalMs: evalSw.elapsedMilliseconds,
        solveMs: solveSw.elapsedMilliseconds,
      );
    }

    return useIsolate ? Isolate.run(run) : run();
  }

  void _trackAssessment(LockScreenAssessment assessment, int evalMs) {
    unawaited(
      analytics.track(
        LscAssessmentComputedEvent(
          wallId: _safeWallId,
          platform: _platform.name,
          hasDepthMeta: _wallDepthTier != null,
          hasSpatialMap: _depthMap != null || (_wallSpatial?.mapUrl?.isNotEmpty ?? false),
          readabilityState: assessment.readability.name,
          depthState: assessment.depthStatus?.name,
          spatialClockTier: assessment.spatialTier?.name,
          chipState: assessment.chipKind.name,
          evalMs: evalMs,
        ),
      ),
    );
  }
}
