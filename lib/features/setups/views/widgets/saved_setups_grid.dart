import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/features/favourite_walls/views/widgets/fav_grid.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// Favourites with a switch between wallpapers and setups.
class FavouritesWithSetups extends StatefulWidget {
  const FavouritesWithSetups({super.key});

  @override
  State<FavouritesWithSetups> createState() => _FavouritesWithSetupsState();
}

class _FavouritesWithSetupsState extends State<FavouritesWithSetups> {
  bool _setups = false;
  StreamSubscription<PrismUsersV2>? _session;

  @override
  void initState() {
    super.initState();
    if (!getIt.isRegistered<SessionRepository>()) return;
    // The page stays open when a session ends, so it has to let go of the account's setups itself.
    _session = getIt<SessionRepository>().watchCurrentUser().skip(1).listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_session?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xs),
          child: PrismSegmented<bool>(
            values: const <bool>[false, true],
            selected: _setups,
            labelOf: (bool setups) => setups ? l10n.setupsTitle : l10n.setupsWallpapers,
            onChanged: (bool setups) => setState(() => _setups = setups),
          ),
        ),
        Expanded(
          child: _setups
              ? (app_state.prismUser.loggedIn
                    ? SavedSetupsGrid(key: ValueKey<String>(app_state.prismUser.id))
                    : SignInPrompt(feature: l10n.setupsTitle))
              : const FavouriteGrid(),
        ),
      ],
    );
  }
}

/// The setups the user saved, newest first.
class SavedSetupsGrid extends StatefulWidget {
  const SavedSetupsGrid({super.key});

  @override
  State<SavedSetupsGrid> createState() => _SavedSetupsGridState();
}

class _SavedSetupsGridState extends State<SavedSetupsGrid> {
  final SavedSetupsStore _saved = getIt<SavedSetupsStore>();
  List<HomeSetup>? _setups;
  bool _failed = false;

  /// The ids that were asked for. One that is gone or not public never comes back, so it is not asked for again.
  final Set<String> _asked = <String>{};

  @override
  void initState() {
    super.initState();
    _saved.addListener(_loadNew);
    // After this build, because a new account empties the store and every heart on screen listens to it.
    unawaited(Future<void>.microtask(_load));
  }

  @override
  void dispose() {
    _saved.removeListener(_loadNew);
    super.dispose();
  }

  /// Reads the setups that were saved on a page above this one.
  Future<void> _loadNew() async {
    if (_setups == null) return;
    final List<String> added = _saved.value.where(_asked.add).toList(growable: false);
    if (added.isEmpty) return;
    try {
      final List<HomeSetup> setups = await getIt<SetupsRepository>().byIds(added);
      if (mounted) setState(() => _setups = <HomeSetup>[...setups, ...?_setups]);
    } catch (error, stackTrace) {
      logger.w('[Setups] new saves not loaded', error: error, stackTrace: stackTrace);
      _asked.removeAll(added);
      // With no other setup to show, the page would say that nothing is saved.
      final List<String> ids = _saved.value;
      final bool showsOther = (_setups ?? const <HomeSetup>[]).any((HomeSetup s) => ids.contains(s.id));
      if (!mounted || showsOther || !ids.any(added.contains)) return;
      setState(() {
        _setups = null;
        _failed = true;
      });
    }
  }

  Future<void> _load({bool force = false}) async {
    if (_failed) setState(() => _failed = false);
    try {
      await _saved.ensureLoaded(force: force);
      final List<String> ids = _saved.value;
      final List<HomeSetup> setups = await getIt<SetupsRepository>().byIds(ids);
      if (!mounted) return;
      _asked
        ..clear()
        ..addAll(ids);
      setState(() => _setups = setups);
      // A heart tapped while this loaded.
      unawaited(_loadNew());
    } catch (_) {
      if (mounted) setState(() => _failed = _setups == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<HomeSetup>? loaded = _setups;
    if (loaded == null) {
      return _failed
          ? GlintState(
              kind: GlintStateKind.error,
              title: l10n.setupsLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: _load,
            )
          : const CustomScrollView(slivers: <Widget>[SetupsSliverSkeleton()]);
    }
    return ValueListenableBuilder<List<String>>(
      valueListenable: _saved,
      builder: (BuildContext context, List<String> ids, _) {
        // A heart taken off here leaves the grid at once.
        final Map<String, HomeSetup> byId = <String, HomeSetup>{for (final HomeSetup s in loaded) s.id: s};
        final List<HomeSetup> setups = <HomeSetup>[for (final String id in ids) ?byId[id]];
        if (setups.isEmpty) {
          return GlintState(
            kind: GlintStateKind.empty,
            title: l10n.setupsSavedEmptyTitle,
            body: l10n.setupsSavedEmptyBody,
            actionLabel: l10n.setupsBrowse,
            onAction: () =>
                context.router.root.navigate(const DashboardRoute(children: <PageRouteInfo>[SetupsTabRoute()])),
          );
        }
        return PrismRefresh(
          onRefresh: () => _load(force: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.xs)),
              SetupsSliverGrid(setups: setups, surface: 'favourites', showPlatform: true),
              const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.xxl)),
            ],
          ),
        );
      },
    );
  }
}
