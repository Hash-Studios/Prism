import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/quests/biz/bloc/quests_bloc.j.dart';
import 'package:Prism/features/quests/data/repositories/quests_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import 'fake_quests_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('started syncs and follows the quest and award streams', () async {
    final FakeQuestsRepository repo = FakeQuestsRepository(quests: questState());
    final QuestsBloc bloc = QuestsBloc(repo)..add(const QuestsEvent.started());
    await pumpEventQueue();

    expect(repo.refreshes, 1);
    expect(bloc.state.quests?.items, hasLength(3));

    final QuestState done = questState(
      items: <QuestItem>[for (final QuestItem q in questState().items) questItem(q.id, q.event, claimed: true)],
    );
    repo.quests.value = done;
    repo.awards.value = const <QuestAward>[QuestAward(id: 'set_wall', coins: 2, xp: 25)];
    await pumpEventQueue();

    expect(bloc.state.quests?.items.every((QuestItem q) => q.claimed), isTrue);
    expect(bloc.state.awards.single.id, 'set_wall');
    await bloc.close();
  });

  test('awardsShown consumes the awards', () async {
    final FakeQuestsRepository repo = FakeQuestsRepository(quests: questState());
    final QuestsBloc bloc = QuestsBloc(repo)..add(const QuestsEvent.started());
    repo.awards.value = const <QuestAward>[QuestAward(id: 'fav_3', coins: 2, xp: 25)];
    await pumpEventQueue();
    bloc.add(const QuestsEvent.awardsShown());
    await pumpEventQueue();

    expect(repo.consumed, 1);
    expect(bloc.state.awards, isEmpty);
    await bloc.close();
  });

  test('quests from an earlier UTC day are hidden until the server sends today', () async {
    final FakeQuestsRepository repo = FakeQuestsRepository(quests: questState(dayKey: '2020-01-01'));
    final QuestsBloc bloc = QuestsBloc(repo)..add(const QuestsEvent.started());
    await pumpEventQueue();
    expect(bloc.state.quests, isNull);

    repo.quests.value = questState();
    await pumpEventQueue();
    expect(bloc.state.quests, isNotNull);
    await bloc.close();
  });

  test('refreshed syncs again and drops the quests once the day has turned', () async {
    final FakeQuestsRepository repo = FakeQuestsRepository(quests: questState());
    final QuestsBloc bloc = QuestsBloc(repo)..add(const QuestsEvent.started());
    await pumpEventQueue();
    expect(bloc.state.quests, isNotNull);

    bloc.clock = () => DateTime.now().add(const Duration(days: 1));
    bloc.add(const QuestsEvent.refreshed());
    await pumpEventQueue();

    expect(repo.refreshes, 2);
    expect(bloc.state.quests, isNull);
    await bloc.close();
  });

  test('refresh returning false tracks QuestActionEvent(refresh_failed)', () async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);

    final FakeQuestsRepository repo = FakeQuestsRepository(quests: questState())..refreshOk = false;
    final QuestsBloc bloc = QuestsBloc(repo)..add(const QuestsEvent.started());
    await pumpEventQueue();
    bloc.add(const QuestsEvent.refreshed());
    await pumpEventQueue();

    final List<QuestActionEvent> failed = analytics.events
        .whereType<QuestActionEvent>()
        .where((QuestActionEvent e) => e.action == 'refresh_failed')
        .toList();
    expect(failed, hasLength(2));
    await bloc.close();
  });

  test('two QuestsBloc instances do not duplicate quest_progressed and report wireValue + scope', () async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final CoinsTestBackend backend = CoinsTestBackend();
    await backend.install();
    CoinsService.instance.resetSession();
    addTearDown(() async {
      CoinsService.instance.resetSession();
      AnalyticsRuntime.reset();
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    final String today = economyDayKey(DateTime.now());
    Map<String, Object?> payload({
      required int rev,
      required int setWall,
      required int fav3,
      required int bonusAd,
      required int weekly,
    }) => <String, Object?>{
      'success': true,
      'rev': rev,
      'quests': <String, Object?>{
        'dayKey': today,
        'weekKey': '2026-W42',
        'items': <Map<String, Object?>>[
          <String, Object?>{'id': 'set_wall', 'event': 'set_wallpaper', 'target': 1, 'progress': setWall},
          <String, Object?>{'id': 'fav_3', 'event': 'favourite', 'target': 3, 'progress': fav3},
          <String, Object?>{'id': 'wotd_view', 'event': 'view_wotd', 'target': 1, 'progress': 0},
        ],
        'bonus': <String, Object?>{'id': 'watch_ad', 'event': 'watch_ad', 'target': 1, 'progress': bonusAd},
        'weekly': <String, Object?>{'id': 'weekly_set_5', 'event': 'set_wallpaper', 'target': 5, 'progress': weekly},
      },
    };

    Map<String, Object?> reply = payload(rev: 1, setWall: 0, fav3: 1, bonusAd: 0, weekly: 2);
    backend.onCall = (_, _) async => reply;

    final QuestsRepositoryImpl repo = QuestsRepositoryImpl();
    final QuestsBloc blocA = QuestsBloc(repo)..add(const QuestsEvent.started());
    final QuestsBloc blocB = QuestsBloc(repo)..add(const QuestsEvent.started());
    await Future.wait(<Future<QuestsState>>[
      blocA.stream.firstWhere((QuestsState s) => s.quests != null),
      blocB.stream.firstWhere((QuestsState s) => s.quests != null),
    ]);
    await pumpEventQueue();
    expect(analytics.events.whereType<QuestProgressedEvent>(), isEmpty);

    reply = payload(rev: 2, setWall: 1, fav3: 2, bonusAd: 1, weekly: 3);
    await CoinsService.instance.progressQuest(null);
    await pumpEventQueue();

    expect(blocA.state.quests?.items.first.progress, 1);
    expect(blocB.state.quests?.items.first.progress, 1);

    final List<QuestProgressedEvent> progressed = analytics.events.whereType<QuestProgressedEvent>().toList();
    expect(progressed.map((QuestProgressedEvent e) => e.questId), <String>[
      'set_wall',
      'fav_3',
      'watch_ad',
      'weekly_set_5',
    ]);
    expect(progressed.map((QuestProgressedEvent e) => e.event), <String>[
      'set_wallpaper',
      'favourite',
      'watch_ad',
      'set_wallpaper',
    ]);
    expect(progressed.map((QuestProgressedEvent e) => e.scope), <String?>['daily', 'daily', 'bonus', 'weekly']);
    expect(progressed.map((QuestProgressedEvent e) => e.progress), <int>[1, 2, 1, 3]);

    await blocA.close();
    await blocB.close();
  });
}
