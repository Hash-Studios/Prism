import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/coins/coin_pill.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/shop/biz/bloc/shop_bloc.j.dart';
import 'package:Prism/features/shop/domain/shop_catalog.dart';
import 'package:Prism/features/shop/views/widgets/shop_item_sheet.dart';
import 'package:Prism/features/shop/views/widgets/shop_item_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

String _kindLabel(ShopItemKind kind, AppLocalizations l10n) => switch (kind) {
  ShopItemKind.theme => l10n.economyShopThemes,
  ShopItemKind.appIcon => l10n.economyShopIcons,
  ShopItemKind.frame => l10n.economyShopFrames,
  ShopItemKind.nameGlow => l10n.economyShopGlows,
};

@RoutePage()
class ShopPage extends StatelessWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ShopBloc>(
      create: (_) => getIt<ShopBloc>()..add(const ShopEvent.started()),
      child: const _ShopView(),
    );
  }
}

class _ShopView extends StatefulWidget {
  const _ShopView();

  @override
  State<_ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends State<_ShopView> {
  @override
  void initState() {
    super.initState();
    unawaited(
      analytics.track(ShopActionEvent(action: 'page_viewed', balance: CoinsService.instance.balanceNotifier.value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ShopBloc, ShopState>(
      builder: (BuildContext context, ShopState state) {
        final List<ShopItem> items = state.items;
        final DateTime now = DateTime.now();
        return PrismPage(
          title: context.l10n.economyShopTitle,
          actions: <Widget>[
            ValueListenableBuilder<int>(
              valueListenable: CoinsService.instance.balanceNotifier,
              builder: (BuildContext context, int balance, _) => CoinBalancePill(balance: balance),
            ),
            const SizedBox(width: PrismSpace.xs),
          ],
          body: CustomScrollView(
            slivers: <Widget>[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.md),
                sliver: SliverToBoxAdapter(
                  child: PrismSegmented<ShopItemKind>(
                    values: ShopItemKind.values,
                    selected: state.kind,
                    labelOf: (ShopItemKind kind) => _kindLabel(kind, context.l10n),
                    onChanged: (ShopItemKind kind) {
                      unawaited(analytics.track(ShopActionEvent(action: 'tab_switched', itemKind: kind.name)));
                      context.read<ShopBloc>().add(ShopEvent.kindChanged(kind));
                    },
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  PrismSpace.page,
                  0,
                  PrismSpace.page,
                  PrismSpace.xxl + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: PrismSpace.sm,
                    crossAxisSpacing: PrismSpace.sm,
                    childAspectRatio: 0.85,
                  ),
                  itemCount: items.length,
                  itemBuilder: (BuildContext context, int index) {
                    final ShopItem item = items[index];
                    return ShopItemTile(
                      item: item,
                      owned: state.isOwned(item),
                      equipped: state.isEquipped(item),
                      availability: state.availability(item, now: now),
                      onTap: () => showShopItemSheet(context, item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
