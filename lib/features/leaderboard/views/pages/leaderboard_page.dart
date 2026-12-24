import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/features/leaderboard/biz/bloc/leaderboard_bloc.j.dart';
import 'package:Prism/features/leaderboard/domain/entities/leaderboard_entry.dart';
import 'package:Prism/features/leaderboard/domain/week_key.dart';
import 'package:Prism/features/shop/domain/shop_catalog.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Weekly XP ranking: the people you follow, and the global top list.
@RoutePage()
class LeaderboardPage extends StatefulWidget implements AutoRouteWrapper {
  const LeaderboardPage({super.key});

  @override
  Widget wrappedRoute(BuildContext context) => BlocProvider<LeaderboardBloc>(
    create: (_) => getIt<LeaderboardBloc>()..add(const LeaderboardEvent.started()),
    child: this,
  );

  @override
  State<LeaderboardPage> createState() => _LeaderboardPageState();
}

class _LeaderboardPageState extends State<LeaderboardPage> {
  @override
  void initState() {
    super.initState();
    _trackViewed(LeaderboardTab.friends);
  }

  void _trackViewed(LeaderboardTab tab) =>
      unawaited(analytics.track(LeaderboardViewedEvent(tab: tab.name, weekKey: isoWeekKey(DateTime.now().toUtc()))));

  void _changeTab(BuildContext context, LeaderboardTab tab) {
    _trackViewed(tab);
    context.read<LeaderboardBloc>().add(LeaderboardEvent.tabChanged(tab));
  }

  Future<void> _refresh(BuildContext context) {
    final LeaderboardBloc bloc = context.read<LeaderboardBloc>();
    final Future<LeaderboardState> settled = bloc.stream.firstWhere(
      (s) => s.status != LoadStatus.loading,
      orElse: () => bloc.state,
    );
    bloc.add(const LeaderboardEvent.refreshed());
    return settled;
  }

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      title: context.l10n.economyLeaderboardTitle,
      actions: <Widget>[
        PrismIconButton(
          icon: Icons.info_outline_rounded,
          tooltip: context.l10n.economyLeaderboardHowScoringWorks,
          onPressed: () {
            final LeaderboardTab currentTab = context.read<LeaderboardBloc>().state.tab;
            unawaited(analytics.track(LeaderboardActionEvent(action: 'scoring_opened', tab: currentTab.name)));
            showPrismSheet<void>(
              context,
              routeName: 'leaderboard_scoring_sheet',
              builder: (_) => const _ScoringSheet(),
            );
          },
        ),
      ],
      body: BlocBuilder<LeaderboardBloc, LeaderboardState>(
        builder: (context, state) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
              child: PrismSegmented<LeaderboardTab>(
                values: LeaderboardTab.values,
                selected: state.tab,
                labelOf: (tab) => tab == LeaderboardTab.friends
                    ? context.l10n.economyLeaderboardFollowing
                    : context.l10n.economyLeaderboardGlobal,
                onChanged: (tab) => _changeTab(context, tab),
              ),
            ),
            Expanded(
              child: _Content(
                state: state,
                onRefresh: () => _refresh(context),
                onSeeAllGlobal: () {
                  unawaited(analytics.track(const LeaderboardActionEvent(action: 'see_all_global', tab: 'friends')));
                  _changeTab(context, LeaderboardTab.global);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String resetCaption(AppLocalizations l10n, DateTime now) {
  final int hours = nextWeekStart(now).difference(now.toUtc()).inHours;
  return l10n.economyLeaderboardReset(hours ~/ 24, hours % 24);
}

class _ScoreCaption extends StatelessWidget {
  const _ScoreCaption();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.sm, PrismSpace.page, PrismSpace.xs),
    child: Text(resetCaption(context.l10n, DateTime.now()), style: PrismTextStyles.caption(context)),
  );
}

class _ScoringSheet extends StatelessWidget {
  const _ScoringSheet();

  @override
  Widget build(BuildContext context) => PrismSheetBody(
    title: context.l10n.economyLeaderboardHowScoringWorks,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(context.l10n.economyLeaderboardRankedByXp, style: PrismTextStyles.rowTitle(context)),
        const SizedBox(height: PrismSpace.xs),
        Text(context.l10n.economyLeaderboardScoringIntro, style: PrismTextStyles.body(context)),
        const SizedBox(height: PrismSpace.lg),
        Text(context.l10n.economyLeaderboardFollowing, style: PrismTextStyles.rowTitle(context)),
        const SizedBox(height: PrismSpace.xs),
        Text(context.l10n.economyLeaderboardFriendsDetails, style: PrismTextStyles.body(context)),
        const SizedBox(height: PrismSpace.lg),
        Text(context.l10n.economyLeaderboardGlobal, style: PrismTextStyles.rowTitle(context)),
        const SizedBox(height: PrismSpace.xs),
        Text(context.l10n.economyLeaderboardGlobalDetails, style: PrismTextStyles.body(context)),
        const SizedBox(height: PrismSpace.lg),
        Text(context.l10n.economyLeaderboardOffline, style: PrismTextStyles.caption(context)),
      ],
    ),
  );
}

