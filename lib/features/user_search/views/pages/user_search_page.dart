import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/events/generated/analytics_events.g.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/features/creator_directory/biz/creator_directory_cubit.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_entities.dart';
import 'package:Prism/features/creator_directory/views/widgets/creator_directory_card.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/public_profile/views/widgets/follow_outcome_toast.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/user_search.dart';
import 'package:Prism/features/user_search/views/widgets/prism_search_field.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

@RoutePage(name: 'UserSearchRoute')
class UserSearch extends StatefulWidget {
  const UserSearch({super.key});

  @override
  State<UserSearch> createState() => _UserSearchState();
}

class _UserSearchState extends State<UserSearch> {
  final TextEditingController searchController = TextEditingController();
  final UserSearchBloc _bloc = getIt<UserSearchBloc>();
  CreatorDirectoryCubit? _suggestedCreatorsCubit;
  PublicProfileBloc? _suggestedFollowBloc;
  Timer? _debounce;
  String? _searchId;

  CreatorDirectoryCubit _ensureSuggestedCreatorsCubit() =>
      _suggestedCreatorsCubit ??= getIt<CreatorDirectoryCubit>()..loadRow();

  PublicProfileBloc _ensureSuggestedFollowBloc() => _suggestedFollowBloc ??= getIt<PublicProfileBloc>();

  void _search(String text, {required String sourceContext}) {
    _debounce?.cancel();
    final String trimmed = text.trim();
    if (trimmed.isEmpty) {
      _bloc.activeSearchId = null;
      _bloc.add(const UserSearchEvent.cleared());
      return;
    }
    final String searchId = AnalyticsCorrelation.newId();
    setState(() => _searchId = searchId);
    _bloc.activeSearchId = searchId;
    unawaited(
      analytics.track(
        UserSearchSubmittedEvent(queryLength: trimmed.length, sourceContext: sourceContext, searchId: searchId),
      ),
    );
    _bloc.add(UserSearchEvent.searchRequested(query: trimmed));
  }

  void _onChanged(String text) {
    if (text.trim().isEmpty) {
      _search(text, sourceContext: 'user_search_typing');
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || text.trim() == _bloc.state.query) return;
      _search(text, sourceContext: 'user_search_typing');
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    searchController.dispose();
    unawaited(_bloc.close());
    unawaited(_suggestedCreatorsCubit?.close());
    unawaited(_suggestedFollowBloc?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // usersV2 reads require auth per firestore.rules; guests must sign in first.
    final bool loggedIn = app_state.prismUser.loggedIn;
    return PrismPage(
      title: context.l10n.accountFindCreators,
      headerBottom: loggedIn
          ? Padding(
              padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xxs, PrismSpace.page, PrismSpace.sm),
              child: PrismSearchField(
                controller: searchController,
                hint: context.l10n.accountSearchCreators,
                autofocus: true,
                onChanged: _onChanged,
                onSubmitted: (text) => _search(text, sourceContext: 'user_search_textfield'),
              ),
            )
          : null,
      body: loggedIn
          ? MultiBlocProvider(
              providers: <BlocProvider<dynamic>>[
                BlocProvider<UserSearchBloc>.value(value: _bloc),
                BlocProvider<CreatorDirectoryCubit>.value(value: _ensureSuggestedCreatorsCubit()),
                BlocProvider<PublicProfileBloc>.value(value: _ensureSuggestedFollowBloc()),
              ],
              child: _UserSearchLoader(searchId: _searchId),
            )
          : SignInPrompt(feature: context.l10n.coreSignInCreatorSearchFeature),
    );
  }
}

class _UserSearchLoader extends StatelessWidget {
  const _UserSearchLoader({this.searchId});
  final String? searchId;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<UserSearchBloc, UserSearchState>(
      builder: (context, state) {
        if (state.status == LoadStatus.initial) {
          return const _SuggestedCreators();
        }
        if (state.status == LoadStatus.loading) {
          return PrismSkeleton.rows();
        }
        if (state.status == LoadStatus.failure) {
          return GlintState(
            kind: GlintStateKind.error,
            title: context.l10n.accountCouldNotSearchCreators,
            body: context.l10n.accountCheckConnectionTryAgain,
            actionLabel: context.l10n.accountTryAgain,
            onAction: () {
              unawaited(
                analytics.track(
                  const FeedEmptyCtaTappedEvent(
                    surface: AnalyticsSurfaceValue.searchWallpaperScreen,
                    cta: 'user_search_retry',
                  ),
                ),
              );
              final UserSearchBloc bloc = context.read<UserSearchBloc>();
              bloc.activeSearchId = searchId;
              bloc.add(UserSearchEvent.searchRequested(query: state.query));
            },
          );
        }
        if (state.users.isEmpty) {
          return GlintState(
            kind: GlintStateKind.empty,
            title: context.l10n.accountNoCreatorsFound,
            body: context.l10n.accountCreatorSearchEmptyBody,
            actionLabel: context.l10n.accountBrowseCreators,
            onAction: () {
              unawaited(
                analytics.track(
                  const FeedEmptyCtaTappedEvent(
                    surface: AnalyticsSurfaceValue.searchWallpaperScreen,
                    cta: 'user_search_browse_creators',
                  ),
                ),
              );
              _openCreators(context);
            },
          );
        }
        return _CreatorList(
          key: ValueKey<String>('${state.query}:${searchId ?? ''}'),
          users: state.users,
          queryLength: state.query.trim().length,
          searchId: searchId,
        );
      },
    );
  }
}

