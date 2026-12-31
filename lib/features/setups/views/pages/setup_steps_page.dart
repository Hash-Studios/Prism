import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/setup_progress_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/domain/setup_steps.dart';
import 'package:Prism/features/setups/views/pages/home_setup_page.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// "Get the look": the steps to copy a setup, one at a time. The ticks stay, so the user can leave for the store or
/// the Home Screen and come back.
@RoutePage()
class SetupStepsPage extends StatefulWidget {
  const SetupStepsPage({super.key, required this.setupId, this.setup});

  final String setupId;
  final HomeSetup? setup;

  @override
  State<SetupStepsPage> createState() => _SetupStepsPageState();
}

class _SetupStepsPageState extends State<SetupStepsPage> {
  final SetupProgressStore _progress = getIt<SetupProgressStore>();
  late Future<HomeSetup?> _setup = _load();

  Future<HomeSetup?> _load() async => widget.setup ?? await getIt<SetupsRepository>().byId(widget.setupId);

  Future<void> _tick(HomeSetup setup, List<SetupStep> steps, SetupStep step, {required bool done}) async {
    final Set<String> next = <String>{..._progress.doneOf(setup.id)};
    if (!(done ? next.add(step.key) : next.remove(step.key))) return;
    next.retainAll(<String>{for (final SetupStep s in steps) s.key});
    final bool finished = done && next.length == steps.length;
    finished ? PrismHaptics.success() : PrismHaptics.selection();
    unawaited(
      analytics.track(SetupStepChangedEvent(setupId: setup.id, step: step.kind.name, done: done, finished: finished)),
    );
    try {
      await _progress.save(
        SetupProgress(
          setupId: setup.id,
          name: setup.name,
          thumbUrl: setup.home.thumbUrl,
          total: steps.length,
          done: next,
        ),
      );
    } catch (error, stackTrace) {
      logger.w('[Setups] progress not saved', error: error, stackTrace: stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return PrismPage(
      title: l10n.setupsGetTheLook,
      body: FutureBuilder<HomeSetup?>(
        future: _setup,
        builder: (BuildContext context, AsyncSnapshot<HomeSetup?> snapshot) {
          final HomeSetup? setup = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done) return PrismSkeleton.cards(height: 96);
          if (snapshot.hasError) {
            return GlintState(
              kind: GlintStateKind.error,
              title: l10n.setupsLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: () => setState(() => _setup = _load()),
            );
          }
          if (setup == null) {
            return GlintState(kind: GlintStateKind.empty, title: l10n.setupsGoneTitle, body: l10n.setupsGoneBody);
          }
          return ValueListenableBuilder<List<SetupProgress>>(
            valueListenable: _progress,
            builder: (BuildContext context, _, _) => _checklist(context, setup),
          );
        },
      ),
    );
  }

  Widget _checklist(BuildContext context, HomeSetup setup) {
    final AppLocalizations l10n = context.l10n;
    final List<SetupStep> steps = setupSteps(setup, SetupPlatform.device);
    if (steps.isEmpty) {
      final bool otherPhone = setup.platform != SetupPlatform.device;
      final String theirs = setup.platform.label(l10n);
      return GlintState(
        kind: GlintStateKind.empty,
        title: otherPhone ? l10n.setupsMadeFor(theirs) : l10n.setupsGoneTitle,
        body: otherPhone ? l10n.setupsOtherPhoneNothing(theirs) : l10n.setupsGoneBody,
      );
    }
    final Set<String> done = _progress.doneOf(setup.id);
    final SetupStep? next = steps.where((SetupStep step) => !done.contains(step.key)).firstOrNull;
    final int count = steps.where((SetupStep step) => done.contains(step.key)).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xxl),
      children: <Widget>[
        Row(
          children: <Widget>[
            SizedBox(
              width: 84,
              height: 84 / setupTileAspect,
              child: SetupPicture(url: setup.home.thumbUrl, radius: PrismRadius.sm),
            ),
            const SizedBox(width: PrismSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(setup.name, style: PrismTextStyles.sectionTitle(context)),
                  const SizedBox(height: PrismSpace.xxs),
                  Text(
                    next == null ? l10n.setupsAllDone : l10n.setupsStepsDoneBody(count, steps.length),
                    style: PrismTextStyles.body(context),
                  ),
                  const SizedBox(height: PrismSpace.sm),
                  PrismProgressBar(
                    value: steps.isEmpty ? 1 : count / steps.length,
                    semanticsLabel: l10n.setupsProgress,
                    semanticsValue: l10n.setupsStepsDone(count, steps.length),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: PrismSpace.xl),
        PrismGroup(
          children: <Widget>[
            for (final SetupStep step in steps)
              _StepTile(
                step: step,
                setup: setup,
                done: done.contains(step.key),
                open: identical(step, next),
                onDone: (bool value) => unawaited(_tick(setup, steps, step, done: value)),
              ),
          ],
        ),
        if (next == null) ...<Widget>[
          const SizedBox(height: PrismSpace.xl),
          const Center(child: Glint(mood: GlintMood.proud, size: 104)),
          const SizedBox(height: PrismSpace.sm),
          Text(l10n.setupsDoneTitle, textAlign: TextAlign.center, style: PrismTextStyles.sectionTitle(context)),
          const SizedBox(height: PrismSpace.xxs),
          Text(l10n.setupsDoneBody, textAlign: TextAlign.center, style: PrismTextStyles.body(context)),
          const SizedBox(height: PrismSpace.lg),
          PrismButton(
            label: l10n.setupsShareTitle,
            expand: true,
            onPressed: () => context.router.push(ShareSetupRoute()),
          ),
        ],
      ],
    );
  }
}

/// One step. Only the next one shows how to do it; the tick works on all of them.
class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.step,
    required this.setup,
    required this.done,
    required this.open,
    required this.onDone,
  });

  final SetupStep step;
  final HomeSetup setup;
  final bool done;
  final bool open;
  final ValueChanged<bool> onDone;

  static bool get _iphone => SetupPlatform.device == SetupPlatform.ios;

  String _title(AppLocalizations l10n) => switch (step.kind) {
    SetupStepKind.wallpaper => l10n.setupsStepWallpaper,
    SetupStepKind.launcher => l10n.setupsStepLauncher(step.part!.name),
    SetupStepKind.icons => l10n.setupsStepIcons(iconLookLabel(step.part!, l10n)),
    SetupStepKind.widget => l10n.setupsStepWidget(step.part!.name),
  };

  String _how(AppLocalizations l10n) => switch (step.kind) {
    SetupStepKind.wallpaper => l10n.setupsStepWallpaperHow(setupWallpaperLabel(setup.wallpaper, l10n)),
    SetupStepKind.launcher => l10n.setupsStepLauncherHow,
    SetupStepKind.icons when _iphone && step.part!.name == 'Shortcuts icons' => l10n.setupsStepShortcutsHow,
    SetupStepKind.icons when _iphone => l10n.setupsStepIconsIphoneHow,
    SetupStepKind.icons when step.part!.builtIn => l10n.setupsStepIconsAndroidHow,
    SetupStepKind.icons => l10n.setupsStepIconPackHow,
    SetupStepKind.widget when step.inStore => l10n.setupsStepWidgetStoreHow,
    SetupStepKind.widget when _iphone => l10n.setupsStepWidgetIphoneHow,
    SetupStepKind.widget => l10n.setupsStepWidgetAndroidHow,
  };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String title = _title(l10n);
    final SetupWallpaper wallpaper = setup.wallpaper;
    final (String, Future<bool> Function())? action = switch (step.kind) {
      SetupStepKind.wallpaper when wallpaper is PrismSetupWallpaper => (
        l10n.setupsOpenWallpaper,
        () async {
          openSetupWallpaper(context, wallpaper);
          return true;
        },
      ),
      _ when step.inStore => (
        _iphone ? l10n.setupsOpenAppStore : l10n.setupsOpenGooglePlay,
        () => openStoreFor(context, step.part!.name),
      ),
      _ => null,
    };
    // A container, so a screen reader reads one step at a time.
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(PrismSpace.xs, PrismSpace.xs, PrismSpace.md, PrismSpace.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            PrismIconButton(
              icon: done ? PrismIcons.checkCircleFilled : PrismIcons.radioButtonUnchecked,
              tooltip: done ? l10n.setupsMarkNotDone(title) : l10n.setupsMarkDone(title),
              filled: false,
              color: done ? cs.primary : cs.onSurfaceVariant,
              onPressed: () => onDone(!done),
            ),
            const SizedBox(width: PrismSpace.xs),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: PrismTextStyles.rowTitle(context).copyWith(color: done ? cs.onSurfaceVariant : null),
                    ),
                    if (open) ...<Widget>[
                      const SizedBox(height: PrismSpace.xxs),
                      Text(_how(l10n), style: PrismTextStyles.body(context)),
                      const SizedBox(height: PrismSpace.sm),
                      if (action case (final String label, final Future<bool> Function() run))
                        PrismButton(
                          label: label,
                          size: PrismButtonSize.compact,
                          // Coming back from the store, the user finds the next step open. The tick can be taken off.
                          onPressed: () async {
                            if (await run()) onDone(true);
                          },
                        )
                      else
                        PrismButton(
                          label: l10n.actionDone,
                          size: PrismButtonSize.compact,
                          variant: PrismButtonVariant.tonal,
                          haptic: false,
                          onPressed: () => onDone(true),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