class _Content extends StatelessWidget {
  const _Content({required this.state, required this.onRefresh, required this.onSeeAllGlobal});

  final LeaderboardState state;
  final Future<void> Function() onRefresh;
  final VoidCallback onSeeAllGlobal;

  @override
  Widget build(BuildContext context) {
    final List<LeaderboardEntry> entries = state.entries;
    final LoadStatus status = state.status;
    Widget withCaption(Widget child) => PrismRefresh(
      notificationPredicate: (notification) =>
          status != LoadStatus.initial && status != LoadStatus.loading && notification.depth == 0,
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          const SliverToBoxAdapter(child: _ScoreCaption()),
          SliverLayoutBuilder(
            builder: (context, constraints) => SliverToBoxAdapter(
              child: SizedBox(height: constraints.remainingPaintExtent.clamp(300, double.infinity), child: child),
            ),
          ),
        ],
      ),
    );
    if (entries.isEmpty && (status == LoadStatus.initial || status == LoadStatus.loading)) {
      return withCaption(PrismSkeleton.rows());
    }
    final bool hasGlobalSuggestions =
        state.tab == LeaderboardTab.friends &&
        status == LoadStatus.success &&
        state.globalStatus == LoadStatus.success &&
        state.global.isNotEmpty;
    if (entries.isEmpty && !hasGlobalSuggestions) {
      final bool failed = status == LoadStatus.failure;
      final bool friends = state.tab == LeaderboardTab.friends;
      return withCaption(
        GlintState(
          kind: failed ? GlintStateKind.error : GlintStateKind.empty,
          title: failed
              ? context.l10n.economyLeaderboardLoadFailed
              : friends
              ? context.l10n.economyLeaderboardFollowToSee
              : context.l10n.economyLeaderboardNoRankings,
          body: failed ? context.l10n.errorNetwork : null,
          actionLabel: failed ? context.l10n.actionRetry : null,
          onAction: failed
              ? () {
                  unawaited(analytics.track(LeaderboardActionEvent(action: 'retry', tab: state.tab.name)));
                  unawaited(onRefresh());
                }
              : null,
        ),
      );
    }
    final bool fewRows = state.tab == LeaderboardTab.friends && entries.length < shortFriendsList;
    final List<LeaderboardEntry> top = fewRows && state.globalStatus == LoadStatus.success
        ? state.global.take(5).toList(growable: false)
        : const <LeaderboardEntry>[];
    // A short Following list keeps going: the follow tip, then this week's global top 5.
    final List<Widget> footer = <Widget>[
      if (fewRows)
        _FollowTipCard(
          onFind: () {
            unawaited(analytics.track(const LeaderboardActionEvent(action: 'find_creators', tab: 'friends')));
            unawaited(context.router.push(CreatorsRoute(source: 'leaderboard')));
          },
        ),
      if (top.isNotEmpty) ...<Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
          child: PrismSectionHeader(title: context.l10n.economyLeaderboardTopThisWeek),
        ),
        for (int i = 0; i < top.length; i++) _EntryRow(entry: top[i], position: i + 1, tab: 'global_preview'),
        Padding(
          padding: const EdgeInsets.only(top: PrismSpace.xs),
          child: Center(
            child: PrismButton(
              label: context.l10n.economySeeAll,
              variant: PrismButtonVariant.ghost,
              size: PrismButtonSize.compact,
              onPressed: onSeeAllGlobal,
            ),
          ),
        ),
      ],
    ];
    return PrismRefresh(
      onRefresh: onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: PrismSpace.bottomBarClearance),
        itemCount: 1 + entries.length + footer.length,
        itemBuilder: (context, index) {
          if (index == 0) return const _ScoreCaption();
          final int entryIndex = index - 1;
          if (entryIndex >= entries.length) return footer[entryIndex - entries.length];
          return _EntryRow(entry: entries[entryIndex], position: entryIndex + 1, tab: state.tab.name);
        },
      ),
    );
  }
}

