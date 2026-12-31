import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/domain/setup_steps.dart';
import 'package:Prism/features/setups/views/pages/setups_tab_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'setup_fixtures.dart';

void main() {
  test('fromData reads a server document', () {
    final HomeSetup setup = setupOf('s1');

    expect(setup.platform, SetupPlatform.android);
    expect(setup.styles, <SetupStyle>[SetupStyle.dark, SetupStyle.widgets]);
    expect(setup.wallpaper, const PrismSetupWallpaper(wallId: 'WALL1', title: 'Dunes'));
    expect(setup.icons, const SetupPart('Arcticons'));
    expect(setup.widgets, const <SetupPart>[SetupPart('KWGT'), SetupPart('Clock', builtIn: true)]);
    expect(setup.home.aspectRatio, closeTo(1080 / 2340, 0.001));
    expect(setup.lock?.thumbUrl, 'https://img.example.com/lock-thumb.jpg');
  });

  test('fromData refuses what the app cannot show and survives wrong types', () {
    expect(HomeSetup.fromData('s', <String, dynamic>{'state': 'uploading', 'creatorUid': 'a'}), isNull);
    expect(HomeSetup.fromData('s', setupDoc(platform: 'windows')), isNull);
    expect(HomeSetup.fromData('s', <String, dynamic>{...setupDoc(), 'home': 'x'}), isNull);
    final HomeSetup odd = setupOf('s', <String, dynamic>{
      ...setupDoc(),
      'styles': 'dark',
      'widgets': <Object?>[
        1,
        <String, dynamic>{'name': ''},
      ],
      'wallpaper': null,
      'lock': <String, dynamic>{},
      'saveCount': '9',
    });
    expect(odd.styles, isEmpty);
    expect(odd.widgets, isEmpty);
    expect(odd.wallpaper, const OtherSetupWallpaper());
    expect(odd.lock, isNull);
    expect(odd.saveCount, 0);
  });

  test('a filter names one server facet, for one phone or for all', () {
    final SetupFacet dark = SetupFacet.style(SetupStyle.dark);
    expect(SetupFacet.query(null, null), isNull);
    expect(SetupFacet.query(null, SetupPlatform.ios), 'platform:ios');
    expect(SetupFacet.query(dark, null), 'style:dark');
    expect(SetupFacet.query(dark, SetupPlatform.ios), 'ios/style:dark');
    expect(SetupFacet.app('Nova  Launcher 8').value, 'app:nova-launcher-8');
    expect(SetupFacet.icons('Shortcuts icons').value, 'icons:shortcuts-icons');
    expect(SetupFacet.word('by Mira')?.value, 'word:mira');
    expect(SetupFacet.word(' ... '), isNull);
  });

  test('words drop accents like the server and keep other scripts', () {
    expect(setupWords('Café del-Mar!'), <String>['cafe', 'del', 'mar']);
    expect(setupWords('रात 2'), isNotEmpty);
  });

  group('steps', () {
    test('an Android setup on Android has a step for each part, in the order to do them', () {
      final List<SetupStep> steps = setupSteps(setupOf('s'), SetupPlatform.android);
      expect(steps.map((SetupStep s) => s.key), <String>['wallpaper', 'launcher', 'icons', 'widget0', 'widget1']);
      expect(steps.map((SetupStep s) => s.inStore), <bool>[false, true, true, true, false]);
    });

    test('the other phone gets the wallpaper only, and nothing when it is not on Prism', () {
      expect(setupSteps(setupOf('s'), SetupPlatform.ios).map((SetupStep s) => s.key), <String>['wallpaper']);
      final HomeSetup own = setupOf('s', setupDoc(wallpaper: <String, dynamic>{'kind': 'other', 'label': ''}));
      expect(setupSteps(own, SetupPlatform.ios), isEmpty);
    });

    test('default icons and a launcher that came with the phone need no step', () {
      final HomeSetup plain = setupOf(
        's',
        setupDoc(
          launcher: 'Pixel Launcher',
          icons: <String, dynamic>{'name': 'Default', 'builtIn': true},
          widgets: const <Map<String, dynamic>>[],
        ),
      );
      expect(setupSteps(plain, SetupPlatform.android).map((SetupStep s) => s.key), <String>['wallpaper']);
    });
  });

  test('a store link is always a search on the store, whatever the name holds', () {
    final Uri play = storeSearchUri('https://evil.example/?x=1&c=y', SetupPlatform.android);
    expect(play.host, 'play.google.com');
    expect(play.queryParameters, <String, String>{'q': 'https://evil.example/?x=1&c=y', 'c': 'apps'});
    expect(
      storeSearchUri('Widgetsmith', SetupPlatform.ios).toString(),
      'https://apps.apple.com/search?term=Widgetsmith',
    );
  });

  test('the setup of the week is the most saved one of the last seven days', () {
    final DateTime now = DateTime(2026, 12, 31);
    HomeSetup at(String id, int days, int saves) => setupOf(
      id,
      setupDoc(
        saveCount: saves,
        approvedAt: now.subtract(Duration(days: days)),
      ),
    );
    final List<HomeSetup> newest = <HomeSetup>[at('a', 1, 2), at('b', 3, 8), at('c', 5, 4), at('d', 20, 90)];
    expect(setupOfTheWeek(newest, now: now)?.id, 'b');
    expect(setupOfTheWeek(newest.take(3).toList(), now: now), isNull);
    expect(setupOfTheWeek(newest, now: now.add(const Duration(days: 30))), isNull);
  });
}
