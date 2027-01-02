part of 'lock_screen_composer_bloc.j.dart';

@freezed
abstract class LockScreenComposerState with _$LockScreenComposerState {
  const factory LockScreenComposerState({
    /// The picture this state is about, from the last started event.
    @Default(0) int picture,
    LockScreenAssessment? assessment,
    AutoFrameProposal? proposal,
    @Default(ComposerTransform.identity) ComposerTransform transform,
    @Default(false) bool isTrayOpen,
    @Default(false) bool isTiltActive,
    @Default(false) bool isComparingOriginal,
    @Default(ComposerHydration.localOnly) ComposerHydration hydration,
    @Default(false) bool hasDepthMap,
    @Default(0.65) double fgThreshold,
    @Default(false) bool usedAutoFrame,
    @Default(AndroidClockStyle.standard) AndroidClockStyle androidClockStyle,
    @Default(0) int evalMs,
    @Default(0) int solveMs,
  }) = _LockScreenComposerState;

  factory LockScreenComposerState.initial() => const LockScreenComposerState();
}
