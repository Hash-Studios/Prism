import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:flutter/foundation.dart';

/// The bottom bar destinations. The order here is the dashboard's route order, which never changes; [LayoutPrefs]
/// only changes the order the bar draws them in.
enum NavTab {
  home,
  search,
  rewards,
  collection,
  setups;

  /// False for a tab that is switched off for everyone. The bar, the More entry and the settings leave it out.
  bool get isAvailable => this != setups || SetupsConfig.enabled;

  static Iterable<NavTab> get available => values.where((tab) => tab.isAvailable);
}

/// How big the tiles of every wallpaper grid are. [minColumns] is the phone count, and [tileWidth] adds a column for
/// each extra width step on a tablet or in landscape.
enum WallGridDensity {
  compact(minColumns: 3, tileWidth: 120),
  comfortable(minColumns: 2, tileWidth: 180),
  large(minColumns: 1, tileWidth: 360);

  const WallGridDensity({required this.minColumns, required this.tileWidth});

  final int minColumns;
  final double tileWidth;

  /// Columns for a grid [width] logical pixels wide.
  int columnsFor(double width) => (width / tileWidth).floor().clamp(minColumns, 8);

  /// One step toward bigger tiles, or null at [large].
  WallGridDensity? get larger => index == values.length - 1 ? null : values[index + 1];

  /// One step toward smaller tiles, or null at [compact].
  WallGridDensity? get smaller => index == 0 ? null : values[index - 1];
}

/// The user's layout of the app: the bottom bar, the wallpaper grid, the place of the profile and notifications
/// controls, and the Home feed tab to open on.
///
/// Every value is legal: [tabOrder] holds each [NavTab] once and [hiddenTabs] never holds [NavTab.home].
/// [LayoutPrefs.fromMap] repairs a stored copy that breaks a rule. [visibleTabs] always has [minVisibleTabs] or more.
@immutable
class LayoutPrefs {
  const LayoutPrefs({
    this.tabOrder = defaultTabOrder,
    this.hiddenTabs = const <NavTab>{},
    this.density = WallGridDensity.comfortable,
    this.feedTab = HomeFeedChip.forYou,
    this.oneHanded = false,
    this.followingRow = true,
  });

  static const int minVisibleTabs = 3;

  /// Setups is not in it: [availableTabs] puts it next to Home while it is on.
  static const List<NavTab> defaultTabOrder = <NavTab>[NavTab.home, NavTab.search, NavTab.rewards, NavTab.collection];

  /// The order the user chose. It names Setups only after the user moved a tab while Setups was on.
  final List<NavTab> tabOrder;
  final Set<NavTab> hiddenTabs;
  final WallGridDensity density;

  /// The profile and the notifications sit in the bottom bar, in thumb reach, instead of the top bar.
  final bool oneHanded;

  /// Home shows the row of followed topics. On by default.
  final bool followingRow;

  /// The Home feed tab the user saw last. It stays on this device and does not sync.
  final HomeFeedChip feedTab;

  /// The tabs that exist now, in bar order. Setups joins next to Home until the user moves it.
  List<NavTab> get availableTabs => <NavTab>[
    for (final NavTab tab in tabOrder) ...<NavTab>[
      if (tab.isAvailable) tab,
      if (tab == NavTab.home && NavTab.setups.isAvailable && !tabOrder.contains(NavTab.setups)) NavTab.setups,
    ],
  ];

  List<NavTab> get visibleTabs {
    final Set<NavTab> hidden = _hiddenNow;
    return availableTabs.where((tab) => !hidden.contains(tab)).toList(growable: false);
  }

  /// [hiddenTabs] in bar order, less the last ones when a tab that was switched off for everyone leaves too few in the bar.
  Set<NavTab> get _hiddenNow {
    final Set<NavTab> hidden = availableTabs.where(hiddenTabs.contains).toSet();
    while (hidden.isNotEmpty && availableTabs.length - hidden.length < minVisibleTabs) {
      hidden.remove(hidden.last);
    }
    return hidden;
  }

  /// Hidden tabs in bar order, for the More entry.
  List<NavTab> get hiddenInOrder => availableTabs.where(_hiddenNow.contains).toList(growable: false);

  bool canHide(NavTab tab) => tab != NavTab.home && !hiddenTabs.contains(tab) && visibleTabs.length > minVisibleTabs;

  /// The bar, grid and controls parts equal the defaults. [feedTab] is not a setting, so it does not count.
  bool get isDefaultLayout =>
      listEquals(availableTabs, const LayoutPrefs().availableTabs) &&
      hiddenInOrder.isEmpty &&
      density == WallGridDensity.comfortable &&
      !oneHanded &&
      followingRow;

  /// [tab] shown or hidden. A change that breaks a rule returns this object unchanged.
  LayoutPrefs withTabVisible(NavTab tab, {required bool visible}) {
    if (visible) {
      if (!hiddenTabs.contains(tab)) return this;
      // A hidden tab that is in the bar now, because too few were left, stays there.
      final Set<NavTab> hidden = _hiddenNow;
      return copyWith(hiddenTabs: hiddenTabs.where((t) => t != tab && (!t.isAvailable || hidden.contains(t))).toSet());
    }
    return canHide(tab) ? copyWith(hiddenTabs: {...hiddenTabs, tab}) : this;
  }

