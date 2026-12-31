import 'dart:async';
import 'dart:typed_data';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/setups/biz/setups_list_cubit.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/fake_user_block_repository.dart';
import '../../support/profile_user_fixture.dart';
import 'setup_fixtures.dart';

void main() {
  late FakeFirestoreClient firestore;
  late FakeUserBlockRepository blocks;
  late List<(String, Map<String, Object?>)> calls;
  late Future<Object?> Function(String, Map<String, Object?>) answer;
  late SetupsRepository repository;

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    firestore = FakeFirestoreClient();
    blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
    calls = <(String, Map<String, Object?>)>[];
    answer = (_, _) async => null;
    repository = SetupsRepository.withCaller(firestore, blocks, (String name, Map<String, Object?> data) {
      calls.add((name, data));
      return answer(name, data);
    });
  });
  tearDown(AnalyticsRuntime.reset);

  List<FakeDocRow> rows(int from, int count, {String creator = 'maker'}) => <FakeDocRow>[
    for (int i = from; i < from + count; i++) (id: 's$i', data: setupDoc(creatorUid: creator)),
  ];

  test('a list asks for public setups with one facet, newest first', () async {
    firestore.onQuery = (_) => rows(0, 3);
    final SetupsPage page = await repository.list(
      facet: SetupFacet.style(SetupStyle.dark),
      platform: SetupPlatform.ios,
      sort: SetupSort.mostSaved,
    );
    final FirestoreQuerySpec spec = firestore.querySpecs.single;
    expect(spec.collection, 'homeSetups');
    expect(
      <Object?>[for (final FirestoreFilter f in spec.filters) (f.field, f.value)],
      <Object?>[('facets', 'ios/style:dark'), ('state', 'approved')],
    );
    expect(<String>[for (final FirestoreOrderBy o in spec.orderBy) o.field], <String>['saveCount', 'approvedAt']);
    expect(page.setups, hasLength(3));
    expect(page.cursor, isNull);
  });

  test('a setup by a blocked creator is hidden and the cursor still moves past it', () async {
    blocks.completeInitial(<String>{'bad'});
    firestore.onQuery = (_) => rows(0, 2, creator: 'bad');
    final SetupsPage page = await repository.list(limit: 2);
    expect(page.setups, isEmpty);
    expect(page.cursor, 's1');
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{'x': setupDoc(creatorUid: 'bad')};
    expect(await repository.byId('x'), isNull);
  });

  test('a search checks every word', () async {
    firestore.onQuery = (_) => <FakeDocRow>[(id: 'a', data: setupDoc()), (id: 'b', data: setupDoc(name: 'Night Bus'))];
    final List<HomeSetup> found = await repository.search('night harvest');
    expect(firestore.querySpecs.single.filters.first.value, 'word:harvest');
    expect(found.map((HomeSetup s) => s.id), <String>['a']);
    expect(await repository.search('  '), isEmpty);
  });

  test('saved setups keep their order and leave out what is gone or not public', () async {
    firestore.docs['homeSetups'] = <String, Map<String, dynamic>>{
      'a': setupDoc(),
      'b': setupDoc(state: 'pending'),
      'c': setupDoc(),
    };
    final List<HomeSetup> saved = await repository.byIds(<String>['c', 'gone', 'b', 'a']);
    expect(saved.map((HomeSetup s) => s.id), <String>['c', 'a']);
  });

  test('byId and byIds treat permission-denied on a held or rejected setup as missing', () async {
    final _DeniedDocFirestore denied = _DeniedDocFirestore();
    final SetupsRepository repo = SetupsRepository.withCaller(denied, blocks, answer);
    expect(await repo.byId('held'), isNull);
    expect(await repo.byIds(<String>['held']), isEmpty);
  });

  group('submit', () {
    SetupSubmission submission({Uint8List? home, bool removeLock = false, String? setupId}) => SetupSubmission(
      setupId: setupId,
      platform: SetupPlatform.android,
      name: ' Night Harvest ',
      note: '',
      styles: const <SetupStyle>[SetupStyle.dark],
      wallpaper: const PrismSetupWallpaper(wallId: 'WALL1', title: 'typed by the app'),
      launcher: 'Nova Launcher',
      icons: null,
      widgets: const <SetupPart>[SetupPart('KWGT')],
      home: home,
      removeLock: removeLock,
    );

    test('sends names only: no title, link or count', () async {
      await repository.submit(submission(home: Uint8List.fromList(<int>[1, 2, 3])));
      expect(calls.single.$1, 'submitHomeSetup');
      expect(calls.single.$2, <String, Object?>{
        'platform': 'android',
        'name': 'Night Harvest',
        'note': '',
        'styles': <String>['dark'],
        'wallpaper': <String, Object?>{'kind': 'prism', 'wallId': 'WALL1'},
        'launcher': 'Nova Launcher',
        'icons': null,
        'widgets': <Map<String, Object?>>[
          <String, Object?>{'name': 'KWGT', 'builtIn': false},
        ],
        'homeBase64': 'AQID',
      });
    });

    test('a fix without a new picture keeps the old one, and can drop the lock screen', () async {
      await repository.submit(submission(setupId: 's1'));
      expect(calls.single.$2.containsKey('homeBase64'), isFalse);
      expect(calls.single.$2.containsKey('lockBase64'), isFalse);
      await repository.submit(submission(setupId: 's1', removeLock: true));
      expect(calls.last.$2.containsKey('lockBase64'), isTrue);
      expect(calls.last.$2['lockBase64'], isNull);
    });

    test('each refusal has its own message', () async {
      final Map<(String, String), SetupSubmitFailure> cases = <(String, String), SetupSubmitFailure>{
        ('invalid-argument', 'setup-image-not-phone'): SetupSubmitFailure.notPhoneShot,
        ('invalid-argument', 'text-rejected'): SetupSubmitFailure.textRejected,
        ('resource-exhausted', 'setup-too-many-waiting'): SetupSubmitFailure.tooManyWaiting,
        ('resource-exhausted', 'Daily upload limit reached.'): SetupSubmitFailure.dailyLimit,
        ('not-found', 'setup-wallpaper-missing'): SetupSubmitFailure.wallGone,
        ('internal', 'INTERNAL'): SetupSubmitFailure.failed,
      };
      for (final MapEntry<(String, String), SetupSubmitFailure> entry in cases.entries) {
        answer = (_, _) => throw cf.FirebaseFunctionsException(code: entry.key.$1, message: entry.key.$2);
        await expectLater(
          repository.submit(submission()),
          throwsA(isA<SetupSubmitException>().having((SetupSubmitException e) => e.failure, 'failure', entry.value)),
        );
      }
    });
  });

  group('SetupsListCubit', () {
    test('a late answer for an old filter is dropped', () async {
      final Completer<void> slow = Completer<void>();
      final _SlowFirestore client = _SlowFirestore(slow.future);
      final SetupsListCubit cubit = SetupsListCubit(SetupsRepository.withCaller(client, blocks, answer));
      final Future<void> first = cubit.load();
      await cubit.setPlatform(SetupPlatform.ios);
      expect(cubit.state.setups?.single.id, 'platform:ios');
      slow.complete();
      await first;
      expect(cubit.state.setups?.single.id, 'platform:ios');
      await cubit.close();
    });

    test('the next page is added once, without repeats', () async {
      firestore.onQuery = (FirestoreQuerySpec spec) =>
          spec.startAfterDocId == null ? rows(0, SetupsRepository.pageSize) : rows(SetupsRepository.pageSize - 1, 3);
      final SetupsListCubit cubit = SetupsListCubit(repository);
      await cubit.load();
      await Future.wait(<Future<void>>[cubit.loadMore(), cubit.loadMore()]);
      expect(firestore.querySpecs, hasLength(2));
      expect(firestore.querySpecs.last.startAfterDocId, 's${SetupsRepository.pageSize - 1}');
      expect(cubit.state.setups, hasLength(SetupsRepository.pageSize + 2));
      expect(cubit.state.hasMore, isFalse);
      await cubit.close();
    });

    test('a page of hidden setups moves on to the next one', () async {
      blocks.completeInitial(<String>{'bad'});
      firestore.onQuery = (FirestoreQuerySpec spec) =>
          spec.startAfterDocId == null ? rows(0, SetupsRepository.pageSize, creator: 'bad') : rows(50, 1);
      final SetupsListCubit cubit = SetupsListCubit(repository);
      await cubit.load();
      expect(cubit.state.setups?.single.id, 's50');
      await cubit.close();
    });

    test('the first load reads past any number of hidden pages', () async {
      blocks.completeInitial(<String>{'bad'});
      int page = 0;
      firestore.onQuery = (_) =>
          ++page <= 5 ? rows(page * 100, SetupsRepository.pageSize, creator: 'bad') : rows(900, 1);
      final SetupsListCubit cubit = SetupsListCubit(repository);
      await cubit.load();
      expect(cubit.state.setups?.single.id, 's900');
      await cubit.close();
    });

    test('an error shows only when there is nothing to show', () async {
      firestore.queryError = StateError('offline');
      final SetupsListCubit cubit = SetupsListCubit(repository);
      await cubit.load();
      expect((cubit.state.setups, cubit.state.failed), (null, true));
      firestore
        ..queryError = null
        ..onQuery = (_) => rows(0, SetupsRepository.pageSize);
      await cubit.load();
      expect(cubit.state.hasMore, isTrue);
      firestore.queryError = StateError('offline');
      await cubit.refresh();
      expect(cubit.state.setups, hasLength(SetupsRepository.pageSize));
      expect(cubit.state.hasMore, isTrue, reason: 'a failed refresh must not break paging');
      await cubit.close();
    });

    test('switching filter mid-skip does not query the new filter with an old cursor', () async {
      blocks.completeInitial(<String>{'bad'});
      final Completer<void> gate = Completer<void>();
      final _PausedSkipFirestore client = _PausedSkipFirestore(gate.future);
      final SetupsListCubit cubit = SetupsListCubit(
        SetupsRepository.withCaller(client, blocks, answer),
        platform: SetupPlatform.android,
      );
      final Future<void> first = cubit.load();
      await client.firstReturned.future;
      await cubit.setPlatform(SetupPlatform.ios);
      gate.complete();
      await first;
      expect(
        client.specs.where(
          (FirestoreQuerySpec s) => s.filters.first.value == 'platform:ios' && s.startAfterDocId != null,
        ),
        isEmpty,
      );
      await cubit.close();
    });
  });

  group('SavedSetupsStore', () {
    late SavedSetupsStore store;

    setUp(() {
      app_state.prismUser = profileUser();
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'old', data: <String, dynamic>{})];
      store = SavedSetupsStore(repository);
    });
    tearDown(() => app_state.prismUser = profileUser(id: '', loggedIn: false));

    test('a heart changes at once and goes back when the server refuses', () async {
      await store.ensureLoaded();
      expect(store.value, <String>['old']);
      final Completer<Object?> call = Completer<Object?>();
      answer = (_, _) => call.future;
      final Future<bool> saving = store.setSaved('new', saved: true, surface: 'test');
      expect(store.value, <String>['new', 'old']);
      call.completeError(StateError('offline'));
      expect(await saving, isFalse);
      expect(store.value, <String>['old']);
    });

    test('a heart that the server did not take off goes back to its place', () async {
      firestore.onQuery = (_) => <FakeDocRow>[
        for (final String id in <String>['a', 'b', 'c']) (id: id, data: <String, dynamic>{}),
      ];
      await store.ensureLoaded();
      answer = (_, _) async => throw StateError('offline');
      expect(await store.setSaved('b', saved: false, surface: 'test'), isFalse);
      expect(store.value, <String>['a', 'b', 'c']);
    });

    for (final bool loadFirst in <bool>[true, false]) {
      test('a refused save keeps what the server listed, ${loadFirst ? 'list' : 'refusal'} first', () async {
        final Completer<List<FakeDocRow>> list = Completer<List<FakeDocRow>>();
        final Completer<Object?> call = Completer<Object?>();
        final SavedSetupsStore gated = SavedSetupsStore(
          SetupsRepository.withCaller(_GatedQueryFirestore(list.future), blocks, (_, _) => call.future),
        );
        final Future<void> loading = gated.ensureLoaded();
        final Future<bool> saving = gated.setSaved('other-phone', saved: true, surface: 'test');
        Future<void> load() {
          list.complete(<FakeDocRow>[(id: 'other-phone', data: <String, dynamic>{})]);
          return loading;
        }

        if (loadFirst) await load();
        call.completeError(StateError('offline'));
        expect(await saving, isFalse);
        if (!loadFirst) await load();
        expect(gated.value, <String>['other-phone']);
      });
    }

    test('quick taps end in the last choice', () async {
      await store.ensureLoaded();
      final Completer<Object?> call = Completer<Object?>();
      answer = (_, _) => call.future;
      final Future<bool> saving = store.setSaved('new', saved: true, surface: 'test');
      await store.setSaved('new', saved: false, surface: 'test');
      call.complete(null);
      expect(await saving, isTrue);
      expect(calls.map(((String, Map<String, Object?>) c) => c.$2['saved']), <bool>[true, false]);
      expect(store.value, <String>['old']);
    });

    test('another account does not see the list', () async {
      await store.ensureLoaded();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await store.ensureLoaded();
      expect(store.value, isEmpty);
    });

    test('switching accounts clears in-flight taps and never leaks them to the new account', () async {
      await store.ensureLoaded();
      final Completer<Object?> inflight = Completer<Object?>();
      answer = (_, _) => inflight.future;
      final Future<bool> saving = store.setSaved('from-user-1', saved: true, surface: 'test');

      app_state.prismUser = profileUser(id: 'user-2');
      firestore.onQuery = (_) => <FakeDocRow>[(id: 'user-2-save', data: <String, dynamic>{})];
      await store.ensureLoaded();
      expect(store.value, <String>['user-2-save']);

      inflight.complete(null);
      await saving;
      expect(store.value, <String>['user-2-save']);
    });

    test('signing out clears saves even if the initial load never finished', () async {
      final Completer<Object?> inflight = Completer<Object?>();
      answer = (_, _) => inflight.future;
      final Future<bool> saving = store.setSaved('unsynced', saved: true, surface: 'test');
      expect(store.value, <String>['unsynced']);

      app_state.prismUser = profileUser(id: '', loggedIn: false);
      await store.ensureLoaded();
      expect(store.value, isEmpty);

      inflight.complete(null);
      await saving;
      expect(store.value, isEmpty);
    });

    test('a tap that completes while the initial load is still in flight is not lost', () async {
      final Completer<List<FakeDocRow>> loadGate = Completer<List<FakeDocRow>>();
      final _GatedQueryFirestore gated = _GatedQueryFirestore(loadGate.future);
      final SavedSetupsStore gatedStore = SavedSetupsStore(SetupsRepository.withCaller(gated, blocks, answer));

      final Future<void> loading = gatedStore.ensureLoaded();
      expect(await gatedStore.setSaved('new', saved: true, surface: 'test'), isTrue);
      expect(gatedStore.value, <String>['new']);

      loadGate.complete(<FakeDocRow>[(id: 'old', data: <String, dynamic>{})]);
      await loading;
      expect(gatedStore.value, <String>['new', 'old']);
    });
  });
}

