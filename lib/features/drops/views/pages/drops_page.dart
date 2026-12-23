import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/drops/biz/bloc/drops_bloc.j.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/views/pages/drop_preview_page.dart';
import 'package:Prism/features/drops/views/widgets/drop_actions.dart';
import 'package:Prism/features/drops/views/widgets/drop_chrome.dart';
import 'package:Prism/features/drops/views/widgets/drop_header.dart';
import 'package:Prism/features/drops/views/widgets/drop_vault.dart';
import 'package:Prism/features/drops/views/widgets/drop_wall_tiles.dart';
import 'package:Prism/features/place/views/widgets/place_drops_section.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// This week's Drop: a grid of walls to unlock, the vault of past unlocks and the past Drops.
@RoutePage()
class DropsPage extends StatelessWidget {
  const DropsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<DropsBloc>(
      create: (_) => getIt<DropsBloc>()
        ..setSurface('drops_page')
        ..add(const DropsEvent.started()),
      child: const _DropsView(),
    );
  }
}

class _DropsView extends StatelessWidget {
  const _DropsView();

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      maxContentWidth: double.infinity,
      title: context.l10n.economyWeeklyDrop,
      body: BlocListener<DropsBloc, DropsState>(
        listenWhen: (previous, current) => current.lastRename != null && current.lastRename != previous.lastRename,
        listener: (context, state) => toastRenameResult(context, state.lastRename!),
        child: BlocConsumer<DropsBloc, DropsState>(
          listenWhen: (previous, current) => current.lastResult != null && current.lastResult != previous.lastResult,
          listener: (context, state) => toastUnlockResult(context, state.lastResult!),
          // Countdown ticks update only `now`; scope them to DropTimeTag unless `isLive` flips.
          buildWhen: (previous, current) =>
              previous.status != current.status ||
              previous.drop != current.drop ||
              previous.isLive != current.isLive ||
              previous.past != current.past ||
              previous.unlocked != current.unlocked ||
              previous.busyKey != current.busyKey,
          builder: (context, state) {
            if (state.status == LoadStatus.initial || state.status == LoadStatus.loading) {
              return const LoadingCards();
            }
            if (state.status == LoadStatus.failure) {
              return GlintState(
                kind: GlintStateKind.error,
                title: context.l10n.economyDropLoadFailed,
                body: context.l10n.errorNetwork,
                actionLabel: context.l10n.actionRetry,
                onAction: () {
                  unawaited(analytics.track(const DropActionEvent(action: 'retry')));
                  context.read<DropsBloc>().add(const DropsEvent.refreshed());
                },
              );
            }
            return _DropsBody(state: state);
          },
        ),
      ),
    );
  }
}

class _DropsBody extends StatelessWidget {
  const _DropsBody({required this.state});

  final DropsState state;

  @override
  Widget build(BuildContext context) {
    final DropEntity? drop = state.drop;
    final bool live = state.isLive;
    return CustomScrollView(
      slivers: <Widget>[
        if (drop == null || !live)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 320,
              child: GlintState(
                kind: GlintStateKind.nothingNew,
                title: context.l10n.economyNoDropNow,
                body: context.l10n.economyNextDropMonday,
              ),
            ),
          )
        else ...<Widget>[
          SliverToBoxAdapter(
            child: DropHeader(
              drop: drop,
              now: state.now,
              remaining: state.lockedWalls.length,
              live: true,
              busy: state.busyKey == DropsBloc.packKey,
              onUnlockAll: () => askToUnlock(context, state, null),
              onRename: app_state.isAdminUser() ? () => askToRenameDrop(context, drop) : null,
              timeTag: BlocSelector<DropsBloc, DropsState, DateTime>(
                selector: (s) => s.now,
                builder: (context, now) => DropTimeTag(drop: drop, now: now),
              ),
            ),
          ),
          DropWallGrid(
            drop: drop,
            unlocked: state.unlocked,
            canBuy: true,
            busyKey: state.busyKey,
            onLockedTap: (wall) => openDropPreview(context, wall: wall),
          ),
        ],
        const SliverToBoxAdapter(child: PlaceDropsSection()),
        SliverToBoxAdapter(
          child: DropVault(drops: state.vault, unlocked: state.unlocked),
        ),
        SliverToBoxAdapter(
          child: PastDropRows(drops: state.past, unlocked: state.unlocked),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.bottomBarClearance)),
      ],
    );
  }
}