  /// The tab at [from] moved to [to], both indexes into [availableTabs] after the move, as in a list reorder.
  LayoutPrefs withTabMoved(int from, int to) {
    final List<NavTab> order = availableTabs;
    if (from == to || from < 0 || to < 0 || from >= order.length || to >= order.length) return this;
    order.insert(to, order.removeAt(from));
    // A tab that is switched off keeps its place, for when it is back.
    for (final (int i, NavTab tab) in tabOrder.indexed) {
      if (!tab.isAvailable) order.insert(i.clamp(0, order.length), tab);
    }
    return copyWith(tabOrder: order);
  }

  /// This account copy with the place and hidden state of Setups from the [device] copy, when it does not name Setups. A
  /// device writes such a copy while Setups is switched off, so it says nothing about that tab.
  LayoutPrefs withSetupsOf(LayoutPrefs device) {
    if (tabOrder.contains(NavTab.setups)) return this;
    final int at = device.tabOrder.indexOf(NavTab.setups);
    return copyWith(
      tabOrder: at < 0 ? null : ([...tabOrder]..insert(at.clamp(0, tabOrder.length), NavTab.setups)),
      hiddenTabs: device.hiddenTabs.contains(NavTab.setups) ? {...hiddenTabs, NavTab.setups} : null,
    );
  }

  /// The bar, grid and controls back to the defaults. The feed tab stays.
  LayoutPrefs resetLayout() => LayoutPrefs(feedTab: feedTab);

  LayoutPrefs copyWith({
    List<NavTab>? tabOrder,
    Set<NavTab>? hiddenTabs,
    WallGridDensity? density,
    HomeFeedChip? feedTab,
    bool? oneHanded,
    bool? followingRow,
  }) => LayoutPrefs(
    tabOrder: List<NavTab>.unmodifiable(tabOrder ?? this.tabOrder),
    hiddenTabs: Set<NavTab>.unmodifiable(hiddenTabs ?? this.hiddenTabs),
    density: density ?? this.density,
    feedTab: feedTab ?? this.feedTab,
    oneHanded: oneHanded ?? this.oneHanded,
    followingRow: followingRow ?? this.followingRow,
  );

  /// [toLayoutMap] for this device. It also keeps the place of a tab that is switched off now.
  Map<String, Object> toDeviceMap() => <String, Object>{
    ...toLayoutMap(),
    'tabs': [for (final NavTab tab in tabOrder) tab.name],
    'hidden': [for (final NavTab tab in hiddenTabs) tab.name],
  };

  /// The synced part: `{tabs, hidden, density}`, plus `oneHanded: true` when it is on. The store adds `changedAt`.
  Map<String, Object> toLayoutMap() => <String, Object>{
    // Only the available tabs, so the account copy names Setups only once it is on, after the rules accept it.
    'tabs': [for (final NavTab tab in availableTabs) tab.name],
    // The user's choices, also one that shows now because too few tabs are left.
    'hidden': [
      for (final NavTab tab in availableTabs)
        if (hiddenTabs.contains(tab)) tab.name,
    ],
    'density': density.name,
    // Written only when on, so builds without the rules change still accept an off copy.
    if (oneHanded) 'oneHanded': true,
    // Written only when off, so builds without the rules change still accept the default.
    if (!followingRow) 'followingRow': false,
  };

  /// Reads [toLayoutMap] output over [feedTab]. Unknown names are dropped and missing tabs are added at the end.
  factory LayoutPrefs.fromMap(Map<Object?, Object?> raw, {HomeFeedChip feedTab = HomeFeedChip.forYou}) {
    List<NavTab> names(Object? value) => value is List
        ? value.map((name) => NavTab.values.asNameMap()[name]).whereType<NavTab>().toSet().toList()
        : <NavTab>[];
    final List<NavTab> order = names(raw['tabs']);
    for (final NavTab tab in defaultTabOrder) {
      if (!order.contains(tab)) order.add(tab);
    }
    final List<NavTab> hidden = names(raw['hidden'])..remove(NavTab.home);
    return LayoutPrefs(
      tabOrder: List<NavTab>.unmodifiable(order),
      hiddenTabs: Set<NavTab>.unmodifiable(hidden),
      density: WallGridDensity.values.asNameMap()[raw['density']] ?? WallGridDensity.comfortable,
      feedTab: feedTab,
      oneHanded: raw['oneHanded'] == true,
      followingRow: raw['followingRow'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LayoutPrefs &&
      listEquals(other.tabOrder, tabOrder) &&
      setEquals(other.hiddenTabs, hiddenTabs) &&
      other.density == density &&
      other.feedTab == feedTab &&
      other.oneHanded == oneHanded &&
      other.followingRow == followingRow;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tabOrder),
    Object.hashAllUnordered(hiddenTabs),
    density,
    feedTab,
    oneHanded,
    followingRow,
  );
}