class _GatedQueryFirestore extends FakeFirestoreClient {
  _GatedQueryFirestore(this._rows);

  final Future<List<FakeDocRow>> _rows;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async =>
      <T>[for (final FakeDocRow row in await _rows) map(row.data, row.id)];
}

class _DeniedDocFirestore extends FakeFirestoreClient {
  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) async => throw FirestoreError(code: 'permission-denied', message: 'denied');
}

class _PausedSkipFirestore extends FakeFirestoreClient {
  _PausedSkipFirestore(this._gate);

  final Future<void> _gate;
  final Completer<void> firstReturned = Completer<void>();
  final List<FirestoreQuerySpec> specs = <FirestoreQuerySpec>[];

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    specs.add(spec);
    if (specs.length == 1) {
      firstReturned.complete();
      await _gate;
      return <T>[for (int i = 0; i < SetupsRepository.pageSize; i++) map(setupDoc(creatorUid: 'bad'), 'bad$i')];
    }
    return <T>[map(setupDoc(), 'ok')];
  }
}

/// The first query waits for [_gate]. Each answer is one setup named after the filter.
class _SlowFirestore extends FakeFirestoreClient {
  _SlowFirestore(this._gate);

  final Future<void> _gate;
  bool _first = true;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    if (_first) {
      _first = false;
      await _gate;
    }
    return <T>[map(setupDoc(), '${spec.filters.first.value}')];
  }
}
