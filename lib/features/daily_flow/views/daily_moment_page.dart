import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/features/daily_chest/views/widgets/chest_odds_sheet.dart';
import 'package:Prism/features/daily_flow/biz/daily_moment_cubit.dart';
import 'package:Prism/features/daily_flow/data/coins_daily_moment_repository.dart';
import 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart';
import 'package:Prism/features/daily_flow/views/daily_next_up.dart';
import 'package:Prism/features/rewards/views/widgets/streak_rescue_card.dart';
import 'package:Prism/features/spin_wheel/views/widgets/get_coins_sheet.dart';
import 'package:Prism/features/spin_wheel/views/widgets/wheel_odds_sheet.dart';
import 'package:Prism/features/streak/data/streak_rescue_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:Prism/features/daily_flow/domain/daily_moment_repository.dart' show DailyMomentStep;

bool _showing = false;
bool _activeContent = false;

Future<void> showDailyMoment(
  BuildContext context, {
  DailyMomentStep? requestedStep,
  bool deepLink = false,
  StreakClaimResult? receipt,
}) async {
  if (_showing || _activeContent) return;
  _showing = true;
  try {
    await StartupModalSlot.holdWhile(
      () => showPrismSheet<void>(
        context,
        useRootNavigator: true,
        routeName: 'daily_moment_sheet',
        detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
        builder: (_) =>
            DailyMomentContent(requestedStep: requestedStep, receipt: receipt, deepLink: deepLink, sheet: true),
      ),
    );
  } finally {
    _showing = false;
  }
}

@RoutePage()
class DailyMomentPage extends StatelessWidget {
  const DailyMomentPage({super.key, this.requestedStep, this.deepLink = false});
  final DailyMomentStep? requestedStep;
  final bool deepLink;
  @override
  Widget build(BuildContext context) => PrismPage(
    title: context.l10n.dailyMomentTitle,
    body: DailyMomentContent(requestedStep: requestedStep, deepLink: deepLink, showHeader: false),
  );
}

class DailyMomentContent extends StatefulWidget {
  const DailyMomentContent({
    super.key,
    this.requestedStep,
    this.receipt,
    this.deepLink = false,
    this.repository,
    this.rescueService,
    this.sheet = false,
    this.showHeader = true,
  });
  final DailyMomentStep? requestedStep;
  final StreakClaimResult? receipt;
  final bool deepLink;
  final DailyMomentRepository? repository;

  /// Test hook. The app uses [StreakRescueService.instance].
  final StreakRescueService? rescueService;

  /// Draws [PrismSheetBody] chrome. Only valid inside a [showPrismSheet] builder.
  final bool sheet;

  /// Plain layout only: the caption row with a close button.
  final bool showHeader;
  @override
  State<DailyMomentContent> createState() => _DailyMomentContentState();
}

class _DailyMomentContentState extends State<DailyMomentContent> {
  bool _ownsPresentation = false;
  final LifecycleDwellSession _sessionDwell = LifecycleDwellSession();
  final LifecycleDwellSession _stepDwell = LifecycleDwellSession();
  final Set<DailyMomentStep> _completedSteps = <DailyMomentStep>{};
  DailyMomentStep? _activeStep;
  bool _completedTracked = false;
  bool _restOffered = false;
  bool _restoring = false;
  bool _rescueGone = false;
  int? _restoredCount;
  late final DailyMomentRepository _repository = widget.repository ?? CoinsDailyMomentRepository();
  late final String _owner = _repository.accountId;
  late final DailyMomentCubit _cubit = DailyMomentCubit(
    _repository,
    requestedStep: widget.requestedStep,
    receipt: widget.receipt,
    onStepDone: (step) {
      _syncStepTracking(_cubit.state);
      _completedSteps.add(step);
      if (step == DailyMomentStep.streak) {
        if (_owner.isNotEmpty) unawaited(_repository.markUnfinished(_owner, _repository.now()));
        if (_rescueOffer(_cubit.state) case final offer?) trackStreakRescueOffered(offer, surface: 'daily_moment');
      }
      final int stepDurationMs = _stepDwell.elapsedMs;
      unawaited(
        analytics.track(
          DailyMomentStepDoneEvent(
            step: DailyMomentStepValue.values[step.index],
            durationMs: stepDurationMs,
            coinsWon: _cubit.state.coins ?? _cubit.state.receipt?.totalReward,
            itemId: _cubit.state.itemId,
          ),
        ),
      );
    },
  );

