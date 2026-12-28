import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/session/data/app_session_tracker.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/features/wallpaper_history/views/widgets/pick_up_row.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

HistoryWall _viewed(String id) => HistoryWall.tryCreate(
  id: id,
  source: WallpaperSource.prism,
  thumbnailUrl: 'https://example.com/$id-thumb.jpg',
  action: HistoryAction.view,
  at: DateTime(2026, 10, 28, 9),
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => AnalyticsRuntime.instance = FakeAppAnalytics());
  tearDown(AnalyticsRuntime.reset);

  Future<void> pumpRow(WidgetTester tester, List<HistoryWall> walls) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: PickUpRow(walls: walls)),
    ),
  );

  testWidgets('shows the title and one tile per wall', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpRow(tester, <HistoryWall>[_viewed('a'), _viewed('b'), _viewed('c'), _viewed('d')]);

    expect(find.text('Pick up where you left off'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget.key is ValueKey<String> && '${widget.key}'.contains('pick-up-')),
      findsNWidgets(4),
    );
    expect(find.bySemanticsLabel('Open wallpaper 1 of 4'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('renders nothing when there are no walls', (tester) async {
    await pumpRow(tester, const <HistoryWall>[]);

    expect(find.text('Pick up where you left off'), findsNothing);
    expect(find.byType(PickUpRow), findsOneWidget);
  });

  test('pickUpWallsForSession drops cached walls when the owner changes without a store mutation', () async {
    final PrismUsersV2 previous = app_state.prismUser;
    addTearDown(() async {
      app_state.prismUser = previous;
      await getIt.reset();
    });
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(AppSessionTracker.sessionCountKey, 1);
    final RecentlyViewedStore viewed = RecentlyViewedStore(settings);
    final SyncedHistoryStore synced = SyncedHistoryStore(settings, FakeFirestoreClient());
    getIt
      ..registerSingleton<SettingsLocalDataSource>(settings)
      ..registerSingleton<RecentlyViewedStore>(viewed)
      ..registerSingleton<SyncedHistoryStore>(synced);

    final DateTime sessionStart = DateTime(2026, 10, 29, 10);
    app_state.prismUser = profileUser(id: 'first');
    for (int i = 0; i < 4; i++) {
      await viewed.record(
        HistoryWall.tryCreate(
          id: 'wall-$i',
          source: WallpaperSource.prism,
          thumbnailUrl: 'https://example.com/wall-$i-thumb.jpg',
          action: HistoryAction.view,
          at: sessionStart.subtract(Duration(hours: i + 1)),
        )!,
      );
    }

    expect(pickUpWallsForSession(now: sessionStart), hasLength(4));

    app_state.prismUser = profileUser(id: '', loggedIn: false);
    expect(pickUpWallsForSession(now: sessionStart), isEmpty);

    app_state.prismUser = profileUser(id: 'first');
    expect(pickUpWallsForSession(now: sessionStart), hasLength(4));
  });
}
