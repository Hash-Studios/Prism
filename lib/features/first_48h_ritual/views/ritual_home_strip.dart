import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_schedule.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/first_48h_ritual_coordinator.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_day2_backup_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_teaser_card.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Compact Home feed strip for the First-48-Hours Screen Ritual.
///
/// Renders nothing when [First48hRitualConfig.enabled] is `false`.
/// - Before 9:00 AM: shows a quiet countdown strip for Tomorrow's 9 AM Drop (zero Glint).
/// - At/after 9:00 AM: shows the unlocked `"Ready to reveal"` banner (zero Glint).
/// - After Day-2 claim for anonymous users: shows [RitualDay2BackupCard].
class RitualHomeStrip extends StatefulWidget {
  const RitualHomeStrip({
    super.key,
    this.cubit,
    this.clock,
    this.isAnonymousOverride,
    this.onOpenReveal,
    this.onSignInTap,
  });

  final First48hRitualCubit? cubit;
  final DateTime Function()? clock;

  @visibleForTesting
  final bool? isAnonymousOverride;

  @visibleForTesting
  final VoidCallback? onOpenReveal;

  @visibleForTesting
  final VoidCallback? onSignInTap;

  @override
  State<RitualHomeStrip> createState() => _RitualHomeStripState();
}

class _RitualHomeStripState extends State<RitualHomeStrip> with WidgetsBindingObserver {
  Timer? _ticker;

  First48hRitualCubit? get _cubit =>
      widget.cubit ?? (getIt.isRegistered<First48hRitualCubit>() ? getIt<First48hRitualCubit>() : null);

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (First48hRitualConfig.enabled) {
      unawaited(_cubit?.refreshSchedule());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (First48hRitualConfig.enabled && TickerMode.valuesOf(context).enabled) {
      _ticker ??= Timer.periodic(const Duration(minutes: 1), (_) => _onTick());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && First48hRitualConfig.enabled) {
      _onTick();
    }
  }

  void _onTick() {
    unawaited(_cubit?.refreshSchedule());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!First48hRitualConfig.enabled) return const SizedBox.shrink();
    final First48hRitualCubit? cubit = _cubit;
    if (cubit == null) return const SizedBox.shrink();

    return BlocBuilder<First48hRitualCubit, First48hRitualState>(
      bloc: cubit,
      builder: (BuildContext context, First48hRitualState state) {
        final bool isAnonymous = widget.isAnonymousOverride ?? !app_state.prismUser.loggedIn;

        if (cubit.shouldShowDay2BackupCard(isAnonymous: isAnonymous)) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
            child: RitualDay2BackupCard(
              onSignIn: () {
                if (widget.onSignInTap case final VoidCallback tap) {
                  tap();
                  return;
                }
                unawaited(
                  googleSignInPopUp(context, () {
                    final String outcome = defaultTargetPlatform == TargetPlatform.iOS
                        ? 'signed_in_apple'
                        : 'signed_in_google';
                    unawaited(cubit.recordDay2BackupAction(outcome));
                  }, triggerSource: 'ritual_48h_day2_backup'),
                );
              },
              onDismiss: () => unawaited(cubit.recordDay2BackupAction('dismissed')),
            ),
          );
        }