  StreakRescueOffer? _rescueOffer(DailyMomentState state) {
    final StreakClaimResult? receipt = state.receipt;
    return receipt == null || _rescueGone || _restoredCount != null ? null : StreakRescueOffer.fromClaim(receipt);
  }

  Future<void> _restoreStreak(StreakRescueOffer offer) async {
    if (_restoring || _cubit.state.receipt == null || _repository.accountId != _owner) return;
    setState(() => _restoring = true);
    final StreakRescueResult result = await buyStreakBack(
      context,
      widget.rescueService ?? StreakRescueService.instance,
      offer,
    );
    if (!mounted) return;
    final bool stillCurrent = _cubit.state.receipt != null && _repository.accountId == _owner;
    setState(() {
      _restoring = false;
      if (!stillCurrent) return;
      if (result.outcome == StreakRescueOutcome.unavailable) _rescueGone = true;
      if (result.outcome == StreakRescueOutcome.restored) {
        _restoredCount = result.streakCount > 0 ? result.streakCount : offer.count + 1;
      }
    });
    if (!stillCurrent || result.outcome != StreakRescueOutcome.insufficientBalance) return;
    if (CoinPacksFlag.available) {
      unawaited(showCoinPacksSheet(context, source: 'streak_rescue_daily_moment'));
      return;
    }
    final StackRouter root = context.router.root;
    Navigator.of(context).pop();
    unawaited(root.push(RewardsRoute(scrollToEarn: true)));
  }

  Future<void> _getCoins() async {
    if (!_cubit.state.needsCoins) return;
    unawaited(
      analytics.track(const DailyMomentActionEvent(action: 'get_coins_tapped', step: DailyMomentStepValue.chest)),
    );
    if (_cubit.dayChanged) {
      await _cubit.primary();
      if (!mounted || !_cubit.state.needsCoins) return;
    }
    final DailyMomentState state = _cubit.state;
    unawaited(
      showGetCoinsSheet(
        context,
        cost: state.chestCost,
        message: context.l10n.economyChestNeedCoins(state.chestCost, state.balance),
        sourceTag: 'coins.daily_chest.rewarded_ad',
        upsellSource: 'daily_chest_rewarded_ad',
      ),
    );
  }

  void _syncStepTracking(DailyMomentState state) {
    final DailyMomentStep? step = state.step;
    if (!_restOffered &&
        step != null &&
        step != DailyMomentStep.streak &&
        !state.busy &&
        !state.unavailable &&
        !state.error) {
      // The user saw the chest or the spin, so the sheet does not open on its own again today. A day that ends right
      // after the streak keeps its later visit: ahead of UTC, the next chest comes the same day.
      _restOffered = true;
      if (_owner.isNotEmpty) unawaited(_repository.markShown(_owner, _repository.now()));
    }
    if (state.done && !_completedTracked) {
      _completedTracked = true;
      final DailyMomentStep? active = _activeStep;
      if (active != null) {
        _flushActiveStep(_completedSteps.contains(active) ? 'completed' : 'unavailable');
      }
      unawaited(
        analytics.track(
          DailyMomentCompletedEvent(durationMs: _sessionDwell.elapsedMs, stepsCompleted: _completedSteps.length),
        ),
      );
      return;
    }
    if (step != null && step != _activeStep) {
      final DailyMomentStep? previous = _activeStep;
      if (previous != null) {
        _flushActiveStep(_completedSteps.contains(previous) ? 'completed' : 'skipped');
      }
      _activeStep = step;
      _stepDwell.start();
      unawaited(
        analytics.track(
          DailyMomentStepViewedEvent(
            step: DailyMomentStepValue.values[step.index],
            wasError: state.error,
            wasUnavailable: state.unavailable,
          ),
        ),
      );
    }
  }

