import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

extension NavTabView on NavTab {
  IconData get icon => switch (this) {
    NavTab.home => PrismIcons.home,
    NavTab.search => PrismIcons.search,
    NavTab.rewards => PrismIcons.redeem,
    NavTab.collection => PrismIcons.gridView,
    NavTab.setups => PrismIcons.widgets,
  };

  /// The filled glyph of the open tab.
  IconData get activeIcon => switch (this) {
    NavTab.home => PrismIcons.homeFilled,
    NavTab.search => PrismIcons.searchFilled,
    NavTab.rewards => PrismIcons.redeemFilled,
    NavTab.collection => PrismIcons.gridViewFilled,
    NavTab.setups => PrismIcons.widgetsFilled,
  };

  NavTabValue get analyticsValue => switch (this) {
    NavTab.home => NavTabValue.home,
    NavTab.search => NavTabValue.search,
    NavTab.rewards => NavTabValue.streak,
    NavTab.collection => NavTabValue.collection,
    NavTab.setups => NavTabValue.setups,
  };

  String label(BuildContext context) => switch (this) {
    NavTab.home => context.l10n.wallpaperNavHome,
    NavTab.search => context.l10n.wallpaperNavSearch,
    NavTab.rewards => context.l10n.wallpaperNavRewards,
    NavTab.collection => context.l10n.wallpaperNavCollections,
    NavTab.setups => context.l10n.setupsTitle,
  };
}
