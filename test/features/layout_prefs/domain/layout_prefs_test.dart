import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/layout_prefs/data/layout_prefs_store.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/profile_user_fixture.dart';

void main() {
  _setupsTabTests();

  test('fromMap repairs missing or wrongly typed tab lists', () {
    for (final raw in <Map<Object?, Object?>>[
      {},
      {'tabs': false, 'hidden': 'search'},
    ]) {
      expect(LayoutPrefs.fromMap(raw), const LayoutPrefs());
    }
  });

  test('defaults are the four tabs in order, none hidden, comfortable grid, For you feed', () {
    const LayoutPrefs prefs = LayoutPrefs();

    expect(prefs.tabOrder, <NavTab>[NavTab.home, NavTab.search, NavTab.rewards, NavTab.collection]);
    expect(prefs.hiddenTabs, isEmpty);
    expect(prefs.density, WallGridDensity.comfortable);
    expect(prefs.feedTab, HomeFeedChip.forYou);
    expect(prefs.isDefaultLayout, isTrue);
  });

  test('home cannot be hidden', () {
    const LayoutPrefs prefs = LayoutPrefs();

    expect(prefs.canHide(NavTab.home), isFalse);
    expect(prefs.withTabVisible(NavTab.home, visible: false), equals(prefs));
  });

  test('a tab can be hidden while three tabs stay visible, and shown again', () {
    const LayoutPrefs prefs = LayoutPrefs();

    final LayoutPrefs hidden = prefs.withTabVisible(NavTab.search, visible: false);

    expect(hidden.visibleTabs, <NavTab>[NavTab.home, NavTab.rewards, NavTab.collection]);
    expect(hidden.hiddenInOrder, <NavTab>[NavTab.search]);
    expect(hidden.canHide(NavTab.rewards), isFalse);
    expect(hidden.withTabVisible(NavTab.rewards, visible: false), equals(hidden));
    expect(hidden.withTabVisible(NavTab.search, visible: true), equals(prefs));
  });

  test('withTabMoved moves a tab in the list order', () {
    const LayoutPrefs prefs = LayoutPrefs();

    expect(prefs.withTabMoved(0, 3).tabOrder, <NavTab>[NavTab.search, NavTab.rewards, NavTab.collection, NavTab.home]);
  });

  test('withTabMoved returns the same object for out-of-range indexes', () {
    const LayoutPrefs prefs = LayoutPrefs();

    expect(prefs.withTabMoved(-1, 0), same(prefs));
    expect(prefs.withTabMoved(0, 4), same(prefs));
    expect(prefs.withTabMoved(4, 0), same(prefs));
  });

  test('resetLayout restores the bar and density and keeps the feed tab', () {
    const LayoutPrefs changed = LayoutPrefs(
      tabOrder: <NavTab>[NavTab.collection, NavTab.home, NavTab.search, NavTab.rewards],
      hiddenTabs: <NavTab>{NavTab.search},
      density: WallGridDensity.compact,
      feedTab: HomeFeedChip.latest,
    );

    final LayoutPrefs reset = changed.resetLayout();

    expect(reset, equals(const LayoutPrefs(feedTab: HomeFeedChip.latest)));
    expect(reset.feedTab, HomeFeedChip.latest);
    expect(reset.isDefaultLayout, isTrue);
  });

  test('fromMap repairs an invalid stored copy', () {
    final LayoutPrefs prefs = LayoutPrefs.fromMap(const <Object?, Object?>{
      'tabs': <Object?>['collection', 'bogus', 'home'],
      'hidden': <Object?>['home', 'search', 'rewards'],
      'density': 'huge',
    });

    expect(prefs.tabOrder, <NavTab>[NavTab.collection, NavTab.home, NavTab.search, NavTab.rewards]);
    expect(prefs.hiddenInOrder, <NavTab>[NavTab.search]);
    expect(prefs.density, WallGridDensity.comfortable);
  });

  test('toLayoutMap and fromMap round trip to an equal object', () {
    final LayoutPrefs prefs = const LayoutPrefs(
      tabOrder: <NavTab>[NavTab.rewards, NavTab.home, NavTab.collection, NavTab.search],
      hiddenTabs: <NavTab>{NavTab.collection},
      density: WallGridDensity.large,
    ).copyWith(feedTab: HomeFeedChip.popular);

    final LayoutPrefs restored = LayoutPrefs.fromMap(prefs.toLayoutMap(), feedTab: HomeFeedChip.popular);

    expect(restored, equals(prefs));
  });

  test('oneHanded defaults to off and is not synced until it is on', () {
    const LayoutPrefs prefs = LayoutPrefs();

    expect(prefs.oneHanded, isFalse);
    expect(prefs.toLayoutMap().containsKey('oneHanded'), isFalse);
  });

  test('copyWith oneHanded is written to the synced map', () {
    expect(const LayoutPrefs().copyWith(oneHanded: true).toLayoutMap()['oneHanded'], isTrue);
  });

  test('fromMap reads oneHanded only when it is true', () {
    const Map<Object?, Object?> map = <Object?, Object?>{};

    expect(LayoutPrefs.fromMap(const {'oneHanded': true}).oneHanded, isTrue);
    expect(LayoutPrefs.fromMap(const {'oneHanded': 'yes'}).oneHanded, isFalse);
    expect(LayoutPrefs.fromMap(map).oneHanded, isFalse);
  });

  test('toLayoutMap and fromMap round trip oneHanded', () {
    final LayoutPrefs prefs = const LayoutPrefs().copyWith(oneHanded: true);

    expect(LayoutPrefs.fromMap(prefs.toLayoutMap()), equals(prefs));
  });

  test('oneHanded makes the layout non-default, and resetLayout turns it off', () {
    final LayoutPrefs prefs = const LayoutPrefs().copyWith(oneHanded: true);

    expect(prefs.isDefaultLayout, isFalse);
    expect(prefs.resetLayout().oneHanded, isFalse);
  });

  test('prefs that differ only in oneHanded are not equal', () {
    expect(const LayoutPrefs().copyWith(oneHanded: true), isNot(equals(const LayoutPrefs())));
  });

  test('followingRow is on by default and reads as off only when stored off', () {
    expect(const LayoutPrefs().followingRow, isTrue);
    expect(LayoutPrefs.fromMap(const <Object?, Object?>{}).followingRow, isTrue);
    expect(LayoutPrefs.fromMap(const {'followingRow': false}).followingRow, isFalse);
  });

  test('toLayoutMap leaves followingRow out when on and writes false when off', () {
    expect(const LayoutPrefs().toLayoutMap().containsKey('followingRow'), isFalse);
    expect(const LayoutPrefs(followingRow: false).toLayoutMap()['followingRow'], isFalse);
  });

  test('followingRow off makes the layout non-default, and resetLayout turns it on', () {
    final LayoutPrefs prefs = const LayoutPrefs().copyWith(followingRow: false);

    expect(prefs.isDefaultLayout, isFalse);
    expect(prefs.resetLayout().followingRow, isTrue);
  });

  test('WallGridDensity steps one size at a time and stops at the ends', () {
    expect(WallGridDensity.compact.larger, WallGridDensity.comfortable);
    expect(WallGridDensity.large.larger, isNull);
    expect(WallGridDensity.compact.smaller, isNull);
  });
}

