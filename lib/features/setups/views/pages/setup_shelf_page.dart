import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/biz/setups_list_cubit.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Every setup with one thing in common: a style, an icon look, a colour, an app, a wallpaper or a creator.
@RoutePage()
class SetupShelfPage extends StatelessWidget {
  const SetupShelfPage({super.key, required this.title, this.facet, this.creatorUid, this.platform});

  final String title;
  final SetupFacet? facet;
  final String? creatorUid;
  final SetupPlatform? platform;

  @override
  Widget build(BuildContext context) => BlocProvider<SetupsListCubit>(
    create: (_) =>
        SetupsListCubit(getIt<SetupsRepository>(), platform: platform, facet: facet, creatorUid: creatorUid)..load(),
    child: _ShelfView(title: title),
  );
}

class _ShelfView extends StatefulWidget {
  const _ShelfView({required this.title});

  final String title;

  @override
  State<_ShelfView> createState() => _ShelfViewState();
}

class _ShelfViewState extends State<_ShelfView> {
  @override
  void initState() {
    super.initState();
    unawaited(getIt<SavedSetupsStore>().ensureLoaded().catchError((Object _) {}));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupsListCubit cubit = context.read<SetupsListCubit>();
    return PrismPage(
      title: widget.title,
      maxContentWidth: double.infinity,
      body: BlocBuilder<SetupsListCubit, SetupsListState>(
        builder: (BuildContext context, SetupsListState state) {
          final List<HomeSetup>? setups = state.setups;
          if (setups == null && state.failed) {
            return GlintState(
              kind: GlintStateKind.error,
              title: l10n.setupsLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: cubit.load,
            );
          }
          if (setups != null && setups.isEmpty) {
            final SetupPlatform? platform = state.platform;
            return GlintState(
              kind: GlintStateKind.empty,
              title: l10n.setupsEmptyTitle,
              body: platform == null ? null : l10n.setupsEmptyPhoneBody(platform.label(l10n)),
              actionLabel: platform == null ? null : l10n.setupsShowAllPhones,
              onAction: platform == null ? null : () => cubit.setPlatform(null),
            );
          }
          return SetupsPager(
            onNearEnd: cubit.loadMore,
            child: CustomScrollView(
              slivers: <Widget>[
                if (setups == null)
                  const SetupsSliverSkeleton()
                else
                  SetupsSliverGrid(setups: setups, surface: 'shelf', showPlatform: state.platform == null),
                const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.xxl)),
              ],
            ),
          );
        },
      ),
    );
  }
}
