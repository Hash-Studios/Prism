// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/domain/repositories/drops_repository.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/following_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/popular_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/personalized_feed/domain/usecases/personalized_feed_usecases.dart';
import 'package:Prism/features/prism_feed/biz/bloc/paged_feed_bloc.j.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_app_analytics.dart';
import '../../../../support/fake_user_block_repository.dart';
import '../../../drops/drop_fixtures.dart';

class _MockFetchPersonalizedFeedUseCase extends Mock implements FetchPersonalizedFeedUseCase {}

class _MockPersonalizedFeedRepository extends Mock implements PersonalizedFeedRepository {}

class _MockDropsRepository extends Mock implements DropsRepository {}

class _OfflineConnectivity implements ConnectivityService {
  @override
  Future<bool> hasConnection() async => false;

  @override
  Stream<bool> get onConnectionChange => const Stream<bool>.empty();
}

class _GatedConnectivity extends _OfflineConnectivity {
  final Completer<void> started = Completer<void>();
  final Completer<bool> answer = Completer<bool>();

  @override
  Future<bool> hasConnection() {
    started.complete();
    return answer.future;
  }
}

FeedItemEntity _prismItem(String id, {required String authorUid, String? fullUrl, String? variantGroupId}) {
  return FeedItemEntity.prism(
    id: id,
    wallpaper: PrismWallpaper(
      core: WallpaperCore(
        id: id,
        source: WallpaperSource.prism,
        fullUrl: fullUrl ?? 'https://example.com/$id.jpg',
        thumbnailUrl: 'https://example.com/$id-thumb.jpg',
        authorUid: authorUid,
      ),
      variantGroupId: variantGroupId,
    ),
  );
}

FakeUserBlockRepository _knownEmptyBlocks() => FakeUserBlockRepository.pending()..completeInitial(<String>{});

FeedItemEntity _wallhavenItem(String id) => FeedItemEntity.wallhaven(
  id: id,
  wallpaper: WallhavenWallpaper(
    core: WallpaperCore(
      id: id,
      source: WallpaperSource.wallhaven,
      fullUrl: 'https://example.com/$id.jpg',
      thumbnailUrl: 'https://example.com/$id-thumb.jpg',
    ),
  ),
);

