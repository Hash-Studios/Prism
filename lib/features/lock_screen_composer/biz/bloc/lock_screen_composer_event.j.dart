part of 'lock_screen_composer_bloc.j.dart';

@freezed
abstract class LockScreenComposerEvent with _$LockScreenComposerEvent {
  const factory LockScreenComposerEvent.started({
    String? wallId,

    /// Names the picture. The state carries it, so edits of one picture never count for another.
    @Default(0) int picture,
    required TargetPlatform platform,
    required Size viewport,
    @Default(0.0) double topSafeInset,
    Color? clockTextColor,
    WallDepthTier? wallDepthTier,
    WallSpatial? wallSpatial,
    ReadabilityFrame? frame,
    DepthMapGrid? depthMap,
    @Default(AndroidClockStyle.standard) AndroidClockStyle androidClockStyle,
  }) = _Started;

  const factory LockScreenComposerEvent.cropChanged({required double dx, required double dy, required double zoom}) =
      _CropChanged;

  const factory LockScreenComposerEvent.depthMapHydrated(DepthMapGrid depthMap) = _DepthMapHydrated;

  const factory LockScreenComposerEvent.filtersChanged(ReadabilityFrame frame) = _FiltersChanged;

  const factory LockScreenComposerEvent.autoFrameTapped() = _AutoFrameTapped;

  /// Null keeps what the earlier events in the queue set.
  const factory LockScreenComposerEvent.scrimChanged({ScrimStrength? strength, bool? depthAware}) = _ScrimChanged;

  const factory LockScreenComposerEvent.tiltPreviewToggled(bool enabled) = _TiltPreviewToggled;

  const factory LockScreenComposerEvent.compareOriginalChanged(bool holding) = _CompareOriginalChanged;

  const factory LockScreenComposerEvent.trayToggled({bool? open, @Default('detail') String entrySurface}) =
      _TrayToggled;

  const factory LockScreenComposerEvent.resetTapped() = _ResetTapped;

  const factory LockScreenComposerEvent.androidClockStyleChanged(AndroidClockStyle style) = _AndroidClockStyleChanged;

  const factory LockScreenComposerEvent.commitRecorded({required String commitType}) = _CommitRecorded;
}