void _setupsTabTests() {
  group('the Setups tab', () {
    tearDown(() => SetupsConfig.debugOverride = null);

    test('joins next to Home when it is switched on, and the default stays the default', () {
      const LayoutPrefs prefs = LayoutPrefs();
      expect(prefs.toLayoutMap()['tabs'], isNot(contains('setups')));
      SetupsConfig.debugOverride = true;
      expect(prefs.availableTabs, <NavTab>[
        NavTab.home,
        NavTab.setups,
        NavTab.search,
        NavTab.rewards,
        NavTab.collection,
      ]);
      expect(prefs.isDefaultLayout, isTrue);
    });

    test('keeps the place the user gives it, and a copy from an older build still has it', () {
      SetupsConfig.debugOverride = true;
      final LayoutPrefs moved = const LayoutPrefs().withTabMoved(1, 4);
      expect(moved.availableTabs.last, NavTab.setups);
      expect(LayoutPrefs.fromMap(moved.toLayoutMap()), moved);
      final LayoutPrefs older = LayoutPrefs.fromMap(<String, Object>{
        'tabs': <String>['collection', 'home', 'search', 'rewards'],
      });
      expect(older.availableTabs.take(3), <NavTab>[NavTab.collection, NavTab.home, NavTab.setups]);
    });

    test('does not count for the three tabs that must stay while it is off', () {
      SetupsConfig.debugOverride = true;
      final LayoutPrefs two = const LayoutPrefs()
          .withTabVisible(NavTab.search, visible: false)
          .withTabVisible(NavTab.rewards, visible: false);
      expect(two.visibleTabs, hasLength(3));
      final Map<String, Object> saved = two.toLayoutMap();
      SetupsConfig.debugOverride = false;
      expect(LayoutPrefs.fromMap(saved).visibleTabs, hasLength(3));
      expect(two.visibleTabs, hasLength(3), reason: 'the switch can go off while the app runs');
      expect(two.hiddenInOrder, <NavTab>[NavTab.search]);
      SetupsConfig.debugOverride = true;
      expect(two.hiddenInOrder, <NavTab>[NavTab.search, NavTab.rewards]);
    });

    test('sync with its own upload keeps the hidden Setups tab while Setups is switched off', () async {
      app_state.prismUser = profileUser();
      addTearDown(() => app_state.prismUser = profileUser(id: '', loggedIn: false));
      final SettingsLocalDataSource device = SettingsLocalDataSource(InMemoryLocalStore());
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{'u1': <String, dynamic>{}};
      LayoutPrefsStore newStore() => LayoutPrefsStore(device, firestore);
      SetupsConfig.debugOverride = true;
      final LayoutPrefsStore layout = newStore();
      await layout.update(layout.value.withTabMoved(1, 4).withTabVisible(NavTab.setups, visible: false));
      SetupsConfig.debugOverride = false;
      await layout.update(layout.value.copyWith(density: WallGridDensity.large));
      await layout.flushPendingPush();

      final LayoutPrefsStore restarted = newStore();
      await restarted.syncWithAccount('u1');

      SetupsConfig.debugOverride = true;
      expect(restarted.value.availableTabs.last, NavTab.setups);
      expect(restarted.value.hiddenInOrder, <NavTab>[NavTab.setups]);
      expect(newStore().value, restarted.value);
    });

    test('a newer account copy written while it is off keeps its place and hidden state on this device', () async {
      app_state.prismUser = profileUser();
      addTearDown(() => app_state.prismUser = profileUser(id: '', loggedIn: false));
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      final LayoutPrefsStore layout = LayoutPrefsStore(SettingsLocalDataSource(InMemoryLocalStore()), firestore);
      SetupsConfig.debugOverride = true;
      await layout.update(layout.value.withTabMoved(1, 4).withTabVisible(NavTab.setups, visible: false));
      SetupsConfig.debugOverride = false;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u1': <String, dynamic>{
          'layoutPrefs': <String, Object>{
            ...const LayoutPrefs(density: WallGridDensity.large).toLayoutMap(),
            'changedAt': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
          },
        },
      };
      await layout.syncWithAccount('u1');
      SetupsConfig.debugOverride = true;
      expect(layout.value.density, WallGridDensity.large);
      expect(layout.value.availableTabs.last, NavTab.setups);
      expect(layout.value.hiddenInOrder, <NavTab>[NavTab.setups]);
    });

    test('another account does not get the place and hidden state from the account before it', () async {
      app_state.prismUser = profileUser();
      addTearDown(() => app_state.prismUser = profileUser(id: '', loggedIn: false));
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      final LayoutPrefsStore layout = LayoutPrefsStore(SettingsLocalDataSource(InMemoryLocalStore()), firestore);
      SetupsConfig.debugOverride = true;
      await layout.update(layout.value.withTabMoved(1, 4).withTabVisible(NavTab.setups, visible: false));
      await layout.flushPendingPush();
      SetupsConfig.debugOverride = false;
      final Map<String, Object> copy = const LayoutPrefs(density: WallGridDensity.large).toLayoutMap();
      SetupsConfig.debugOverride = true;
      firestore.docs[FirebaseCollections.usersV2] = <String, Map<String, dynamic>>{
        'u2': <String, dynamic>{
          'layoutPrefs': <String, Object>{
            ...copy,
            'changedAt': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
          },
        },
      };
      app_state.prismUser = profileUser(id: 'u2');
      await layout.syncWithAccount('u2');
      expect(layout.value.density, WallGridDensity.large);
      expect(layout.value.availableTabs.take(2), <NavTab>[NavTab.home, NavTab.setups]);
      expect(layout.value.hiddenInOrder, isEmpty);
    });

    test('off shows the same tab whatever was hidden first, and the account keeps both choices', () {
      for (final List<NavTab> order in <List<NavTab>>[
        <NavTab>[NavTab.search, NavTab.rewards],
        <NavTab>[NavTab.rewards, NavTab.search],
      ]) {
        SetupsConfig.debugOverride = true;
        final LayoutPrefs two = order.fold(
          const LayoutPrefs(),
          (LayoutPrefs prefs, NavTab tab) => prefs.withTabVisible(tab, visible: false),
        );
        SetupsConfig.debugOverride = false;
        expect(two.hiddenInOrder, <NavTab>[NavTab.search]);
        expect(two.toLayoutMap()['hidden'], <String>['search', 'rewards']);
      }
    });

    test('showing a tab while it is off does not hide another one', () {
      SetupsConfig.debugOverride = true;
      final LayoutPrefs two = const LayoutPrefs()
          .withTabVisible(NavTab.search, visible: false)
          .withTabVisible(NavTab.rewards, visible: false);
      SetupsConfig.debugOverride = false;
      expect(two.visibleTabs, contains(NavTab.rewards));
      expect(two.withTabVisible(NavTab.search, visible: true).visibleTabs, LayoutPrefs.defaultTabOrder);
    });

    test('keeps its place and stays hidden through a change made while it is off', () {
      SetupsConfig.debugOverride = true;
      final LayoutPrefs before = const LayoutPrefs().withTabMoved(1, 4).withTabVisible(NavTab.setups, visible: false);
      SetupsConfig.debugOverride = false;
      final LayoutPrefs changed = before.withTabMoved(1, 0);
      expect(changed.toLayoutMap()['tabs'], isNot(contains('setups')), reason: 'the account copy');
      final LayoutPrefs restored = LayoutPrefs.fromMap(changed.toDeviceMap());
      SetupsConfig.debugOverride = true;
      expect(restored.availableTabs, <NavTab>[
        NavTab.search,
        NavTab.home,
        NavTab.rewards,
        NavTab.collection,
        NavTab.setups,
      ]);
      expect(restored.hiddenInOrder, <NavTab>[NavTab.setups]);
    });
  });
}