        if (state.isDropUnlocked && state.activeDrop != null) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
            child: _UnlockedBanner(
              drop: state.activeDrop!,
              onReveal: () {
                if (widget.onOpenReveal case final VoidCallback tap) {
                  tap();
                  return;
                }
                unawaited(First48hRitualCoordinator.openReveal(context, cubit: cubit, entrySource: 'home_card'));
              },
            ),
          );
        }

        final RitualDropPreview? waitingDrop = state.activeDrop;
        final bool showCountdown =
            waitingDrop != null && (state.stage == RitualStage.teaserShown || state.stage == RitualStage.day1Claimed);
        if (!showCountdown) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _CountdownStrip(
                drop: waitingDrop,
                now: _now(),
                onTap: () => unawaited(_reopenTeaser(context, cubit, waitingDrop)),
              ),
              if (First48hRitualCoordinator.shouldShowSave4Banner()) ...<Widget>[
                const SizedBox(height: PrismSpace.xs),
                RitualSave4Banner(
                  pushAlreadyEnabled: state.pushStatus.isEnabled,
                  onNotifyTap: state.pushStatus.isEnabled
                      ? null
                      : () async {
                          cubit.recordSave4NudgeShown();
                          final RitualPushStatus status =
                              await First48hRitualCoordinator.requestRitualNotificationPermission();
                          await cubit.recordPushOptInResult(status);
                          if (status.isEnabled && context.mounted) {
                            toasts.success(context.l10n.ritual48hTeaserReminderScheduled);
                          }
                        },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _reopenTeaser(BuildContext context, First48hRitualCubit cubit, RitualDropPreview drop) async {
    await showRitualTeaserSheet(
      context,
      drop: drop,
      onRemindTap: () async {
        final RitualPushStatus status = await First48hRitualCoordinator.requestRitualNotificationPermission();
        await cubit.recordPushOptInResult(status);
        if (status.isEnabled && context.mounted) {
          toasts.success(context.l10n.ritual48hTeaserReminderScheduled);
        }
      },
    );
  }
}

class _CountdownStrip extends StatelessWidget {
  const _CountdownStrip({required this.drop, required this.now, required this.onTap});

  final RitualDropPreview drop;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String countdown = RitualSchedule.formatTimeUntil(now: now, unlockAtUtc: drop.unlockAtUtc);
    final List<Color> colors = drop.paletteArgb.length >= 2
        ? drop.paletteArgb
              .take(2)
              .map(
                (int argb) => Color.fromARGB((argb >> 24) & 0xFF, (argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF),
              )
              .toList(growable: false)
        : <Color>[cs.primaryContainer, cs.secondaryContainer];

    return Semantics(
      button: true,
      label: '${l10n.ritual48hTeaserTitle}. ${l10n.ritual48hTeaserUnlocksIn(countdown)}',
      child: PressScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: PrismCard(
            padding: const EdgeInsets.all(PrismSpace.sm),
            child: Row(
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(PrismRadius.xs),
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
                  ),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(PrismIcons.schedule, size: 20, color: PrismColors.onPrimary),
                  ),
                ),
                const SizedBox(width: PrismSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(l10n.ritual48hTeaserTitle, style: PrismTextStyles.cardTitle(context)),
                      const SizedBox(height: PrismSpace.xxs),
                      Text(l10n.ritual48hTeaserUnlocksIn(countdown), style: PrismTextStyles.caption(context)),
                    ],
                  ),
                ),
                Icon(PrismIcons.chevronRight, size: 20, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnlockedBanner extends StatelessWidget {
  const _UnlockedBanner({required this.drop, required this.onReveal});

  final RitualDropPreview drop;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<Color> colors = drop.paletteArgb.length >= 2
        ? drop.paletteArgb
              .take(2)
              .map(
                (int argb) => Color.fromARGB((argb >> 24) & 0xFF, (argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF),
              )
              .toList(growable: false)
        : <Color>[cs.primary, cs.secondary];

    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.sm),
      child: Row(
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(PrismRadius.xs),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
            ),
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Icon(PrismIcons.autoAwesome, size: 20, color: PrismColors.onPrimary),
            ),
          ),
          const SizedBox(width: PrismSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.ritual48hHomeStripReadyTitle, style: PrismTextStyles.cardTitle(context)),
                const SizedBox(height: PrismSpace.xxs),
                Text(l10n.ritual48hHomeStripReadySubtitle, style: PrismTextStyles.caption(context)),
              ],
            ),
          ),
          const SizedBox(width: PrismSpace.xs),
          PrismButton(label: l10n.ritual48hHomeStripRevealCta, size: PrismButtonSize.compact, onPressed: onReveal),
        ],
      ),
    );
  }
}