  void _flushActiveStep(String outcome) {
    final DailyMomentStep? step = _activeStep;
    if (step == null) return;
    final int durationMs = _stepDwell.finish();
    _activeStep = null;
    unawaited(
      analytics.track(
        DailyMomentStepDwellEvent(
          step: DailyMomentStepValue.values[step.index],
          durationMs: durationMs,
          outcome: outcome,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_activeContent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }
    _activeContent = true;
    _ownsPresentation = true;
    _sessionDwell
      ..attach()
      ..start();
    _stepDwell.attach();
    unawaited(
      analytics.track(
        DailyMomentShownEvent(
          entrySurface: widget.deepLink
              ? 'deep_link'
              : widget.sheet
              ? 'sheet'
              : 'page',
          requestedStep: widget.requestedStep == null ? null : DailyMomentStepValue.values[widget.requestedStep!.index],
          isSheet: widget.sheet,
        ),
      ),
    );
    if (_owner.isNotEmpty) unawaited(_repository.markShown(_owner, _repository.now()));
    final Future<void> startFuture = _cubit.start();
    _syncStepTracking(_cubit.state);
    unawaited(
      startFuture.then((_) {
        if (!mounted) return;
        _syncStepTracking(_cubit.state);
        if (!widget.deepLink) return;
        final DailyMomentStep? step = widget.requestedStep ?? _cubit.state.step;
        if (step != null) {
          unawaited(analytics.track(DailyMomentDeepLinkOpenedEvent(step: DailyMomentStepValue.values[step.index])));
        }
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The odds sheet does not count as time on the daily moment.
    final bool visible = ModalRoute.isCurrentOf(context) ?? true;
    _sessionDwell.setVisible(visible);
    _stepDwell.setVisible(visible);
  }

  @override
  void dispose() {
    if (!_ownsPresentation) {
      super.dispose();
      return;
    }
    _activeContent = false;
    final DailyMomentState state = _cubit.state;
    final DailyMomentStep? step = state.step;
    final int totalDurationMs = _sessionDwell.finish();
    final bool finishedSpinReceipt = step == DailyMomentStep.spin && state.hasReceipt;
    final DailyMomentStep? active = _activeStep;
    _flushActiveStep(
      active != null && _completedSteps.contains(active)
          ? 'completed'
          : state.error
          ? 'error'
          : state.unavailable
          ? 'unavailable'
          : 'stopped',
    );
    _sessionDwell.dispose();
    _stepDwell.dispose();
    if (!state.done && step != null && !finishedSpinReceipt) {
      unawaited(
        analytics.track(
          DailyMomentStoppedEarlyEvent(
            step: DailyMomentStepValue.values[step.index],
            durationMs: totalDurationMs,
            stepsCompleted: _completedSteps.length,
            hadError: state.error,
            wasUnavailable: state.unavailable,
          ),
        ),
      );
    } else if (finishedSpinReceipt && !_completedTracked) {
      _completedTracked = true;
      unawaited(
        analytics.track(DailyMomentCompletedEvent(durationMs: totalDurationMs, stepsCompleted: _completedSteps.length)),
      );
    }
    _cubit.stop();
    unawaited(_cubit.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_ownsPresentation
      ? const SizedBox.shrink()
      : BlocConsumer<DailyMomentCubit, DailyMomentState>(
          bloc: _cubit,
          listener: (_, state) => _syncStepTracking(state),
          builder: (context, state) {
            final l10n = context.l10n;
            final StreakClaimResult? receipt = state.receipt;
            final StreakRescueOffer? offer = _rescueOffer(state);
            final int? restored = receipt == null ? null : _restoredCount;
            final bool broken = (receipt?.streakBroken ?? false) && restored == null;
            final String title = state.done
                ? (_repository.streakAheadOfChest ? l10n.dailyMomentTitle : l10n.dailyMomentComplete)
                : restored != null
                ? l10n.economyStreakRestored
                : broken
                ? l10n.economyStreakReset
                : switch (state.step) {
                    DailyMomentStep.streak => l10n.dailyMomentStreakTitle,
                    DailyMomentStep.chest => l10n.dailyMomentChestTitle,
                    DailyMomentStep.spin => l10n.dailyMomentSpinTitle,
                    null => l10n.dailyMomentTitle,
                  };
            final String body;
            if (state.unavailable) {
              body = l10n.dailyMomentUnavailable;
            } else if (state.error) {
              body = l10n.dailyMomentError;
            } else if (restored != null) {
              body = l10n.economyStreakRestoredCount(restored);
            } else if (receipt != null && broken) {
              body = l10n.economyStreakResetMessage(receipt.previousStreakCount, receipt.totalReward);
            } else if (receipt != null) {
              body = l10n.dailyMomentStreakReceipt(receipt.totalReward, receipt.streakCount);
            } else if (state.itemId != null) {
              body = l10n.dailyMomentCosmetic;
            } else if (state.coins case final coins?) {
              body = l10n.dailyMomentReward(coins);
            } else if (state.step == DailyMomentStep.chest &&
                (state.needsCoins || (state.chestCost > 0 && state.questsLeft > 0))) {
              body = <String>[
                if (state.needsCoins) l10n.economyStreakRestoreShort(state.balance, state.chestCost),
                if (state.questsLeft > 0) l10n.economyChestPriceFreeAfter(state.chestCost, state.questsLeft),
              ].join('\n');
            } else {
              body = switch (state.step) {
                DailyMomentStep.chest => l10n.dailyMomentChestBody,
                DailyMomentStep.spin => l10n.dailyMomentSpinBody,
                _ => l10n.dailyMomentBalance(state.balance),
              };
            }
            final bool finish = state.done || state.unavailable;
            final String primary = finish
                ? l10n.dailyMomentDone
                : state.error
                ? l10n.dailyMomentRetry
                : state.hasReceipt
                ? l10n.dailyMomentContinue
                : state.needsCoins
                ? l10n.economyGetCoins
                : switch (state.step) {
                    DailyMomentStep.chest =>
                      state.chestCost == 0 ? l10n.dailyMomentOpenFree : l10n.dailyMomentOpenChest(state.chestCost),
                    DailyMomentStep.spin => l10n.dailyMomentSpinAction,
                    _ => l10n.dailyMomentContinue,
                  };
            final GlintMood mood = state.unavailable || state.done
                ? GlintMood.sleepy
                : state.error || broken
                ? GlintMood.sad
                : (state.hasReceipt || state.coins != null || state.itemId != null)
                ? GlintMood.celebrate
                : switch (state.step) {
                    DailyMomentStep.chest => GlintMood.surprised,
                    DailyMomentStep.spin => GlintMood.curious,
                    _ => GlintMood.happy,
                  };
            final Widget button = PrismButton(
              label: primary,
              maxLines: null,
              expand: true,
              variant: offer == null ? PrismButtonVariant.primary : PrismButtonVariant.tonal,
              loading: state.busy,
              onPressed: state.busy || _restoring
                  ? null
                  : finish
                  ? () => Navigator.of(context).pop()
                  : state.needsCoins
                  ? () => unawaited(_getCoins())
                  : () {
                      final DailyMomentStep? currentStep = state.step;
                      unawaited(
                        analytics.track(
                          DailyMomentActionEvent(
                            action: state.error ? 'retry_tapped' : 'primary_tapped',
                            step: currentStep == null ? null : DailyMomentStepValue.values[currentStep.index],
                          ),
                        ),
                      );
                      unawaited(_cubit.primary());
                    },
            );
            final Widget details = Column(
              children: <Widget>[
                if (state.done)
                  DailyNextUp(repository: _repository)
                else
                  Semantics(
                    liveRegion: true,
                    child: Text(body, textAlign: TextAlign.center, style: PrismTextStyles.body(context)),
                  ),
                if (offer != null) ...<Widget>[
                  const SizedBox(height: PrismSpace.md),
                  StreakRescueCard(offer: offer, busy: _restoring, onRestore: () => unawaited(_restoreStreak(offer))),
                ],
                if (!state.done &&
                    !state.unavailable &&
                    (state.step == DailyMomentStep.chest || state.step == DailyMomentStep.spin)) ...<Widget>[
                  const SizedBox(height: PrismSpace.xs),
                  PrismButton(
                    label: l10n.economyOddsTitle,
                    icon: Icons.info_outline_rounded,
                    variant: PrismButtonVariant.ghost,
                    size: PrismButtonSize.compact,
                    onPressed: () {
                      final DailyMomentStep currentStep = state.step!;
                      unawaited(
                        analytics.track(
                          DailyMomentActionEvent(
                            action: 'odds_opened',
                            step: DailyMomentStepValue.values[currentStep.index],
                          ),
                        ),
                      );
                      if (currentStep == DailyMomentStep.chest) {
                        unawaited(showChestOdds(context, CoinPolicy.dailyChest));
                      } else {
                        unawaited(showWheelOdds(context, CoinPolicy.spinWheel));
                      }
                    },
                  ),
                ],
                const SizedBox(height: PrismSpace.md),
                PrismTag(label: l10n.dailyMomentBalance(state.balance), icon: Icons.toll_rounded),
              ],
            );
            final Widget headline = Semantics(
              header: true,
              child: Text(title, textAlign: TextAlign.center, style: PrismTextStyles.sheetHeadline(context)),
            );
            if (widget.sheet) {
              // No sheet mood: the mosaic carries Glint, so the hero, headline and details read as one group.
              return PrismSheetBody(
                actions: <Widget>[button],
                child: Column(
                  children: <Widget>[
                    _MomentHero(mood: mood, seed: title, height: 188),
                    const SizedBox(height: PrismSpace.md),
                    headline,
                    const SizedBox(height: PrismSpace.xs),
                    details,
                  ],
                ),
              );
            }
            return Column(
              children: <Widget>[
                if (widget.showHeader)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(PrismSpace.xl, PrismSpace.xs, PrismSpace.xs, 0),
                    child: Row(
                      children: <Widget>[
                        Expanded(child: Text(l10n.dailyMomentTitle, style: PrismTextStyles.caption(context))),
                        PrismIconButton(
                          tooltip: l10n.dailyMomentClose,
                          icon: Icons.close_rounded,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  // The button sits in the content, right under it; the group rides above the centre and scrolls
                  // when it is taller than the screen.
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final EdgeInsets padding = EdgeInsets.fromLTRB(
                        PrismSpace.xl,
                        PrismSpace.lg,
                        PrismSpace.xl,
                        PrismSpace.xl + MediaQuery.paddingOf(context).bottom,
                      );
                      return SingleChildScrollView(
                        padding: padding,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - padding.vertical).clamp(0, double.infinity),
                          ),
                          child: Align(
                            alignment: const Alignment(0, -0.2),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _MomentHero(mood: mood, seed: title, height: 260, width: 280),
                                const SizedBox(height: PrismSpace.xl),
                                headline,
                                const SizedBox(height: PrismSpace.xs),
                                details,
                                const SizedBox(height: PrismSpace.xl),
                                button,
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
}

/// Wallpaper covers with Glint on the corner, in the step's mood. Seeded by the title so each step has its own art.
class _MomentHero extends StatelessWidget {
  const _MomentHero({required this.mood, required this.seed, required this.height, this.width = 240});

  final GlintMood mood;
  final String seed;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CoverMosaic(
      seed: seed,
      badge: Glint(mood: mood, size: 56),
    ),
  );
}
