import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// The user's own setups on Your uploads: in review, needs a change, and live.
class MySetupsList extends StatefulWidget {
  const MySetupsList({super.key});

  @override
  State<MySetupsList> createState() => _MySetupsListState();
}

class _MySetupsListState extends State<MySetupsList> {
  final SetupsRepository _repository = getIt<SetupsRepository>();
  late Stream<List<HomeSetup>> _mine = _repository.watchMine(app_state.prismUser.id);
  final Set<String> _removing = <String>{};

  Future<void> _remove(HomeSetup setup) async {
    final AppLocalizations l10n = context.l10n;
    final bool waiting = setup.state == SetupState.pending;
    final bool ok = await showPrismConfirm(
      context,
      title: waiting ? l10n.setupsWithdrawTitle(setup.name) : l10n.setupsDeleteTitle(setup.name),
      message: l10n.setupsDeleteBody,
      confirmLabel: waiting ? l10n.setupsWithdraw : l10n.setupsDelete,
      destructive: true,
    );
    if (!ok || !mounted || !_removing.add(setup.id)) return;
    setState(() {});
    try {
      await _repository.withdraw(setup.id);
    } catch (error, stackTrace) {
      logger.w('[Setups] withdraw failed', error: error, stackTrace: stackTrace);
      toasts.error(l10n.setupsDeleteError);
    } finally {
      _removing.remove(setup.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return StreamBuilder<List<HomeSetup>>(
      stream: _mine,
      builder: (BuildContext context, AsyncSnapshot<List<HomeSetup>> snapshot) {
        if (snapshot.hasError) {
          return GlintState(
            kind: GlintStateKind.error,
            title: l10n.setupsLoadError,
            body: l10n.wallpaperCheckConnection,
            actionLabel: l10n.wallpaperTryAgain,
            onAction: () => setState(() => _mine = _repository.watchMine(app_state.prismUser.id)),
          );
        }
        final List<HomeSetup>? setups = snapshot.data;
        if (setups == null) return PrismSkeleton.cards(height: 180);
        if (setups.isEmpty) {
          return GlintState(
            kind: GlintStateKind.empty,
            title: l10n.setupsMineEmptyTitle,
            body: l10n.setupsMineEmptyBody,
            actionLabel: l10n.setupsShareTitle,
            onAction: () => context.router.push(ShareSetupRoute()),
          );
        }
        List<HomeSetup> of(SetupState state) => <HomeSetup>[...setups.where((HomeSetup s) => s.state == state)];
        return ListView(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.xxl),
          children: <Widget>[
            ..._section(l10n.setupsNeedsChange, of(SetupState.rejected)),
            ..._section(l10n.wallpaperUploadInReview, of(SetupState.pending)),
            ..._section(l10n.setupsLive, of(SetupState.approved)),
          ],
        );
      },
    );
  }

  List<Widget> _section(String title, List<HomeSetup> setups) => <Widget>[
    if (setups.isNotEmpty)
      PrismSectionHeader(
        title: title,
        small: true,
        padding: const EdgeInsets.only(top: PrismSpace.md, bottom: PrismSpace.sm),
      ),
    for (final HomeSetup setup in setups)
      Padding(
        padding: const EdgeInsets.only(bottom: PrismSpace.sm),
        child: _card(setup),
      ),
  ];

  Widget _card(HomeSetup setup) {
    final AppLocalizations l10n = context.l10n;
    final bool busy = _removing.contains(setup.id);
    final String body = switch (setup.state) {
      SetupState.pending => l10n.setupsReviewWait,
      SetupState.rejected => setup.reason,
      SetupState.approved => l10n.setupsSaves(setup.saveCount),
    };
    return PrismCard(
      key: ValueKey<String>(setup.id),
      padding: const EdgeInsets.all(PrismSpace.md),
      onTap: setup.state == SetupState.approved ? () => openSetup(context, setup, surface: 'uploads') : null,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 84,
            height: 84 / setupTileAspect,
            child: SetupPicture(url: setup.home.thumbUrl, radius: PrismRadius.sm),
          ),
          const SizedBox(width: PrismSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(setup.name, style: PrismTextStyles.cardTitle(context)),
                const SizedBox(height: PrismSpace.xxs),
                Text(body, style: PrismTextStyles.caption(context)),
                const SizedBox(height: PrismSpace.sm),
                Wrap(
                  spacing: PrismSpace.xs,
                  runSpacing: PrismSpace.xs,
                  children: <Widget>[
                    if (setup.state == SetupState.rejected)
                      PrismButton(
                        label: l10n.setupsFix,
                        size: PrismButtonSize.compact,
                        onPressed: busy ? null : () => context.router.push(ShareSetupRoute(fix: setup)),
                      ),
                    PrismButton(
                      label: setup.state == SetupState.pending ? l10n.setupsWithdraw : l10n.setupsDelete,
                      size: PrismButtonSize.compact,
                      variant: PrismButtonVariant.tonal,
                      loading: busy,
                      onPressed: () => unawaited(_remove(setup)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
