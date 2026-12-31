import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_requests/biz/wall_requests_cubit.dart';
import 'package:Prism/features/wall_requests/data/wall_requests_repository_impl.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/fake_user_block_repository.dart';

Map<String, Object?> _row(String id) => <String, Object?>{
  'id': id,
  'text': 'Neon tokyo street',
  'tags': <Object?>[],
  'voteCount': 3,
  'status': 'open',
  'createdAtMs': 1000,
  'requesterName': 'Ana',
  'requesterPhoto': '',
};

void main() {
  late FakeUserBlockRepository blocks;
  late List<Completer<Object?>> calls;
  late Directory dir;
  late DurableJsonStore store;
  late WallRequestsCubit cubit;
  late List<WallRequestsTabState> seen;

  void signIn(String id) => app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = id
    ..loggedIn = true;

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    blocks = FakeUserBlockRepository.pending();
    getIt.registerSingleton<UserBlockRepository>(blocks);
    signIn('viewer');
    dir = Directory.systemTemp.createTempSync('prism-requests-scope');
    store = DurableJsonStore('requests', directory: dir);
    calls = <Completer<Object?>>[];
    seen = <WallRequestsTabState>[];
    cubit = WallRequestsCubit(
      WallRequestsRepositoryImpl.withCaller((_, _) {
        calls.add(Completer<Object?>());
        return calls.last.future;
      }, store: store),
    );
    cubit.stream.listen((state) => seen.add(state.tab(WallRequestTab.top)));
  });

  tearDown(() async {
    await cubit.close();
    await getIt.reset();
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 40));
  void reply(int call, String id) => calls[call].complete(<Object?, Object?>{
    'requests': <Object?>[_row(id)],
  });
  List<String> shown() => switch (cubit.state.tab(WallRequestTab.top)) {
    WallRequestsTabLoaded(:final requests) => requests.map((request) => request.id).toList(),
    _ => <String>[],
  };

  for (final Set<String> known in <Set<String>>[
    <String>{},
    <String>{'someone'},
  ]) {
    test('a loading tab reloads when the block list becomes known as $known', () async {
      unawaited(cubit.load(WallRequestTab.top));
      await settle();
      expect(calls, hasLength(1));
      blocks.completeInitial(known);
      await settle();
      reply(0, 'old');
      await settle();
      expect(calls, hasLength(2));
      reply(1, 'new');
      await settle();
      expect(shown(), <String>['new']);
      expect(seen.whereType<WallRequestsTabFailed>(), isEmpty);
    });

    test('a loaded tab keeps its rows when the block list becomes known as $known', () async {
      unawaited(cubit.load(WallRequestTab.top));
      await settle();
      reply(0, 'r1');
      await settle();
      expect(shown(), <String>['r1']);
      blocks.completeInitial(known);
      await settle();
      expect(shown(), <String>['r1']);
      expect(seen.whereType<WallRequestsTabFailed>(), isEmpty);
    });
  }

  test('the saved copy paints as soon as the block list is known, while the call still runs', () async {
    await store.write('tab:viewer|top', <String, Object?>{
      'requests': <Object?>[_row('saved')],
    });
    unawaited(cubit.load(WallRequestTab.top));
    await settle();
    blocks.completeInitial(<String>{});
    await settle();
    expect(shown(), <String>['saved']);
  });

  test('loading the same block list again changes nothing', () async {
    blocks.completeInitial(<String>{'someone'});
    unawaited(cubit.load(WallRequestTab.top));
    await settle();
    blocks.completeInitial(<String>{'someone'});
    await settle();
    reply(0, 'r1');
    await settle();
    expect(shown(), <String>['r1']);
    blocks.completeInitial(<String>{'someone'});
    await settle();
    expect(shown(), <String>['r1']);
    expect(calls, hasLength(1));
    expect(seen.whereType<WallRequestsTabFailed>(), isEmpty);
  });

  test('a new block still clears a loaded tab, because a row does not say who asked', () async {
    blocks.completeInitial(<String>{});
    unawaited(cubit.load(WallRequestTab.top));
    await settle();
    reply(0, 'r1');
    await settle();
    blocks.completeInitial(<String>{'someone'});
    await settle();
    expect(cubit.state.tab(WallRequestTab.top), isA<WallRequestsTabFailed>());
  });

  test('another account reloads the tab and never keeps the rows of the first one', () async {
    blocks.completeInitial(<String>{});
    unawaited(cubit.load(WallRequestTab.top));
    await settle();
    reply(0, 'first');
    await settle();
    signIn('second');
    blocks.emitUnknown();
    await settle();
    expect(shown(), isEmpty);
    reply(1, 'second');
    await settle();
    expect(shown(), <String>['second']);
    expect(seen.whereType<WallRequestsTabFailed>(), isEmpty);
  });
}