void main() {
  setUpAll(() {
    registerFallbackValue(_prismItem('fallback', authorUid: 'f@example.com'));
    registerFallbackValue(
      const FetchPersonalizedFeedRequest(
        page: 1,
        refresh: true,
        seenKeys: <String>[],
        existingItems: <FeedItemEntity>[],
      ),
    );
  });

  late _MockFetchPersonalizedFeedUseCase fetchUseCase;
  late _MockPersonalizedFeedRepository repository;
  late _MockDropsRepository dropsRepository;

  setUp(() {
    AnalyticsRuntime.reset();
    fetchUseCase = _MockFetchPersonalizedFeedUseCase();
    repository = _MockPersonalizedFeedRepository();
    dropsRepository = _MockDropsRepository();
    when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(null));
    EconomyConfig.current = EconomyConfig.defaults;
    when(() => repository.lessLikeThis(any())).thenAnswer((_) async {});
    when(() => repository.undoLessLikeThis(any())).thenAnswer((_) async {});
    when(() => repository.readCached()).thenAnswer((_) async => null);
    when(() => repository.recordShown(any())).thenAnswer((_) async {});
  });

  tearDown(() {
    AnalyticsRuntime.reset();
    EconomyConfig.current = EconomyConfig.defaults;
  });

  test('blocking a creator removes their items from the emitted state without a refetch', () async {
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[
            _prismItem('1', authorUid: 'blocked-uid'),
            _prismItem('2', authorUid: 'kept-uid'),
          ],
          hasMore: false,
        ),
      ),
    );
    final blockRepo = _knownEmptyBlocks();
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blockRepo, dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.items.map((e) => e.id), <String>['1', '2']);

    blockRepo.completeInitial(<String>{});
    await Future<void>.delayed(Duration.zero);
    blockRepo.completeInitial(<String>{'blocked-uid'});
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items.map((e) => e.id), <String>['2']);
    verify(() => fetchUseCase(any())).called(1);
  });

  test('an unknown block list hides creator walls, and recovery reloads the feed', () async {
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[
            _prismItem('1', authorUid: 'blocked-uid'),
            _prismItem('2', authorUid: 'kept-uid'),
          ],
          hasMore: false,
        ),
      ),
    );
    final blockRepo = _knownEmptyBlocks();
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blockRepo, dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.items.map((e) => e.id), <String>['1', '2']);

    blockRepo.emitUnknown();
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items, isEmpty);

    blockRepo.completeInitial(<String>{'blocked-uid'});
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(bloc.state.items.map((e) => e.id), <String>['2']);
    verify(() => fetchUseCase(any())).called(2);
  });

  test('a block list that becomes known during a request gets one bounded recovery fetch', () async {
    final Completer<Result<PersonalizedFeedPage>> pending = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) => pending.future);
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending();
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blocks, dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    blocks.completeInitial(<String>{});
    await Future<void>.delayed(Duration.zero);
    pending.complete(
      Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('restored', authorUid: 'creator')], hasMore: false),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(bloc.state.items.map((item) => item.id), <String>['restored']);
    verify(() => fetchUseCase(any())).called(2);
  });

  test('recovery refetches a mixed feed when the in-flight page contains only external walls', () async {
    final Completer<Result<PersonalizedFeedPage>> pending = Completer<Result<PersonalizedFeedPage>>();
    int calls = 0;
    when(() => fetchUseCase(any())).thenAnswer((_) {
      calls++;
      if (calls == 1) return pending.future;
      return Future.value(
        Result.success(
          PersonalizedFeedPage(
            items: <FeedItemEntity>[_prismItem('creator-wall', authorUid: 'creator')],
            hasMore: false,
          ),
        ),
      );
    });
    final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending();
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blocks, dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    blocks.emitUnknown();
    blocks.timeOutInitialLoad();
    await Future<void>.delayed(Duration.zero);
    blocks.completeInitial(<String>{});
    await Future<void>.delayed(Duration.zero);
    pending.complete(
      Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[_wallhavenItem('external')], hasMore: false)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(bloc.state.items.map((item) => item.id), <String>['creator-wall']);
    expect(calls, 2);
  });

  test('less like this removes the item and reports it to the repository', () async {
    final FeedItemEntity item1 = _prismItem('1', authorUid: 'a-uid');
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[
            item1,
            _prismItem('2', authorUid: 'b-uid'),
          ],
          hasMore: false,
        ),
      ),
    );
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.items.map((e) => e.id), <String>['1', '2']);

    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(item1));
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items.map((e) => e.id), <String>['2']);
    verify(() => repository.lessLikeThis(item1)).called(1);
  });

  test('a wall hidden while page one loads stays out of that page, also when its save already ended', () async {
    final FeedItemEntity hidden = _prismItem('1', authorUid: 'a-uid');
    final FeedItemEntity undone = _prismItem('2', authorUid: 'b-uid');
    final Result<PersonalizedFeedPage> page = Result.success(
      PersonalizedFeedPage(items: <FeedItemEntity>[hidden, undone], hasMore: false),
    );
    final Completer<Result<PersonalizedFeedPage>> loading = Completer<Result<PersonalizedFeedPage>>();
    var calls = 0;
    when(() => fetchUseCase(any())).thenAnswer((_) => ++calls == 2 ? loading.future : Future.value(page));
    when(() => repository.lessLikeThis(any())).thenThrow(StateError('save failed'));
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);
    bloc.add(const PersonalizedFeedEvent.started());
    await pumpEventQueue();

    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await pumpEventQueue();
    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(hidden));
    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(undone));
    bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(undone, index: 0));
    await pumpEventQueue();
    loading.complete(page);
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['2']);

    // The save failed, so the next load may show the wall again.
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['1', '2']);
  });

  for (final bool undo in <bool>[false, true]) {
    test('a wall hidden while the next page loads ${undo ? 'returns after an undo' : 'stays out of it'}', () async {
      final FeedItemEntity first = _prismItem('1', authorUid: 'a-uid');
      final FeedItemEntity hidden = _prismItem('2', authorUid: 'b-uid');
      final Completer<Result<PersonalizedFeedPage>> next = Completer<Result<PersonalizedFeedPage>>();
      when(() => fetchUseCase(any())).thenAnswer((call) {
        final request = call.positionalArguments.single as FetchPersonalizedFeedRequest;
        if (request.page == 2) return next.future;
        return Future.value(Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[first], hasMore: true)));
      });
      when(() => repository.undoLessLikeThis(any())).thenAnswer((_) async {});
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await pumpEventQueue();

      bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
      bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(hidden));
      if (undo) bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(hidden, index: 1));
      await pumpEventQueue();
      next.complete(Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[hidden], hasMore: false)));
      await pumpEventQueue();

      expect(bloc.state.page, 2);
      expect(bloc.state.items.map((item) => item.id), <String>['1', if (undo) '2']);
    });
  }

  test('hide, undo, hide again: the end of the first save does not end the second hide', () async {
    final FeedItemEntity hidden = _prismItem('1', authorUid: 'a-uid');
    final FeedItemEntity other = _prismItem('2', authorUid: 'b-uid');
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[hidden, other], hasMore: false)),
    );
    final List<Completer<void>> saves = <Completer<void>>[Completer<void>(), Completer<void>()];
    var hides = 0;
    when(() => repository.lessLikeThis(any())).thenAnswer((_) => saves[hides++].future);
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);
    bloc.add(const PersonalizedFeedEvent.started());
    await pumpEventQueue();

    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(hidden));
    bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(hidden, index: 0));
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['1', '2']);
    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(hidden));
    saves.first.complete();
    await pumpEventQueue();
    expect(hides, 2);

    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['2']);
    saves.last.complete();
  });

  test('a saved wall whose hide is still being saved is neither shown nor kept on screen', () async {
    final FeedItemEntity hidden = _prismItem('1', authorUid: 'a-uid');
    final FeedItemEntity saved = _prismItem('2', authorUid: 'b-uid');
    final FeedItemEntity fresh = _prismItem('3', authorUid: 'c-uid');
    final Completer<void> saving = Completer<void>();
    when(() => repository.readCached()).thenAnswer(
      (_) async =>
          PersonalizedFeedPage(items: <FeedItemEntity>[hidden, saved], hasMore: true, fromCache: true, isStale: true),
    );
    when(() => repository.lessLikeThis(any())).thenAnswer((_) => saving.future);
    final Completer<Result<PersonalizedFeedPage>> loading = Completer<Result<PersonalizedFeedPage>>();
    when(() => fetchUseCase(any())).thenAnswer((_) => loading.future);
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository)
      ..onScreenKeys = () => <String>{hidden.canonicalKey, saved.canonicalKey};
    addTearDown(bloc.close);

    bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(hidden));
    bloc.add(const PersonalizedFeedEvent.started());
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['2']);

    loading.complete(Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[hidden, fresh], hasMore: false)));
    await pumpEventQueue();
    expect(bloc.state.items.map((item) => item.id), <String>['2', '3']);
    saving.complete();
  });

  for (final bool emptyUrl in <bool>[false, true]) {
    test('less like this uses canonical identity with ${emptyUrl ? 'empty' : 'normalized'} URLs', () async {
      final item = _prismItem('1', authorUid: 'a-uid', fullUrl: emptyUrl ? '' : 'https://example.com/1.jpg');
      final selected = _prismItem('1', authorUid: 'a-uid', fullUrl: emptyUrl ? '' : ' HTTPS://EXAMPLE.COM/1.JPG ');
      final kept = _prismItem('2', authorUid: 'b-uid', fullUrl: emptyUrl ? '' : null);
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => Result.success(PersonalizedFeedPage(items: <FeedItemEntity>[item, kept], hasMore: false)),
      );
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.items.map((item) => item.id), <String>['1', '2']);
      bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(selected));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((item) => item.id), <String>['2']);
    });
  }

  test('late initial response cannot replace a newer preference refresh', () async {
    final Completer<Result<PersonalizedFeedPage>> initial = Completer<Result<PersonalizedFeedPage>>();
    final Completer<Result<PersonalizedFeedPage>> refreshed = Completer<Result<PersonalizedFeedPage>>();
    var calls = 0;
    when(() => fetchUseCase(any())).thenAnswer((_) => ++calls == 1 ? initial.future : refreshed.future);
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await Future<void>.delayed(Duration.zero);

    refreshed.complete(
      Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('new', authorUid: 'new@example.com')], hasMore: false),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    initial.complete(
      Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('old', authorUid: 'old@example.com')], hasMore: false),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items.map((item) => item.id), <String>['new']);
  });

  test('late load-more response cannot append items from before a refresh', () async {
    final Completer<Result<PersonalizedFeedPage>> loadMore = Completer<Result<PersonalizedFeedPage>>();
    var calls = 0;
    when(() => fetchUseCase(any())).thenAnswer((_) {
      calls += 1;
      if (calls == 2) return loadMore.future;
      final String id = calls == 1 ? 'initial' : 'fresh';
      return Future<Result<PersonalizedFeedPage>>.value(
        Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem(id, authorUid: '$id@example.com')], hasMore: true),
        ),
      );
    });
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    loadMore.complete(
      Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[_prismItem('stale', authorUid: 'stale@example.com')],
          hasMore: true,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items.map((item) => item.id), <String>['fresh']);
    expect(bloc.state.page, 1);
  });

  test('the first load and a refresh report their own source context', () async {
    final analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('1', authorUid: 'kept-uid')], hasMore: false),
      ),
    );
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PersonalizedFeedEvent.refreshRequested());
    await Future<void>.delayed(Duration.zero);

    expect(analytics.events.whereType<SurfaceContentLoadedEvent>().map((event) => event.sourceContext), <String>[
      'personalized_feed_initial',
      'personalized_feed_refresh',
    ]);
  });

  test('fetching more advances the page and keeps one copy of a repeated wallpaper', () async {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    when(() => fetchUseCase(any())).thenAnswer((invocation) async {
      final request = invocation.positionalArguments.single as FetchPersonalizedFeedRequest;
      final ids = request.page == 1 ? <String>['1', '2'] : <String>['2', '3'];
      return Result.success(
        PersonalizedFeedPage(
          items: <FeedItemEntity>[for (final id in ids) _prismItem(id, authorUid: 'kept-uid')],
          hasMore: request.page == 1,
          usedKeys: ids,
        ),
      );
    });
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);

    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);
    bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.page, 2);
    expect(bloc.state.items.map((e) => e.id), <String>['1', '2', '3']);
    expect(bloc.state.hasMore, isFalse);
  });

  test('a failed page two keeps hasMore so the user can retry', () async {
    int calls = 0;
    when(() => fetchUseCase(any())).thenAnswer(
      (_) async => ++calls == 1
          ? Result.success(
              PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('1', authorUid: 'a@x.com')], hasMore: true),
            )
          : Result.error(const NetworkFailure('offline')),
    );
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);
    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);

    bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.hasMore, isTrue);
    expect(bloc.state.actionStatus, ActionStatus.failure);
    expect(bloc.state.items.map((e) => e.id), <String>['1']);
    expect(bloc.state.page, 1);
  });

  group('instant home', () {
    PersonalizedFeedPage cachedPage({bool isStale = false}) => PersonalizedFeedPage(
      items: <FeedItemEntity>[_prismItem('cached', authorUid: 'c@x.com')],
      hasMore: true,
      usedKeys: const <String>['cached'],
      isStale: isStale,
    );

    test('paints a fresh cached page immediately and skips the unconditional network load', () async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      when(() => repository.readCached()).thenAnswer((_) async => cachedPage());
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['cached']);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.isRefreshing, isFalse);
      verifyNever(() => fetchUseCase(any()));
      expect(
        analytics.events.whereType<SurfaceContentLoadedEvent>().single.sourceContext,
        'personalized_feed_initial_cache_hit',
      );
    });

    test('skips network load on stale cache when known offline', () async {
      getIt.registerSingleton<ConnectivityService>(_OfflineConnectivity());
      addTearDown(() async {
        if (getIt.isRegistered<ConnectivityService>()) {
          await getIt.unregister<ConnectivityService>();
        }
      });
      when(() => repository.readCached()).thenAnswer((_) async => cachedPage(isStale: true));
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['cached']);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.isRefreshing, isFalse);
      verifyNever(() => fetchUseCase(any()));
    });

    test('FollowingFeedBloc and PopularFeedBloc paint fresh disk SWR snapshots without network fetch', () async {
      final FeedItemEntity followedItem = _prismItem('followed-1', authorUid: 'a@x.com');
      final FeedItemEntity popularItem = _prismItem('popular-1', authorUid: 'b@x.com');
      when(() => repository.readCachedFollowing()).thenAnswer(
        (_) async => PersonalizedFeedPage(items: <FeedItemEntity>[followedItem], hasMore: true, fromCache: true),
      );
      when(() => repository.readCachedPopular()).thenAnswer(
        (_) async => PersonalizedFeedPage(items: <FeedItemEntity>[popularItem], hasMore: false, fromCache: true),
      );

      final FollowingFeedBloc followingBloc = FollowingFeedBloc(repository);
      final PopularFeedBloc popularBloc = PopularFeedBloc(repository);
      addTearDown(() async {
        await followingBloc.close();
        await popularBloc.close();
      });

      followingBloc.add(const PagedFeedEvent.started());
      popularBloc.add(const PagedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(followingBloc.state.status, LoadStatus.success);
      expect(followingBloc.state.items.map((e) => e.id), <String>['followed-1']);
      verifyNever(() => repository.fetchFollowing(page: any(named: 'page')));

      expect(popularBloc.state.status, LoadStatus.success);
      expect(popularBloc.state.items.map((e) => e.id), <String>['popular-1']);
      verifyNever(() => repository.fetchPopular());
    });

    test('paints a stale cached page first, then replaces it with the fresh page', () async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      when(() => repository.readCached()).thenAnswer((_) async => cachedPage(isStale: true));
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      final List<PersonalizedFeedState> states = <PersonalizedFeedState>[];
      final sub = bloc.stream.listen(states.add);
      addTearDown(sub.cancel);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['cached']);
      expect(bloc.state.status, LoadStatus.loading);
      expect(bloc.state.isRefreshing, isTrue);
      expect(states.first.status, LoadStatus.success, reason: 'the cached page is shown as a loaded feed');
      expect(states.first.isRefreshing, isTrue);

      fresh.complete(
        Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('fresh', authorUid: 'f@x.com')], hasMore: true),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['fresh']);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.isRefreshing, isFalse);
      expect(
        analytics.events.whereType<SurfaceContentLoadedEvent>().single.sourceContext,
        'personalized_feed_initial_cache_stale',
      );
    });

    test('tells a stale cache apart in the analytics context', () async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      when(() => repository.readCached()).thenAnswer((_) async => cachedPage(isStale: true));
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) async => Result.success(const PersonalizedFeedPage(items: <FeedItemEntity>[], hasMore: false)));
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        analytics.events.whereType<SurfaceContentLoadedEvent>().single.sourceContext,
        'personalized_feed_initial_cache_stale',
      );
    });

    test('keeps the cached page when the fresh load fails', () async {
      when(() => repository.readCached()).thenAnswer((_) async => cachedPage(isStale: true));
      when(() => fetchUseCase(any())).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['cached']);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.isRefreshing, isFalse);
      expect(bloc.state.refreshFailed, isTrue);
    });

    test('loads as before when nothing is cached or the cache cannot be read', () async {
      when(() => repository.readCached()).thenThrow(StateError('disk'));
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('fresh', authorUid: 'f@x.com')], hasMore: false),
        ),
      );
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['fresh']);
      expect(bloc.state.isRefreshing, isFalse);
    });

    test('kept walls exclude matching variant groups from the fresh page and deduplicate seenKeys', () async {
      final FeedItemEntity savedLight = _prismItem('saved-light', authorUid: 'c@x.com', variantGroupId: 'pair');
      final FeedItemEntity savedOther = _prismItem('saved-other', authorUid: 'c@x.com');
      final FeedItemEntity freshDark = _prismItem('fresh-dark', authorUid: 'f@x.com', variantGroupId: 'pair');
      final FeedItemEntity freshOther = _prismItem('fresh-other', authorUid: 'f@x.com');
      when(() => repository.readCached()).thenAnswer(
        (_) async => PersonalizedFeedPage(
          items: <FeedItemEntity>[savedLight, savedOther],
          hasMore: true,
          usedKeys: <String>[savedLight.canonicalKey, savedOther.canonicalKey],
          fromCache: true,
          isStale: true,
        ),
      );
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository)
        ..onScreenKeys = () => <String>{savedLight.canonicalKey};
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[savedLight.canonicalKey]));
      await Future<void>.delayed(Duration.zero);

      fresh.complete(
        Result.success(
          PersonalizedFeedPage(
            items: <FeedItemEntity>[savedLight, freshDark, freshOther],
            hasMore: true,
            usedKeys: <String>[savedLight.canonicalKey, freshDark.canonicalKey, freshOther.canonicalKey],
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['saved-light', 'fresh-other']);
      expect(bloc.state.seenKeys, <String>[savedLight.canonicalKey, freshDark.canonicalKey, freshOther.canonicalKey]);
    });

    test('bundled starters are not kept ahead of real fresh walls', () async {
      final FeedItemEntity starter = _prismItem('starter-sunset', authorUid: '');
      final FeedItemEntity freshWall = _prismItem('fresh-1', authorUid: 'f@x.com');
      when(() => repository.readCached()).thenAnswer(
        (_) async => PersonalizedFeedPage(
          items: <FeedItemEntity>[starter],
          hasMore: false,
          usedKeys: <String>[starter.canonicalKey],
          fromCache: true,
        ),
      );
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      when(() => fetchUseCase(any())).thenAnswer((_) => fresh.future);
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository)
        ..onScreenKeys = () => <String>{starter.canonicalKey};
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[starter.canonicalKey]));
      await Future<void>.delayed(Duration.zero);

      fresh.complete(
        Result.success(
          PersonalizedFeedPage(
            items: <FeedItemEntity>[freshWall],
            hasMore: true,
            usedKeys: <String>[freshWall.canonicalKey],
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['fresh-1']);
    });

    test('keeps only the on-screen keys without dragging in unbuilt items before a later preview wall', () async {
      final FeedItemEntity extVisible = _wallhavenItem('ext-visible');
      final FeedItemEntity extUnbuilt = _wallhavenItem('ext-unbuilt');
      final FeedItemEntity previewPrism = _prismItem('preview-prism', authorUid: 'c@x.com');
      final FeedItemEntity fresh1 = _prismItem('fresh-1', authorUid: 'f@x.com');
      final FeedItemEntity page2Wall = _prismItem('page2-1', authorUid: 'p@x.com');
      when(() => repository.readCached()).thenAnswer(
        (_) async => PersonalizedFeedPage(
          items: <FeedItemEntity>[extVisible, extUnbuilt, previewPrism],
          hasMore: true,
          usedKeys: <String>[extVisible.canonicalKey, extUnbuilt.canonicalKey, previewPrism.canonicalKey],
          fromCache: true,
          isStale: true,
        ),
      );
      final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
      FetchPersonalizedFeedRequest? pageTwoRequest;
      when(() => fetchUseCase(any())).thenAnswer((invocation) {
        final req = invocation.positionalArguments.single as FetchPersonalizedFeedRequest;
        if (req.page == 1) return fresh.future;
        pageTwoRequest = req;
        return Future<Result<PersonalizedFeedPage>>.value(
          Result.success(
            PersonalizedFeedPage(
              items: <FeedItemEntity>[fresh1, page2Wall],
              hasMore: false,
              usedKeys: <String>[fresh1.canonicalKey, page2Wall.canonicalKey],
            ),
          ),
        );
      });
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository)
        ..onScreenKeys = () => <String>{extVisible.canonicalKey, previewPrism.canonicalKey};
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      fresh.complete(
        Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[fresh1], hasMore: true, usedKeys: <String>[fresh1.canonicalKey]),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['ext-visible', 'preview-prism', 'fresh-1']);
      expect(bloc.state.page, 1);
      expect(bloc.state.hasMore, isTrue);
      expect(bloc.state.seenKeys, <String>[extVisible.canonicalKey, previewPrism.canonicalKey, fresh1.canonicalKey]);

      bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
      await Future<void>.delayed(Duration.zero);

      expect(pageTwoRequest?.page, 2);
      expect(pageTwoRequest?.seenKeys, <String>[
        extVisible.canonicalKey,
        previewPrism.canonicalKey,
        fresh1.canonicalKey,
      ]);
      expect(bloc.state.page, 2);
      expect(bloc.state.hasMore, isFalse);
      expect(bloc.state.items.map((e) => e.id), <String>['ext-visible', 'preview-prism', 'fresh-1', 'page2-1']);
    });

    test('offline fromCache fallback while unscrolled does not re-record already shown walls', () {
      fakeAsync((async) {
        final FeedItemEntity saved = _prismItem('saved-1', authorUid: 'c@x.com');
        when(() => repository.readCached()).thenAnswer(
          (_) async => PersonalizedFeedPage(
            items: <FeedItemEntity>[saved],
            hasMore: true,
            usedKeys: <String>[saved.canonicalKey],
            fromCache: true,
            isStale: true,
          ),
        );
        final Completer<Result<PersonalizedFeedPage>> fallback = Completer<Result<PersonalizedFeedPage>>();
        when(() => fetchUseCase(any())).thenAnswer((_) => fallback.future);
        final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);

        bloc.add(const PersonalizedFeedEvent.started());
        async.flushMicrotasks();
        bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[saved.canonicalKey]));
        async.elapse(const Duration(seconds: 1));
        verify(() => repository.recordShown(<String>[saved.canonicalKey])).called(1);

        verify(() => fetchUseCase(any())).called(1);
        fallback.complete(
          Result.success(
            PersonalizedFeedPage(
              items: <FeedItemEntity>[saved],
              hasMore: true,
              usedKeys: <String>[saved.canonicalKey],
              fromCache: true,
            ),
          ),
        );
        async.flushMicrotasks();

        bloc.add(PersonalizedFeedEvent.tilesSeen(<String>[saved.canonicalKey]));
        async.elapse(const Duration(seconds: 1));
        verifyNever(() => repository.recordShown(any()));

        unawaited(bloc.close());
        async.flushMicrotasks();
      });
    });
  });

  test('startup filters the saved walls against blocks changed during the connectivity check', () async {
    final _GatedConnectivity connectivity = _GatedConnectivity();
    getIt.registerSingleton<ConnectivityService>(connectivity);
    addTearDown(() => getIt.unregister<ConnectivityService>());
    final FakeUserBlockRepository blocks = _knownEmptyBlocks();
    when(() => repository.readCached()).thenAnswer(
      (_) async => PersonalizedFeedPage(
        items: <FeedItemEntity>[
          _prismItem('blocked', authorUid: 'blocked-uid'),
          _prismItem('allowed', authorUid: 'allowed-uid'),
        ],
        hasMore: false,
        isStale: true,
        fromCache: true,
      ),
    );
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blocks, dropsRepository);
    addTearDown(bloc.close);
    final emitted = <PersonalizedFeedState>[];
    final subscription = bloc.stream.listen(emitted.add);
    addTearDown(subscription.cancel);

    bloc.add(const PersonalizedFeedEvent.started());
    await connectivity.started.future;
    blocks.completeInitial(<String>{'blocked-uid'});
    await pumpEventQueue();
    connectivity.answer.complete(false);
    await pumpEventQueue();

    expect(bloc.state.items.map((item) => item.id), <String>['allowed']);
    expect(emitted.expand((state) => state.items).map((item) => item.id), isNot(contains('blocked')));
    verifyNever(() => fetchUseCase(any()));
  });

  test('a changed content filter drops the items at once and loads page one again', () async {
    final Completer<Result<PersonalizedFeedPage>> fresh = Completer<Result<PersonalizedFeedPage>>();
    int calls = 0;
    when(() => fetchUseCase(any())).thenAnswer(
      (_) => ++calls == 1
          ? Future.value(
              Result.success(
                PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('old', authorUid: 'o@x.com')], hasMore: true),
              ),
            )
          : fresh.future,
    );
    final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
    addTearDown(bloc.close);
    bloc.add(const PersonalizedFeedEvent.started());
    await Future<void>.delayed(Duration.zero);

    bloc.add(const PersonalizedFeedEvent.settingsChanged());
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items, isEmpty);
    expect(bloc.state.status, LoadStatus.loading);

    fresh.complete(
      Result.success(
        PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('new', authorUid: 'n@x.com')], hasMore: true),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.items.map((e) => e.id), <String>['new']);
    verify(() => fetchUseCase(any())).called(2);
  });

  group('chip rail', () {
    test('selecting a chip keeps it in the state and reports the choice once', () async {
      final analytics = FakeAppAnalytics();
      AnalyticsRuntime.instance = analytics;
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      expect(bloc.state.chip, HomeFeedChip.forYou);

      bloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.popular));
      bloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.popular));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.latest));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.chip, HomeFeedChip.latest);
      final taps = analytics.events.whereType<SurfaceActionTappedEvent>().toList();
      expect(taps.map((e) => e.sourceContext), <String>['home_chip_popular', 'home_chip_latest']);
      expect(taps.every((e) => e.action == AnalyticsActionValue.homeChipSelected), isTrue);
    });

    test('a chip change does not reload the For you feed', () async {
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('1', authorUid: 'a@x.com')], hasMore: false),
        ),
      );
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      bloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.following));
      bloc.add(const PersonalizedFeedEvent.chipSelected(HomeFeedChip.forYou));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['1']);
      verify(() => fetchUseCase(any())).called(1);
    });
  });

  group('undo less like this', () {
    test('does not restore a creator wall from a blocked creator', () async {
      final FeedItemEntity blocked = _prismItem('blocked', authorUid: 'blocked-uid');
      final FakeUserBlockRepository blocks = FakeUserBlockRepository.pending()
        ..completeInitial(<String>{'blocked-uid'});
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, blocks, dropsRepository);
      addTearDown(bloc.close);

      bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(blocked, index: 0));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items, isEmpty);
      verify(() => repository.undoLessLikeThis(blocked)).called(1);
    });

    test('does not restore a creator wall while the block list is unknown', () async {
      final FeedItemEntity creatorWall = _prismItem('creator-wall', authorUid: 'creator-uid');
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, FakeUserBlockRepository.pending(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(creatorWall, index: 0));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items, isEmpty);
    });

    test('puts the wallpaper back where it was and shows it again', () async {
      final FeedItemEntity second = _prismItem('2', authorUid: 'b@x.com');
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => Result.success(
          PersonalizedFeedPage(
            items: <FeedItemEntity>[
              _prismItem('1', authorUid: 'a@x.com'),
              second,
              _prismItem('3', authorUid: 'c@x.com'),
            ],
            hasMore: false,
          ),
        ),
      );
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      bloc.add(PersonalizedFeedEvent.lessLikeThisRequested(second));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.items.map((e) => e.id), <String>['1', '3']);

      bloc.add(PersonalizedFeedEvent.lessLikeThisUndone(second, index: 1));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['1', '2', '3']);
      verifyInOrder(<void Function()>[
        () => repository.lessLikeThis(second),
        () => repository.undoLessLikeThis(second),
      ]);
    });
  });

  group('tiles seen', () {
    test('are reported once, in one batch a second after the first tile', () {
      fakeAsync((async) {
        final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
        bloc.add(const PersonalizedFeedEvent.tilesSeen(<String>['a']));
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 600));
        bloc.add(const PersonalizedFeedEvent.tilesSeen(<String>['b', 'a']));
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 399));
        verifyNever(() => repository.recordShown(any()));

        async.elapse(const Duration(milliseconds: 1));

        verify(() => repository.recordShown(<String>['a', 'b'])).called(1);

        bloc.add(const PersonalizedFeedEvent.tilesSeen(<String>['a']));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));
        verifyNever(() => repository.recordShown(<String>['a']));

        unawaited(bloc.close());
        async.flushMicrotasks();
      });
    });

    test('left unreported when the bloc closes are reported then', () {
      fakeAsync((async) {
        final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
        bloc.add(const PersonalizedFeedEvent.tilesSeen(<String>['x']));
        async.flushMicrotasks();

        unawaited(bloc.close());
        async.flushMicrotasks();

        verify(() => repository.recordShown(<String>['x'])).called(1);
      });
    });
  });

  group('refresh', () {
    PersonalizedFeedPage page(List<String> ids) => PersonalizedFeedPage(
      items: ids.map((id) => _prismItem(id, authorUid: '$id@example.com')).toList(),
      hasMore: true,
    );

    test('keeps the old items on screen until the new ones arrive', () async {
      final Completer<Result<PersonalizedFeedPage>> refreshed = Completer<Result<PersonalizedFeedPage>>();
      int calls = 0;
      when(
        () => fetchUseCase(any()),
      ).thenAnswer((_) => ++calls == 1 ? Future.value(Result.success(page(<String>['1', '2']))) : refreshed.future);
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LoadStatus.loading);
      expect(bloc.state.items.map((e) => e.id), <String>['1', '2']);

      refreshed.complete(Result.success(page(<String>['3'])));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.items.map((e) => e.id), <String>['3']);
    });

    test('a failed refresh keeps the old items and reports the failure', () async {
      int calls = 0;
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => ++calls == 1 ? Result.success(page(<String>['1', '2'])) : Result.error(const NetworkFailure('x')),
      );
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['1', '2']);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.refreshFailed, isTrue);
    });

    test('a failed refresh does not look like a failed page load, so paging carries on', () async {
      int calls = 0;
      when(() => fetchUseCase(any())).thenAnswer((invocation) async {
        final request = invocation.positionalArguments.single as FetchPersonalizedFeedRequest;
        calls++;
        if (calls == 2) return Result.error(const NetworkFailure('x'));
        return Result.success(page(request.page == 1 ? <String>['1', '2'] : <String>['3']));
      });
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.actionStatus, isNot(ActionStatus.failure));

      bloc.add(const PersonalizedFeedEvent.fetchMoreRequested());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['1', '2', '3']);
      expect(bloc.state.refreshFailed, isFalse);
    });

    test('a failed first load with nothing to show is a failure state', () async {
      when(() => fetchUseCase(any())).thenAnswer((_) async => Result.error(const NetworkFailure('x')));
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.status, LoadStatus.failure);
      expect(bloc.state.items, isEmpty);
    });
  });
  group('live Drop', () {
    PersonalizedFeedBloc build() {
      final bloc = PersonalizedFeedBloc(fetchUseCase, repository, _knownEmptyBlocks(), dropsRepository);
      addTearDown(bloc.close);
      return bloc;
    }

    setUp(() {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'signed-in-uid'
        ..loggedIn = true;
      when(() => fetchUseCase(any())).thenAnswer(
        (_) async => Result.success(
          PersonalizedFeedPage(items: <FeedItemEntity>[_prismItem('1', authorUid: 'a-uid')], hasMore: false),
        ),
      );
    });

    tearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    test('a guest gets the live Drop page too, as a reason to sign up', () async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(dropEntity()));
      final bloc = build();

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      verify(() => dropsRepository.fetchLive(any())).called(1);
      expect(bloc.state.liveDrop?.weekKey, '2026-W42');
      expect(bloc.state.items.map((e) => e.id), <String>['1']);
    });

    test('start and refresh each fetch the live Drop into the state', () async {
      final DropEntity first = dropEntity();
      final DropEntity second = dropEntity(weekKey: '2026-W43');
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(first));
      final bloc = build();

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W42');

      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(second));
      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W43');
      verify(() => dropsRepository.fetchLive(any())).called(2);
    });

    test('the feed load does not wait for the Drop', () async {
      final Completer<Result<DropEntity?>> slow = Completer<Result<DropEntity?>>();
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) => slow.future);
      final bloc = build();

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.items.map((e) => e.id), <String>['1']);
      expect(bloc.state.liveDrop, isNull);
    });

    test('with the Drops flag off nothing is fetched', () async {
      EconomyConfig.current = const EconomyConfig(flags: EconomyFlags(dropsEnabled: false));
      final bloc = build();

      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      verifyNever(() => dropsRepository.fetchLive(any()));
      expect(bloc.state.liveDrop, isNull);
    });

    test('turning the flag on fetches the Drop', () async {
      EconomyConfig.current = const EconomyConfig(flags: EconomyFlags(dropsEnabled: false));
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(dropEntity()));
      final bloc = build();

      EconomyConfig.current = EconomyConfig.defaults;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W42');
    });

    test('a failed or thrown fetch keeps the Drop already on screen', () async {
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(dropEntity()));
      final bloc = build();
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.error(const NetworkFailure('x')));
      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W42');

      when(() => dropsRepository.fetchLive(any())).thenThrow(StateError('boom'));
      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W42');
    });

    test('turning the flag off clears the Drop', () async {
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) async => Result.success<DropEntity?>(dropEntity()));
      final bloc = build();
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.liveDrop?.weekKey, '2026-W42');

      EconomyConfig.current = const EconomyConfig(flags: EconomyFlags(dropsEnabled: false));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop, isNull);
    });

    test('an older fetch that returns last does not replace a newer result', () async {
      final Completer<Result<DropEntity?>> older = Completer<Result<DropEntity?>>();
      when(() => dropsRepository.fetchLive(any())).thenAnswer((_) => older.future);
      final bloc = build();
      bloc.add(const PersonalizedFeedEvent.started());
      await Future<void>.delayed(Duration.zero);

      when(
        () => dropsRepository.fetchLive(any()),
      ).thenAnswer((_) async => Result.success<DropEntity?>(dropEntity(weekKey: '2026-W43')));
      bloc.add(const PersonalizedFeedEvent.refreshRequested());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      older.complete(Result.success<DropEntity?>(dropEntity()));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.liveDrop?.weekKey, '2026-W43');
    });
  });
}