/// "Follow creators to compare": a 40-point icon tile, the tip and the screen's one primary action.
class _FollowTipCard extends StatelessWidget {
  const _FollowTipCard({required this.onFind});

  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.md, PrismSpace.page, 0),
      child: PrismGroup(
        children: <Widget>[
          PrismRow(
            icon: Icons.group_add_rounded,
            title: context.l10n.accountFindCreators,
            subtitle: context.l10n.economyLeaderboardFollowTip,
            onTap: onFind,
          ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.position, required this.tab});

  final LeaderboardEntry entry;
  final int position;
  final String tab;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String name = entry.name.trim().isEmpty ? entry.username : entry.name.trim();
    final String rank = entry.rank.isEmpty ? '' : shopRankName(entry.rank, context.l10n);
    final bool tappable = entry.username.isNotEmpty;
    final bool stackedMetrics =
        MediaQuery.textScalerOf(context).scale(14) > 21 || MediaQuery.sizeOf(context).width < 360;
    final Widget nameLabel = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: PrismTextStyles.rowTitle(context),
    );
    final Widget rankLabel = PrismTag(label: rank, tone: entry.isMe ? PrismTone.accent : PrismTone.neutral);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
      child: Semantics(
        container: true,
        button: tappable,
        label: context.l10n.economyLeaderboardEntrySemantics(
          position,
          name,
          entry.isMe ? 'true' : 'false',
          entry.xp,
          rank.isEmpty ? 'false' : 'true',
          rank,
        ),
        child: ExcludeSemantics(
          child: Material(
            color: entry.isMe ? cs.primary.withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(PrismRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(PrismRadius.md),
              onTap: tappable
                  ? () {
                      unawaited(
                        analytics.track(LeaderboardActionEvent(action: 'row_tapped', tab: tab, position: position)),
                      );
                      context.router.push(ProfileRoute(profileIdentifier: entry.username));
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm, vertical: PrismSpace.sm),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 32,
                      child: Text(
                        formatLocalizedNumber(position, context.l10n),
                        style: PrismTextStyles.rowTitle(context).copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: PrismSpace.sm),
                    PrismAvatar(url: entry.photo, name: name, size: 40, frameId: entry.frameId, premium: entry.premium),
                    const SizedBox(width: PrismSpace.sm),
                    Expanded(
                      child: stackedMetrics
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                nameLabel,
                                const SizedBox(height: PrismSpace.xs),
                                Wrap(
                                  spacing: PrismSpace.xs,
                                  runSpacing: PrismSpace.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    if (rank.isNotEmpty) rankLabel,
                                    Text(context.l10n.economyXp(entry.xp), style: PrismTextStyles.rowTitle(context)),
                                  ],
                                ),
                              ],
                            )
                          : Row(
                              children: <Widget>[
                                Expanded(child: nameLabel),
                                if (rank.isNotEmpty) ...<Widget>[const SizedBox(width: PrismSpace.xs), rankLabel],
                              ],
                            ),
                    ),
                    if (!stackedMetrics) ...<Widget>[
                      const SizedBox(width: PrismSpace.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 64),
                        child: Text(
                          context.l10n.economyXp(entry.xp),
                          textAlign: TextAlign.end,
                          style: PrismTextStyles.rowTitle(
                            context,
                          ).copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