/// Opens the creator directory, so an empty search still leads somewhere.
void _openCreators(BuildContext context) {
  context.router.push(CreatorsRoute(source: 'user_search'));
}

/// Creators to follow, shown while the query is empty. Falls back to the Glint hint when there are none.
class _SuggestedCreators extends StatelessWidget {
  const _SuggestedCreators();

  static const int _maxCards = 6;

  @override
  Widget build(BuildContext context) {
    return BlocListener<PublicProfileBloc, PublicProfileState>(
      listenWhen: (prev, curr) => curr.followOutcome != null && prev.followOutcome != curr.followOutcome,
      listener: (context, state) => showFollowOutcomeToast(context, state.followOutcome!),
      child: BlocBuilder<CreatorDirectoryCubit, CreatorDirectoryState>(
        builder: (context, state) {
          if (state.status == CreatorDirectoryStatus.loading) return PrismSkeleton.rows();
          if (state.status == CreatorDirectoryStatus.failed || state.creators.isEmpty) return const _SearchHint();
          final List<DirectoryCreator> creators = state.creators.take(_maxCards).toList(growable: false);
          return ListView(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md),
            children: <Widget>[
              // Past 1.6x the title breaks inside "Creators" next to See all.
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: PrismSectionHeader(
                  title: context.l10n.creatorsToFollow,
                  actionLabel: context.l10n.creatorsSeeAll,
                  onAction: () {
                    analytics.track(const CreatorsSeeAllOpenedEvent(source: 'search'));
                    _openCreators(context);
                  },
                  padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.sm),
                ),
              ),
              for (final DirectoryCreator creator in creators)
                Padding(
                  padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
                  child: CreatorDirectoryCard(
                    creator: creator,
                    followed: state.followed.contains(creator.uid),
                    source: 'search',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SearchHint extends StatelessWidget {
  const _SearchHint();

  @override
  Widget build(BuildContext context) {
    // Above the centre, where the eye lands first, and clear of the keyboard.
    return Align(
      alignment: const Alignment(0, -0.35),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PrismSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Glint(mood: GlintMood.curious),
            const SizedBox(height: PrismSpace.md),
            Text(
              context.l10n.accountSearchCreatorsByName,
              textAlign: TextAlign.center,
              style: PrismTextStyles.body(context),
            ),
            const SizedBox(height: PrismSpace.lg),
            PrismButton(
              label: context.l10n.creatorsToFollow,
              variant: PrismButtonVariant.tonal,
              size: PrismButtonSize.compact,
              onPressed: () => _openCreators(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatorList extends StatefulWidget {
  const _CreatorList({super.key, required this.users, required this.queryLength, this.searchId});
  final String? searchId;

  final List<UserSearchUser> users;
  final int queryLength;

  @override
  State<_CreatorList> createState() => _CreatorListState();
}

class _CreatorListState extends State<_CreatorList> {
  late DateTime _shownAt;

  @override
  void initState() {
    super.initState();
    _shownAt = DateTime.now();
  }

  @override
  void didUpdateWidget(_CreatorList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchId != widget.searchId || !identical(oldWidget.users, widget.users)) {
      _shownAt = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: EdgeInsets.only(top: PrismSpace.xxs, bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md),
      itemCount: widget.users.length,
      itemBuilder: (context, index) => _CreatorRow(
        user: widget.users[index],
        index: index,
        queryLength: widget.queryLength,
        searchId: widget.searchId,
        shownAt: _shownAt,
      ),
    );
  }
}

class _CreatorRow extends StatelessWidget {
  const _CreatorRow({required this.user, required this.index, required this.queryLength, this.searchId, this.shownAt});
  final String? searchId;

  final UserSearchUser user;
  final int index;
  final int queryLength;
  final DateTime? shownAt;

  @override
  Widget build(BuildContext context) {
    final String followers = context.l10n.accountFollowersCount(user.followerCount);
    return PrismRow(
      padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page, vertical: PrismSpace.xs),
      leading: PrismAvatar(url: user.profilePhoto, name: user.name),
      title: user.name,
      subtitle: '@${user.username} · $followers',
      onTap: () {
        PrismHaptics.tap();
        final int? timeToClickMs = shownAt == null
            ? null
            : DateTime.now().difference(shownAt!).inMilliseconds.clamp(0, 86400000);
        analytics.track(
          UserSearchResultOpenedEvent(
            resultUserId: user.id.trim().isNotEmpty ? user.id : 'unknown',
            index: index,
            queryLength: queryLength,
            searchId: searchId,
            timeToClickMs: timeToClickMs,
          ),
        );
        context.router.push(ProfileRoute(profileIdentifier: user.id));
      },
    );
  }
}
