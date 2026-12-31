import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/live_activity_channel.dart';
import 'package:Prism/core/platform/pigeon/prism_live_activity_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/photo_wallpaper_repository.dart';
import 'package:Prism/features/ai_wallpaper/domain/ai_submission_metadata.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_pending_job.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/photo_job.dart';
import 'package:Prism/features/ai_wallpaper/views/ai_wallpaper_helpers.dart';
import 'package:Prism/features/ai_wallpaper/views/pages/ai_wallpaper_tab_page.dart';
import 'package:Prism/features/ai_wallpaper/views/pages/photo_wallpaper_page.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_history_strip.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_result_view.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_sheets.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/file.dart' as cache_file;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';

class _FakeUser extends Fake implements User {
  @override
  String get uid => 'user-1';

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'token';
}

class _FakeAuth extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => _FakeUser();
}

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _MockCacheFile extends Mock implements cache_file.File {}

class _ControllableConnectivity implements ConnectivityService {
  _ControllableConnectivity({this.online = true});

  bool online;
  final StreamController<bool> _changes = StreamController<bool>.broadcast();

  void setOnline(bool value) {
    online = value;
    _changes.add(value);
  }

  @override
  Future<bool> hasConnection() async => online;

  @override
  Stream<bool> get onConnectionChange => _changes.stream;

  Future<void> dispose() => _changes.close();
}

class _FakeFunctionsPlatform extends FirebaseFunctionsPlatform {
  _FakeFunctionsPlatform(super.app, super.region, this.onCall);

  Future<dynamic> Function(String name, dynamic parameters) onCall;

  @override
  FirebaseFunctionsPlatform delegateFor({FirebaseApp? app, required String region}) => this;

  @override
  HttpsCallablePlatform httpsCallable(String? origin, String name, HttpsCallableOptions options) =>
      _FakeHttpsCallable(this, origin, name, options, null);

  @override
  HttpsCallablePlatform httpsCallableWithUri(String? origin, Uri uri, HttpsCallableOptions options) =>
      _FakeHttpsCallable(this, origin, null, options, uri);
}

class _FakeHttpsCallable extends HttpsCallablePlatform {
  _FakeHttpsCallable(super.functions, super.origin, super.name, super.options, super.uri);

  @override
  Future<dynamic> call([dynamic parameters]) => (functions as _FakeFunctionsPlatform).onCall(name!, parameters);
}

class _MissOfflineAssetStore extends OfflineAssetStore {
  _MissOfflineAssetStore() : super(directory: Directory.systemTemp);

  @override
  Future<File?> lookup(String source) async => null;
}

class _MemoryDurableStore extends Fake implements DurableJsonStore {
  final Map<String, Map<String, Object?>> records = <String, Map<String, Object?>>{};

  @override
  Future<Map<String, Object?>?> read(String key) async => records[key];

  @override
  Future<Map<String, Map<String, Object?>>> readAll() async => <String, Map<String, Object?>>{
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries)
      entry.key: Map<String, Object?>.from(entry.value),
  };

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    records[key] = Map<String, Object?>.from(value);
  }

  @override
  Future<void> delete(String key) async {
    records.remove(key);
  }
}

class _UndeletableQueueStore extends _MemoryDurableStore {
  @override
  Future<void> delete(String key) async {
    if (key.startsWith('queued_job/')) throw const FileSystemException('disk is read-only');
    await super.delete(key);
  }
}

/// Holds every delete of a queued request until [release], as a slow disk does.
class _HeldQueueDeleteStore extends _MemoryDurableStore {
  final Completer<void> release = Completer<void>();

  @override
  Future<void> delete(String key) async {
    if (key.startsWith('queued_job/')) await release.future;
    await super.delete(key);
  }
}

/// Cannot store the request that replaces a refunded one.
class _NoReplacementQueueStore extends _MemoryDurableStore {
  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    if (key.startsWith('queued_job/') && key.endsWith('-r1')) throw const FileSystemException('disk is full');
    await super.write(key, value);
  }
}

class _UnwritablePendingStore extends _MemoryDurableStore {
  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    if (key.startsWith('pending_job/')) throw const FileSystemException('disk is full');
    await super.write(key, value);
  }
}

class _HeldLiveActivityApi extends PrismLiveActivityHostApi {
  final Completer<String?> reply = Completer<String?>();
  int starts = 0;

  @override
  Future<String?> startAiGeneration(AiActivityRequest request) {
    starts++;
    return reply.future;
  }
}

class _HeldMarkerStore extends _MemoryDurableStore {
  final Completer<void> release = Completer<void>();
  bool started = false;

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    if (value['chargeStarted'] == true) {
      started = true;
      await release.future;
    }
    await super.write(key, value);
  }
}

class _SlowDraftStore extends _MemoryDurableStore {
  final Completer<void> release = Completer<void>();

  @override
  Future<Map<String, Object?>?> read(String key) async {
    if (key.startsWith('draft/')) await release.future;
    return super.read(key);
  }
}

/// Answers the next query with the rows from before [release].
class _StaleAnswerFirestore extends FakeFirestoreClient {
  Completer<void>? started;
  final Completer<void> release = Completer<void>();

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final List<T> rows = await super.query(spec, map);
    final Completer<void>? held = started;
    if (held != null && !held.isCompleted) {
      held.complete();
      await release.future;
    }
    return rows;
  }
}

class _HeldWriteFirestore extends FakeFirestoreClient {
  final Completer<void> release = Completer<void>();
  final Completer<void> started = Completer<void>();

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) async {
    if (id == 'gen-a' && !started.isCompleted) {
      started.complete();
      await release.future;
    }
    await super.setDoc(collection, id, data, merge: merge, sourceTag: sourceTag);
  }
}

class _SlowQueryFirestore extends FakeFirestoreClient {
  _SlowQueryFirestore({required this.delay});

  final Duration delay;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    await Future<void>.delayed(delay);
    return super.query(spec, map);
  }
}

/// Holds the next history write until [release] completes, like a slow disk.
class _HeldHistoryWriteStore extends _MemoryDurableStore {
  Completer<void>? release;
  final Completer<void> held = Completer<void>();

  @override
  Future<void> write(String key, Map<String, Object?> value) async {
    final Completer<void>? gate = release;
    if (gate != null && key.startsWith('history/')) {
      release = null;
      held.complete();
      await gate.future;
    }
    await super.write(key, value);
  }
}

/// Fails the first delete of a queued request, then works.
class _FlakyDeleteQueueStore extends _MemoryDurableStore {
  bool failed = false;

  @override
  Future<void> delete(String key) async {
    if (key.startsWith('queued_job/') && !failed) {
      failed = true;
      throw const FileSystemException('delete failed once');
    }
    await super.delete(key);
  }
}

/// Answers a query with the rows the server had when the query arrived, after [release] completes.
class _HeldQueryFirestore extends FakeFirestoreClient {
  final Completer<void> release = Completer<void>();
  final Completer<void> started = Completer<void>();
  bool failSubmittedWrites = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final List<T> rows = await super.query(spec, map);
    if (!started.isCompleted) started.complete();
    await release.future;
    return rows;
  }

  @override
  Future<void> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
    required String sourceTag,
  }) async {
    if (failSubmittedWrites && data['status'] == 'submitted') throw const SocketException('connection lost');
    await super.setDoc(collection, id, data, merge: merge, sourceTag: sourceTag);
  }
}

final Map<String, Object?> _workerSuccessPayload = <String, Object?>{
  'generationId': 'gen-recovered-1',
  'provider': 'fal',
  'model': 'fal-ai/z-image/turbo',
  'width': 1080,
  'height': 1920,
  'imageUrls': <String, Object?>{
    'imageUrl': 'https://prismwalls.com/api/ai/assets/ai/full/gen-recovered-1.jpg',
    'watermarkedImageUrl': 'https://prismwalls.com/api/ai/assets/ai/wm/gen-recovered-1.jpg',
    'thumbnailUrl': 'https://prismwalls.com/api/ai/assets/ai/thumb/gen-recovered-1.webp',
  },
};

AiGenerationRecord _sampleRecord({
  String id = 'gen-1',
  String? thumbnailUrl = 'https://prismwalls.com/api/ai/assets/ai/thumb/gen-1.webp',
  DateTime? createdAt,
}) => AiGenerationRecord(
  id: id,
  userId: 'user-1',
  createdAt: createdAt ?? DateTime.utc(2026, 10, 17, 12),
  prompt: 'Misty alpine lake at sunrise',
  stylePreset: AiStylePreset.nature,
  qualityTier: AiQualityTier.fast,
  provider: 'fal',
  model: 'z-image',
  seed: 42,
  width: 1080,
  height: 1920,
  imageUrl: 'https://prismwalls.com/api/ai/assets/ai/full/$id.jpg',
  watermarkedImageUrl: 'https://prismwalls.com/api/ai/assets/ai/wm/$id.jpg',
  thumbnailUrl: thumbnailUrl,
  chargeMode: AiChargeMode.coinSpend,
  coinsSpent: 10,
  status: 'success',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late _FakeFunctionsPlatform functions;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    functions = _FakeFunctionsPlatform(null, 'asia-south1', (name, parameters) async => <String, Object>{});
    FirebaseFunctionsPlatform.instance = functions;
  });

  tearDown(() async {
    PrismImageCache.testOverride = null;
    PrismFullImageCache.testOverride = null;
    OfflineAssetStore.testOverride = null;
    AnalyticsRuntime.reset();
    await getIt.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
  });

  group('local prefillSubmissionMetadata', () {
    test('builds deterministic title, tags, description and category matching worker rules with zero HTTP calls', () {
      expect(
        buildTitleFromPrompt('neon samurai rain in tokyo!', 'cyberpunk'),
        'Neon Samurai Rain In Tokyo (Cyberpunk)',
      );
      expect(deriveTagsFromPrompt('neon samurai rain in tokyo!', 'cyberpunk'), <String>[
        'cyberpunk',
        'neon',
        'samurai',
        'rain',
        'tokyo',
      ]);
      expect(classifyCategory('nature', const <String>['nature']), 'Nature');
      expect(classifyCategory('anime', const <String>['anime']), 'Anime');
      expect(classifyCategory('space art', const <String>['space']), 'Space');
      expect(classifyCategory('3d render', const <String>['3d']), '3D Render');
      expect(classifyCategory('cyberpunk', const <String>['cyberpunk']), 'Technology');
      expect(classifyCategory('abstract', const <String>['abstract']), 'General');

      final AiSubmissionMetadata meta = buildLocalAiSubmissionMetadata(
        prompt: 'Misty mountain peaks at dawn',
        stylePreset: 'nature',
        defaultTags: const <String>['duo', 'duo-reveal'],
      );
      expect(meta.title, 'Misty Mountain Peaks At Dawn (Nature)');
      expect(meta.category, 'Nature');
      expect(meta.description, contains('Generated with Prism AI (nature) using prompt: Misty mountain peaks at dawn'));
      expect(meta.tags, containsAll(<String>['nature', 'misty', 'mountain', 'peaks', 'dawn', 'duo', 'duo-reveal']));
    });

    test('repository prefillSubmissionMetadata uses local record without touching network', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-prefill-local-');
      addTearDown(() => dir.delete(recursive: true));
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
      int httpCalls = 0;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async {
          httpCalls++;
          throw StateError('prefill must not hit network');
        }),
        auth: _FakeAuth(),
        localStore: DurableJsonStore('ai_prefill_local', directory: dir),
      );
      await repo.saveHistoryRecord(_sampleRecord(id: 'local-gen-1'));

      final AiSubmissionMetadata meta = await repo.prefillSubmissionMetadata(
        generationId: 'local-gen-1',
        defaultTags: const <String>['nature'],
      );
      expect(httpCalls, 0);
      expect(meta.title, 'Misty Alpine Lake At Sunrise (Nature)');
      expect(meta.category, 'Nature');
    });
  });

  group('thumbnailUrl fallback and PrismImageCache usage', () {
    test('AiGenerationRecord parses thumbnailUrl from flat or nested imageUrls and falls back for legacy records', () {
      final AiGenerationRecord withThumb = AiGenerationRecord.fromJson(<String, dynamic>{
        'id': 'g1',
        'userId': 'u1',
        'imageUrl': 'https://cdn/full.jpg',
        'watermarkedImageUrl': 'https://cdn/wm.jpg',
        'imageUrls': <String, Object?>{'thumbnailUrl': 'https://cdn/thumb.webp'},
      });
      expect(withThumb.thumbnailUrl, 'https://cdn/thumb.webp');
      expect(withThumb.thumbnailDisplayUrl(isPremium: true), 'https://cdn/thumb.webp');
      expect(withThumb.thumbnailDisplayUrl(isPremium: false), 'https://cdn/thumb.webp');
      expect(withThumb.toJson()['thumbnailUrl'], 'https://cdn/thumb.webp');

      final AiGenerationRecord legacy = AiGenerationRecord.fromJson(<String, dynamic>{
        'id': 'g2',
        'userId': 'u1',
        'imageUrl': 'https://cdn/full.jpg',
        'watermarkedImageUrl': 'https://cdn/wm.jpg',
      });
      expect(legacy.thumbnailUrl, isNull);
      expect(legacy.thumbnailDisplayUrl(isPremium: true), 'https://cdn/full.jpg');
      expect(legacy.thumbnailDisplayUrl(isPremium: false), 'https://cdn/wm.jpg');
    });

    testWidgets('AiHistoryStrip and showAiSubmitSheet load thumbnailUrl via PrismImageCache', (tester) async {
      final _MockCacheManager thumbCache = _MockCacheManager();
      final _MockCacheManager fullCache = _MockCacheManager();
      final StreamController<FileResponse> pending = StreamController<FileResponse>.broadcast();
      addTearDown(pending.close);
      PrismImageCache.testOverride = thumbCache;
      PrismFullImageCache.testOverride = fullCache;
      OfflineAssetStore.testOverride = _MissOfflineAssetStore();
      when(
        () => thumbCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      ).thenAnswer((_) => pending.stream);

      final AiGenerationRecord record = _sampleRecord();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Column(
                children: <Widget>[
                  AiHistoryStrip(
                    loading: false,
                    failed: false,
                    history: <AiGenerationRecord>[record],
                    selectedId: null,
                    isPremium: true,
                    onSelect: (_) {},
                    onRetry: () {},
                  ),
                  TextButton(
                    onPressed: () {
                      showAiSubmitSheet(
                        context,
                        record: record,
                        isPremium: true,
                        metadata: (title: 'Lake', description: 'Desc', category: 'Nature', tags: const <String>[]),
                        prompt: record.prompt,
                        style: record.stylePreset,
                      );
                    },
                    child: const Text('OpenSubmit'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final CachedNetworkImage stripImage = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage).first);
      expect(stripImage.imageUrl, record.thumbnailUrl);
      expect(stripImage.cacheManager, same(thumbCache));

      await tester.tap(find.text('OpenSubmit'));
      await tester.pumpAndSettle();

      final Iterable<CachedNetworkImage> images = tester.widgetList<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(images.length, greaterThanOrEqualTo(2));
      for (final CachedNetworkImage img in images) {
        expect(img.imageUrl, record.thumbnailUrl);
        expect(img.cacheManager, same(thumbCache));
      }
      verifyNever(
        () => fullCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      );
    });

    testWidgets('AiResultHero shows progressive thumbnail from PrismImageCache while full hero streams', (
      tester,
    ) async {
      final _MockCacheManager thumbCache = _MockCacheManager();
      final _MockCacheManager fullCache = _MockCacheManager();
      final StreamController<FileResponse> pendingThumb = StreamController<FileResponse>.broadcast();
      final StreamController<FileResponse> pendingFull = StreamController<FileResponse>.broadcast();
      addTearDown(pendingThumb.close);
      addTearDown(pendingFull.close);
      PrismImageCache.testOverride = thumbCache;
      PrismFullImageCache.testOverride = fullCache;
      OfflineAssetStore.testOverride = _MissOfflineAssetStore();
      when(
        () => thumbCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      ).thenAnswer((_) => pendingThumb.stream);
      when(
        () => fullCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      ).thenAnswer((_) => pendingFull.stream);

      await tester.pumpWidget(
        const MaterialApp(
          home: AiResultHero(
            url: 'https://prismwalls.com/api/ai/assets/ai/full/hero.jpg',
            thumbnailUrl: 'https://prismwalls.com/api/ai/assets/ai/thumb/hero.webp',
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final Image image = tester.widget<Image>(find.byType(Image));
      final ResizeImage resized = image.image as ResizeImage;
      final CachedNetworkImageProvider provider = resized.imageProvider as CachedNetworkImageProvider;
      expect(provider.url, 'https://prismwalls.com/api/ai/assets/ai/thumb/hero.webp');
      expect(provider.cacheManager, same(thumbCache));
    });
  });

  group('silence-based transfer tolerance and temp file cleanup', () {
    testWidgets('aiResolveAsset completes slow 3G download as long as progress keeps arriving past silenceTimeout', (
      tester,
    ) async {
      final _MockCacheFile downloaded = _MockCacheFile();
      when(() => downloaded.path).thenReturn('/slow-3g/done.jpg');
      final _MockCacheManager cache = _MockCacheManager();
      final StreamController<FileResponse> controller = StreamController<FileResponse>();
      addTearDown(controller.close);
      OfflineAssetStore.testOverride = _MissOfflineAssetStore();
      when(
        () => cache.getFileStream(any(), key: any(named: 'key'), withProgress: true),
      ).thenAnswer((_) => controller.stream);

      final Future<File> future = aiResolveAsset(
        'https://prismwalls.com/api/ai/assets/ai/full/slow.jpg',
        silenceTimeout: const Duration(seconds: 1),
        maxTotalDuration: const Duration(seconds: 20),
        cacheManager: cache,
      );

      // Total transfer duration (~1.2s) exceeds silenceTimeout (1s), but chunks arrive every 400ms.
      await tester.pump(const Duration(milliseconds: 400));
      controller.add(DownloadProgress('https://prismwalls.com/api/ai/assets/ai/full/slow.jpg', 1000, 300));
      await tester.pump(const Duration(milliseconds: 400));
      controller.add(DownloadProgress('https://prismwalls.com/api/ai/assets/ai/full/slow.jpg', 1000, 700));
      await tester.pump(const Duration(milliseconds: 400));
      controller.add(FileInfo(downloaded, FileSource.Online, DateTime.now().add(const Duration(days: 1)), 'slow.jpg'));
      await tester.pump();

      final File result = await future;
      expect(result.path, '/slow-3g/done.jpg');
    });

    test('aiResolveAsset aborts with TimeoutException when transfer stalls silently', () async {
      final _MockCacheManager cache = _MockCacheManager();
      final StreamController<FileResponse> controller = StreamController<FileResponse>();
      addTearDown(controller.close);
      OfflineAssetStore.testOverride = _MissOfflineAssetStore();
      when(
        () => cache.getFileStream(any(), key: any(named: 'key'), withProgress: true),
      ).thenAnswer((_) => controller.stream);

      await expectLater(
        aiResolveAsset(
          'https://prismwalls.com/api/ai/assets/ai/full/stalled.jpg',
          silenceTimeout: const Duration(milliseconds: 40),
          maxTotalDuration: const Duration(seconds: 1),
          cacheManager: cache,
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('cleanupStaleAiTempFiles removes old ai_<ts>.* files while keeping unrelated files', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-temp-cleanup-');
      addTearDown(() => dir.delete(recursive: true));
      final File keepOther = File('${dir.path}/other_file.png')..writeAsBytesSync(<int>[1, 2, 3]);
      final File f1 = File('${dir.path}/ai_1000.jpg')..writeAsBytesSync(<int>[1]);
      final File f2 = File('${dir.path}/ai_2000.jpg')..writeAsBytesSync(<int>[1]);
      final File f3 = File('${dir.path}/ai_3000.jpg')..writeAsBytesSync(<int>[1]);
      final DateTime now = DateTime.now();
      await f1.setLastModified(now.subtract(const Duration(hours: 3)));
      await f2.setLastModified(now.subtract(const Duration(minutes: 2)));
      await f3.setLastModified(now.subtract(const Duration(minutes: 1)));

      await cleanupStaleAiTempFiles(directory: dir, maxAge: const Duration(hours: 1), maxKeep: 1, now: now);

      expect(await keepOther.exists(), isTrue);
      expect(await f1.exists(), isFalse);
      expect(await f2.exists(), isFalse);
      expect(await f3.exists(), isTrue);
    });
  });

  group('incremental history sync and pending write retry', () {
    test('fetchHistory sends createdAt > newestLocal filter and merges new records with local cache', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-incremental-history-');
      addTearDown(() => dir.delete(recursive: true));
      final List<FirestoreQuerySpec> specs = <FirestoreQuerySpec>[];
      final AiGenerationRecord older = _sampleRecord(id: 'gen-older', createdAt: DateTime.utc(2026, 10, 10));
      final AiGenerationRecord newer = _sampleRecord(id: 'gen-newer', createdAt: DateTime.utc(2026, 10, 15));
      final FakeFirestoreClient firestore = FakeFirestoreClient()
        ..onQuery = (FirestoreQuerySpec spec) {
          specs.add(spec);
          final bool hasCreatedAfter = spec.filters.any(
            (FirestoreFilter f) => f.field == 'createdAt' && f.op == FirestoreFilterOp.isGreaterThan,
          );
          if (!hasCreatedAfter) {
            return <FakeDocRow>[(id: older.id, data: older.toJson())];
          }
          return <FakeDocRow>[(id: newer.id, data: newer.toJson())];
        };
      getIt.registerSingleton<FirestoreClient>(firestore);

      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: DurableJsonStore('ai_inc_test', directory: dir),
      );

      final List<AiGenerationRecord> first = await repo.fetchHistory(userId: 'user-1');
      expect(first.map((r) => r.id).toList(), <String>['gen-older']);
      expect(specs.last.filters.any((f) => f.field == 'createdAt'), isFalse);

      final List<AiGenerationRecord> second = await repo.fetchHistory(userId: 'user-1');
      expect(second.map((r) => r.id).toList(), <String>['gen-newer', 'gen-older']);
      expect(
        specs.last.filters.any(
          (f) => f.field == 'createdAt' && f.op == FirestoreFilterOp.isGreaterThan && f.value == older.createdAt,
        ),
        isTrue,
      );
    });

    test('a retry never sends an older copy over a record that was saved meanwhile', () async {
      final _MemoryDurableStore store = _MemoryDurableStore();
      final AiGenerationRecord a = _sampleRecord(id: 'gen-a', createdAt: DateTime.utc(2026, 10, 15));
      final AiGenerationRecord b = _sampleRecord(id: 'gen-b', createdAt: DateTime.utc(2026, 10, 10));
      for (final AiGenerationRecord record in <AiGenerationRecord>[a, b]) {
        await store.write('history/user-1/${record.id}', <String, Object?>{
          ...record.toJson(),
          'createdAt': record.createdAt.toIso8601String(),
          '_syncState': 'pending',
        });
      }
      final _HeldWriteFirestore firestore = _HeldWriteFirestore();
      getIt.registerSingleton<FirestoreClient>(firestore);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );

      final Future<List<AiGenerationRecord>> retry = repo.retryPendingHistorySync(userId: 'user-1');
      await firestore.started.future;
      await repo.saveHistoryRecord(b.copyWith(status: 'submitted'));
      firestore.release.complete();
      await retry;

      expect(firestore.docs.values.single['gen-b']?['status'], 'submitted');
      expect(store.records['history/user-1/gen-b']?['status'], 'submitted');
      expect(store.records['history/user-1/gen-b']?['_syncState'], 'synced');
      expect(store.records['history/user-1/gen-a']?['_syncState'], 'synced');
    });

    test('a retry leaves a record alone while a newer save of it is still being written', () async {
      final _HeldHistoryWriteStore store = _HeldHistoryWriteStore();
      final AiGenerationRecord b = _sampleRecord(id: 'gen-b');
      await store.write('history/user-1/gen-b', <String, Object?>{
        ...b.toJson(),
        'createdAt': b.createdAt.toIso8601String(),
        '_syncState': 'pending',
      });
      final _HeldQueryFirestore firestore = _HeldQueryFirestore()..failSubmittedWrites = true;
      getIt.registerSingleton<FirestoreClient>(firestore);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );

      final Completer<void> disk = store.release = Completer<void>();
      final Future<void> save = repo.saveHistoryRecord(b.copyWith(status: 'submitted'));
      final Future<void> saveFailed = expectLater(save, throwsA(isA<SocketException>()));
      await store.held.future;
      final Future<List<AiGenerationRecord>> retry = repo.retryPendingHistorySync(userId: 'user-1');
      await pumpEventQueue();
      disk.complete();
      await saveFailed;
      await retry;

      expect(firestore.writes, isEmpty, reason: 'the copy on disk was older than the save in flight');
      expect(store.records['history/user-1/gen-b']?['status'], 'submitted');
      expect(store.records['history/user-1/gen-b']?['_syncState'], 'pending');
    });

    test('a fetch never puts an older server copy over a record that was being saved when it began', () async {
      final _HeldHistoryWriteStore store = _HeldHistoryWriteStore();
      final AiGenerationRecord a = _sampleRecord(id: 'gen-a');
      await store.write('history/user-1/gen-a', <String, Object?>{
        ...a.toJson(),
        'createdAt': a.createdAt.toIso8601String(),
        '_syncState': 'synced',
      });
      final _HeldQueryFirestore firestore = _HeldQueryFirestore()
        ..onQuery = (_) => <FakeDocRow>[(id: a.id, data: a.toJson())];
      getIt.registerSingleton<FirestoreClient>(firestore);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );

      final Completer<void> disk = store.release = Completer<void>();
      final Future<void> save = repo.saveHistoryRecord(a.copyWith(status: 'submitted'));
      await store.held.future;
      final Future<List<AiGenerationRecord>> fetch = repo.fetchFullHistory(userId: 'user-1');
      await firestore.started.future;
      disk.complete();
      await save;
      firestore.release.complete();
      final List<AiGenerationRecord> result = await fetch;

      expect(store.records['history/user-1/gen-a']?['status'], 'submitted');
      expect(result.single.status, 'submitted');
    });

    test('a generation saved after a failed first fetch does not hide older server records', () async {
      final FakeFirestoreClient firestore = FakeFirestoreClient()..queryError = const SocketException('offline');
      getIt.registerSingleton<FirestoreClient>(firestore);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
      );
      await expectLater(repo.fetchHistory(userId: 'user-1'), throwsA(isA<SocketException>()));
      final AiGenerationRecord made = _sampleRecord(id: 'gen-new', createdAt: DateTime.utc(2026, 10, 20));
      final AiGenerationRecord older = _sampleRecord(id: 'gen-old', createdAt: DateTime.utc(2026, 10, 2));
      await repo.saveHistoryRecord(made);
      firestore
        ..queryError = null
        ..onQuery = (_) => <FakeDocRow>[(id: made.id, data: made.toJson()), (id: older.id, data: older.toJson())];

      final List<AiGenerationRecord> result = await repo.fetchHistory(userId: 'user-1');

      expect(firestore.querySpecs.last.filters.any((f) => f.field == 'createdAt'), isFalse);
      expect(result.map((r) => r.id), <String>['gen-new', 'gen-old']);
    });

    test('a fetch never puts an older server copy over a record that a retry just sent', () async {
      final _MemoryDurableStore store = _MemoryDurableStore();
      final AiGenerationRecord old = _sampleRecord(id: 'gen-a');
      final _StaleAnswerFirestore firestore = _StaleAnswerFirestore()
        ..onQuery = (_) => <FakeDocRow>[(id: old.id, data: old.toJson())];
      getIt.registerSingleton<FirestoreClient>(firestore);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );
      firestore.started = Completer<void>();
      final Future<List<AiGenerationRecord>> fetch = repo.fetchFullHistory(userId: 'user-1');
      await firestore.started!.future;
      await store.write('history/user-1/gen-a', <String, Object?>{
        ...old.copyWith(status: 'submitted').toJson(),
        'createdAt': old.createdAt.toIso8601String(),
        '_syncState': 'pending',
      });
      expect(await repo.retryPendingHistorySync(userId: 'user-1'), hasLength(1));
      firestore.release.complete();

      expect((await fetch).single.status, 'submitted');
      expect(store.records['history/user-1/gen-a']?['status'], 'submitted');
    });

    test('a day after the last full fetch the history is fetched in full again', () async {
      final _MemoryDurableStore store = _MemoryDurableStore();
      final AiGenerationRecord known = _sampleRecord(id: 'gen-known', createdAt: DateTime.utc(2026, 10, 15));
      final AiGenerationRecord late = _sampleRecord(id: 'gen-late', createdAt: DateTime.utc(2026, 10, 10));
      List<AiGenerationRecord> server = <AiGenerationRecord>[known];
      getIt.registerSingleton<FirestoreClient>(
        FakeFirestoreClient()
          ..onQuery = (FirestoreQuerySpec spec) => spec.filters.any((f) => f.field == 'createdAt')
              ? <FakeDocRow>[]
              : <FakeDocRow>[for (final AiGenerationRecord r in server) (id: r.id, data: r.toJson())],
      );
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );
      await repo.fetchHistory(userId: 'user-1');
      server = <AiGenerationRecord>[known, late];
      expect((await repo.fetchHistory(userId: 'user-1')).map((r) => r.id), <String>['gen-known']);

      final Map<String, Object?> cursor = store.records['history_cursor/user-1']!;
      cursor['fullAtMs'] = (cursor['fullAtMs']! as int) - const Duration(hours: 24).inMilliseconds;

      expect((await repo.fetchHistory(userId: 'user-1')).map((r) => r.id), <String>['gen-known', 'gen-late']);
    });

    test('a record deleted on the server stays gone after a full refresh', () async {
      final AiGenerationRecord kept = _sampleRecord(id: 'gen-kept', createdAt: DateTime.utc(2026, 10, 15));
      final AiGenerationRecord deleted = _sampleRecord(id: 'gen-deleted', createdAt: DateTime.utc(2026, 10, 10));
      List<AiGenerationRecord> server = <AiGenerationRecord>[kept, deleted];
      getIt.registerSingleton<FirestoreClient>(
        FakeFirestoreClient()
          ..onQuery = (FirestoreQuerySpec spec) => spec.filters.any((f) => f.field == 'createdAt')
              ? <FakeDocRow>[]
              : <FakeDocRow>[for (final AiGenerationRecord r in server) (id: r.id, data: r.toJson())],
      );
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
      );
      expect(await repo.fetchHistory(userId: 'user-1'), hasLength(2));
      server = <AiGenerationRecord>[kept];
      expect((await repo.fetchFullHistory(userId: 'user-1')).map((r) => r.id), <String>['gen-kept']);

      expect((await repo.fetchHistory(userId: 'user-1')).map((r) => r.id), <String>['gen-kept']);
      expect((await repo.fetchLocalHistory(userId: 'user-1')).map((r) => r.id), <String>['gen-kept']);
    });

    test('fetchHistory falls back to local history when remote exceeds timeout cap', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-history-cap-');
      addTearDown(() => dir.delete(recursive: true));
      final DurableJsonStore store = DurableJsonStore('ai_cap_test', directory: dir);
      final AiGenerationRecord local = _sampleRecord(id: 'gen-cached');
      await store.write('history/user-1/gen-cached', <String, Object?>{
        ...local.toJson(),
        'createdAt': local.createdAt.toIso8601String(),
        '_syncState': 'synced',
      });
      getIt.registerSingleton<FirestoreClient>(_SlowQueryFirestore(delay: const Duration(milliseconds: 200)));

      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
        remoteHistoryTimeout: const Duration(milliseconds: 30),
      );

      final List<AiGenerationRecord> result = await repo.fetchHistory(userId: 'user-1');
      expect(result.map((r) => r.id).toList(), <String>['gen-cached']);
    });

    test('retryPendingHistorySync pushes pending local history writes to Firestore and marks them synced', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-retry-pending-');
      addTearDown(() => dir.delete(recursive: true));
      final DurableJsonStore store = DurableJsonStore('ai_retry_pending', directory: dir);
      final AiGenerationRecord pending = _sampleRecord(id: 'gen-pending-1');
      await store.write('history/user-1/gen-pending-1', <String, Object?>{
        ...pending.toJson(),
        'createdAt': pending.createdAt.toIso8601String(),
        '_syncState': 'pending',
      });
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      getIt.registerSingleton<FirestoreClient>(firestore);

      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: store,
      );

      final List<AiGenerationRecord> synced = await repo.retryPendingHistorySync(userId: 'user-1');
      expect(synced.map((r) => r.id).toList(), <String>['gen-pending-1']);
      expect(firestore.writes.single.id, 'gen-pending-1');
      expect((await store.read('history/user-1/gen-pending-1'))?['_syncState'], 'synced');
    });
  });

  group('PendingAiJob recovery and legacy 404 fallback', () {
    test('recoverPendingJob polls GET /api/ai/charges/{txId} through in_progress until succeeded', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-pending-recover-');
      addTearDown(() => dir.delete(recursive: true));
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());

      int statusCalls = 0;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/ai/charges/tx-recover-1');
          statusCalls++;
          if (statusCalls == 1) {
            return http.Response(jsonEncode(<String, Object?>{'status': 'in_progress'}), 200);
          }
          return http.Response(
            jsonEncode(<String, Object?>{'status': 'succeeded', 'result': _workerSuccessPayload}),
            200,
          );
        }),
        auth: _FakeAuth(),
        localStore: DurableJsonStore('ai_pending_recover', directory: dir),
        chargePollDelays: const <Duration>[Duration.zero, Duration.zero],
      );

      final PendingAiJob job = PendingAiJob(
        userId: 'user-1',
        chargeTxId: 'tx-recover-1',
        prompt: 'Misty peaks',
        stylePreset: AiStylePreset.nature,
        qualityTier: AiQualityTier.fast,
        targetSize: '1080x1920',
        chargeMode: AiChargeMode.coinSpend,
        coinsSpent: 10,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await repo.savePendingJob(job);
      expect(await repo.loadPendingJobs(userId: 'user-1'), hasLength(1));

      final AiChargeRecoveryResult result = await repo.recoverPendingJob(job);
      expect(result, isA<AiChargeRecovered>());
      final AiGenerationRecord recovered = (result as AiChargeRecovered).record;
      expect(recovered.id, 'gen-recovered-1');
      expect(recovered.thumbnailUrl, 'https://prismwalls.com/api/ai/assets/ai/thumb/gen-recovered-1.webp');
      expect(statusCalls, 2);
      expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
    });

    test(
      'recoverPendingJob falls back to idempotent POST replay when worker returns 404 for /charges/{txId}',
      () async {
        final Directory dir = await Directory.systemTemp.createTemp('ai-pending-legacy-');
        addTearDown(() => dir.delete(recursive: true));
        getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());

        final List<String> requests = <String>[];
        final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
          client: MockClient((http.Request request) async {
            requests.add('${request.method} ${request.url.path}');
            if (request.method == 'GET') {
              return http.Response('Not found', 404);
            }
            return http.Response(jsonEncode(_workerSuccessPayload), 200);
          }),
          auth: _FakeAuth(),
          localStore: DurableJsonStore('ai_pending_legacy', directory: dir),
          chargePollDelays: const <Duration>[Duration.zero],
        );

        final PendingAiJob job = PendingAiJob(
          userId: 'user-1',
          chargeTxId: 'tx-legacy-1',
          prompt: 'Neon rain',
          stylePreset: AiStylePreset.cyberpunk,
          qualityTier: AiQualityTier.fast,
          targetSize: '1080x1920',
          chargeMode: AiChargeMode.coinSpend,
          coinsSpent: 10,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        await repo.savePendingJob(job);

        final AiChargeRecoveryResult result = await repo.recoverPendingJob(job);
        expect(result, isA<AiChargeRecovered>());
        expect(requests, <String>['GET /api/ai/charges/tx-legacy-1', 'POST /api/ai/generations']);
        expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
      },
    );
  });

  group('AiWallpaperTabPage 3G resilience & offline queue', () {
    Future<void> pumpStudio(
      WidgetTester tester, {
      required AiGenerationRepositoryImpl repository,
      required _ControllableConnectivity connectivity,
      required Future<dynamic> Function(String name, dynamic parameters) onCall,
    }) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final _MockCacheManager thumbCache = _MockCacheManager();
      final _MockCacheManager fullCache = _MockCacheManager();
      final StreamController<FileResponse> pendingImages = StreamController<FileResponse>.broadcast();
      addTearDown(pendingImages.close);
      when(
        () => thumbCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      ).thenAnswer((_) => pendingImages.stream);
      when(
        () => fullCache.getFileStream(
          any(),
          key: any(named: 'key'),
          headers: any(named: 'headers'),
          withProgress: any(named: 'withProgress'),
        ),
      ).thenAnswer((_) => pendingImages.stream);
      PrismImageCache.testOverride = thumbCache;
      PrismFullImageCache.testOverride = fullCache;
      OfflineAssetStore.testOverride = _MissOfflineAssetStore();
      await getIt.reset();
      AnalyticsRuntime.instance = FakeAppAnalytics();
      getIt.registerSingleton<ConnectivityService>(connectivity);
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
      functions.onCall = onCall;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'user-1'
        ..coins = 100
        ..loggedIn = true;
      CoinsService.instance.balanceNotifier.value = 100;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AiWallpaperTabPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('409 charge_in_progress recovers via GET /charges/{txId} without premature refund', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);

      int refundCalls = 0;
      int chargeStatusCalls = 0;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) async {
          if (request.method == 'POST' && request.url.path == '/api/ai/generations') {
            return http.Response(
              jsonEncode(<String, Object?>{'error': 'charge_in_progress', 'message': 'still running'}),
              409,
            );
          }
          if (request.method == 'GET' && request.url.path == '/api/ai/charges/tx-409-1') {
            chargeStatusCalls++;
            return http.Response(
              jsonEncode(<String, Object?>{'status': 'succeeded', 'result': _workerSuccessPayload}),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        chargePollDelays: const <Duration>[Duration.zero],
      );

      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'awardCoins') refundCalls++;
          return <String, Object>{
            'success': true,
            'changed': true,
            'currentBalance': 90,
            'delta': -10,
            'transactionId': 'tx-409-1',
          };
        },
      );

      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();

      expect(refundCalls, 0);
      expect(chargeStatusCalls, 1);
      expect(find.byType(AiResultView), findsOneWidget);
      expect(tester.widget<AiResultView>(find.byType(AiResultView)).record.id, 'gen-recovered-1');
    });

    testWidgets('SocketException leaves PendingAiJob persisted without refund and recovers on reconnect', (
      tester,
    ) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);

      int refundCalls = 0;
      bool serverReady = false;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) async {
          if (request.method == 'POST') {
            throw const SocketException('connection reset on 3G');
          }
          if (request.method == 'GET' && request.url.path == '/api/ai/charges/tx-sock-1') {
            if (!serverReady) {
              throw const SocketException('still offline');
            }
            return http.Response(
              jsonEncode(<String, Object?>{'status': 'succeeded', 'result': _workerSuccessPayload}),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        chargePollDelays: const <Duration>[],
      );

      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'awardCoins') refundCalls++;
          return <String, Object>{
            'success': true,
            'changed': true,
            'currentBalance': 90,
            'delta': -10,
            'transactionId': 'tx-sock-1',
          };
        },
      );

      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();

      // Must NOT refund while server status is unknown/still running, and must keep PendingAiJob on disk.
      expect(refundCalls, 0);
      expect(await repo.loadPendingJobs(userId: 'user-1'), hasLength(1));

      // Reconnect: automatically recovers and delivers the wallpaper into the UI.
      serverReady = true;
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(refundCalls, 0);
      expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
      expect(find.byType(AiResultView), findsOneWidget);
      expect(tester.widget<AiResultView>(find.byType(AiResultView)).record.id, 'gen-recovered-1');
    });

    testWidgets('offline Generate queues locally and auto-submits when connectivity returns', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);

      int spendCalls = 0;
      int generatePosts = 0;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) async {
          if (request.method == 'POST' && request.url.path == '/api/ai/generations') {
            generatePosts++;
            return http.Response(jsonEncode(_workerSuccessPayload), 200);
          }
          return http.Response('{}', 404);
        }),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
      );

      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'spendCoins') spendCalls++;
          return <String, Object>{
            'success': true,
            'changed': true,
            'currentBalance': 90,
            'delta': -10,
            'transactionId': 'tx-queue-1',
          };
        },
      );

      await tester.enterText(find.byType(TextField).first, 'Golden temple floating in clouds');
      await tester.pump();
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();

      // Offline tap queues locally without spending coins or posting.
      expect(spendCalls, 0);
      expect(generatePosts, 0);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), hasLength(1));
      expect(find.text('Golden temple floating in clouds'), findsWidgets);

      // Reconnect triggers automatic submission of the queued generation.
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(spendCalls, 1);
      expect(generatePosts, 1);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
      expect(find.byType(AiResultView), findsOneWidget);
      expect(tester.widget<AiResultView>(find.byType(AiResultView)).record.id, 'gen-recovered-1');
    });

    QueuedAiGeneration queuedItem(String id, {int createdAtMs = 1}) => QueuedAiGeneration(
      id: id,
      userId: 'user-1',
      prompt: 'Prompt of $id',
      stylePreset: AiStylePreset.nature,
      qualityTier: AiQualityTier.fast,
      targetSize: '1080x1920',
      createdAtMs: createdAtMs,
      remixOf: 'wall-$id',
      challengeId: 'challenge-$id',
      challengeTheme: 'Theme of $id',
    );

    /// Answers a spend the way the server does: the charge is named after the request id.
    Map<String, Object> charged(dynamic parameters) => <String, Object>{
      'success': true,
      'changed': true,
      'currentBalance': 90,
      'delta': -10,
      'transactionId': 'spend_user-1_${(parameters as Map)['requestId']}',
    };

    AiGenerationRepositoryImpl echoRepo(DurableJsonStore store, List<String> posts) =>
        AiGenerationRepositoryImpl.forTest(
          client: MockClient((http.Request request) async {
            if (request.method != 'POST') return http.Response('{}', 404);
            final String txId = (jsonDecode(request.body) as Map<String, dynamic>)['chargeTxId'] as String;
            posts.add(txId);
            return http.Response(
              jsonEncode(<String, Object?>{..._workerSuccessPayload, 'generationId': 'gen-of-$txId'}),
              200,
            );
          }),
          auth: _FakeAuth(),
          localStore: store,
        );

    testWidgets('one reconnect submits every queued request with its own remix and challenge', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      await repo.enqueueGeneration(queuedItem('queued-bbb', createdAtMs: 2));
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );

      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(posts, <String>['spend_user-1_queued-aaa', 'spend_user-1_queued-bbb']);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
      final Map<String, AiGenerationRecord> made = <String, AiGenerationRecord>{
        for (final AiGenerationRecord r in await repo.fetchLocalHistory(userId: 'user-1')) r.id: r,
      };
      for (final String id in <String>['queued-aaa', 'queued-bbb']) {
        final AiGenerationRecord? record = made['gen-of-spend_user-1_$id'];
        expect(record?.challengeId, 'challenge-$id');
        expect(record?.challengeTheme, 'Theme of $id');
        expect(record?.remixOf, 'wall-$id');
      }
    });

    testWidgets('a queued request stays queued when the balance is too low', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      int spends = 0;
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'spendCoins') spends++;
          return <String, Object>{
            'success': false,
            'changed': false,
            'insufficientBalance': true,
            'currentBalance': 1,
            'delta': 0,
          };
        },
      );

      connectivity.setOnline(true);
      await tester.pumpAndSettle();
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(posts, isEmpty);
      expect(spends, 1, reason: 'the same balance cannot pay the second time either');
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
      // Lets the coin and toast timers run out.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('a queued request that cannot be deleted is never charged under a second id', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_UndeletableQueueStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final Set<Object?> requestIds = <Object?>{};
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'spendCoins') requestIds.add((parameters as Map)['requestId']);
          return charged(parameters);
        },
      );

      connectivity.setOnline(true);
      await tester.pumpAndSettle();
      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect(requestIds, <Object?>{'queued-aaa'});
      expect(posts.toSet(), <String>{'spend_user-1_queued-aaa'});
    });

    testWidgets('a request whose refunded charge could not leave the queue is still made only once', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_FlakyDeleteQueueStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name != 'spendCoins' || (parameters as Map)['requestId'] != 'queued-aaa') return charged(parameters);
          return <String, Object>{
            'success': false,
            'changed': false,
            'currentBalance': 100,
            'delta': 0,
            'reason': 'spend_refunded',
            'transactionId': 'spend_user-1_queued-aaa',
          };
        },
      );

      for (int reconnect = 0; reconnect < 4; reconnect++) {
        connectivity.setOnline(true);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      }

      expect(posts.toSet(), hasLength(1), reason: 'one request, one charge, one wallpaper');
      expect(posts.single, isNot('spend_user-1_queued-aaa'));
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    testWidgets('a failing server never leaves a queued request charged without its refund', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (_) async => http.Response(jsonEncode(<String, Object?>{'error': 'provider_error', 'message': 'down'}), 502),
        ),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        providerRetryDelays: const <Duration>[],
        chargePollDelays: const <Duration>[],
      );
      for (int index = 1; index <= 7; index++) {
        await repo.enqueueGeneration(queuedItem('queued-00$index', createdAtMs: index));
      }
      final List<Object?> charges = <Object?>[];
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name == 'spendCoins') {
            charges.add('spend_user-1_${(parameters as Map)['requestId']}');
            return charged(parameters);
          }
          // The server gives back five failed charges a day (REFUND_MAX_PER_DAY in functions/src/coinsCallables.ts).
          if (name != 'awardCoins') return <String, Object>{};
          if (refunds.length >= 5) {
            return <String, Object>{
              'success': true,
              'changed': false,
              'currentBalance': 90,
              'delta': 0,
              'reason': 'refund_daily_limit',
            };
          }
          refunds.add((parameters as Map)['transactionId']);
          return <String, Object>{'success': true, 'changed': true, 'currentBalance': 100, 'delta': 10};
        },
      );

      connectivity.setOnline(true);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(charges, <Object?>['spend_user-1_queued-001'], reason: 'the queue waits after a failure');
      expect(refunds, charges, reason: 'every charge of a failed generation came back');
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), hasLength(6));
    });

    testWidgets('a queued request without a saved recovery record stays queued while the server works', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (_) async => http.Response(jsonEncode(<String, Object?>{'error': 'charge_in_progress'}), 409),
        ),
        auth: _FakeAuth(),
        localStore: _UnwritablePendingStore(),
        chargePollDelays: const <Duration>[],
      );
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );

      connectivity.setOnline(true);
      await tester.pumpAndSettle();

      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('a reconnect leaves a request that is still being sent alone', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);
      final Completer<http.Response> reply = Completer<http.Response>();
      int statusChecks = 0;
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) {
          if (request.method == 'POST') return reply.future;
          statusChecks++;
          return Future<http.Response>.value(
            http.Response(jsonEncode(<String, Object?>{'status': 'not_started'}), 200),
          );
        }),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        chargePollDelays: const <Duration>[],
      );
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(await repo.loadPendingJobs(userId: 'user-1'), hasLength(1));

      connectivity.setOnline(true);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(statusChecks, 0);

      reply.complete(http.Response(jsonEncode(_workerSuccessPayload), 200));
      await tester.pumpAndSettle();
      expect(find.byType(AiResultView), findsOneWidget);
      expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
    });

    /// Loses every answer to a spend until [answers] is true, as a dropped connection does.
    Future<dynamic> Function(String, dynamic) lossySpend({
      required bool Function() answers,
      required List<Object?> spends,
      required List<Object?> refunds,
    }) => (String name, dynamic parameters) async {
      final Map<Object?, Object?> data = parameters as Map<Object?, Object?>;
      if (name == 'spendCoins') {
        spends.add(data['requestId']);
        if (!answers()) throw FirebaseFunctionsException(code: 'unavailable', message: 'lost');
        return charged(parameters);
      }
      if (name != 'awardCoins') return <String, Object>{};
      refunds.add(data['transactionId']);
      return <String, Object>{'success': true, 'changed': true, 'currentBalance': 100, 'delta': 10};
    };

    Future<void> reconnect(WidgetTester tester, _ControllableConnectivity connectivity) async {
      connectivity.setOnline(true);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    testWidgets('a queued request keeps its charge id when the answer to the charge is lost', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      bool answers = false;
      final List<Object?> spends = <Object?>[];
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => answers, spends: spends, refunds: refunds),
      );

      await reconnect(tester, connectivity);
      expect(posts, isEmpty);
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
      expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);

      answers = true;
      await reconnect(tester, connectivity);
      expect(spends.toSet(), <Object?>{'queued-aaa'});
      expect(posts, <String>['spend_user-1_queued-aaa']);
      expect(refunds, isEmpty);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    testWidgets('cancelling a queued request that may be charged gives the coins back', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted());
      final List<Object?> spends = <Object?>[];
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: refunds),
      );

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Prompt of queued-aaa'), findsNothing);
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.cancelled, isTrue);

      await reconnect(tester, connectivity);
      expect(refunds, <Object?>['spend_user-1_queued-aaa']);
      expect(spends, isEmpty);
      expect(posts, isEmpty);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    testWidgets('a queued request whose old charge the server refuses is made on a new one', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<Object?> posts = <Object?>[];
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((http.Request request) async {
          final Object? txId = (jsonDecode(request.body) as Map<String, dynamic>)['chargeTxId'];
          posts.add(txId);
          return txId == 'spend_user-1_queued-aaa'
              ? http.Response(jsonEncode(<String, Object?>{'error': 'charge_invalid'}), 402)
              : http.Response(jsonEncode(_workerSuccessPayload), 200);
        }),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
      );
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted());
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: <Object?>[], refunds: refunds),
      );

      await reconnect(tester, connectivity);

      expect(posts, <Object?>['spend_user-1_queued-aaa', 'spend_user-1_queued-aaa-r1']);
      expect(refunds, <Object?>['spend_user-1_queued-aaa']);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
      expect(find.byType(AiResultView), findsOneWidget);
    });

    testWidgets('a request that is being cancelled is not sent by a reconnect', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final _HeldQueueDeleteStore store = _HeldQueueDeleteStore();
      final AiGenerationRepositoryImpl repo = echoRepo(store, posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final List<Object?> spends = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: <Object?>[]),
      );

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      // The delete is still waiting for the disk when the connection comes back.
      connectivity.setOnline(true);
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      store.release.complete();
      await reconnect(tester, connectivity);

      expect(spends, isEmpty, reason: 'a cancelled request is never charged');
      expect(posts, isEmpty);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    testWidgets('a refunded request that cannot be queued again tells the user', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (http.Request request) async => http.Response(jsonEncode(<String, Object?>{'error': 'charge_invalid'}), 402),
        ),
        auth: _FakeAuth(),
        localStore: _NoReplacementQueueStore(),
      );
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted());
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: <Object?>[], refunds: refunds),
      );
      final List<String> errors = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
        final Object? arguments = call.arguments;
        if (arguments is Map && arguments['msg'] != null) errors.add('${arguments['msg']}');
        return true;
      });

      await reconnect(tester, connectivity);

      expect(refunds, <Object?>['spend_user-1_queued-aaa']);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
      expect(errors, isNotEmpty, reason: 'the request is gone, so the user must hear of it');
    });

    testWidgets('leaving the page just before a queued request is sent keeps it on the same charge', (tester) async {
      final PrismLiveActivityHostApi originalApi = LiveActivityChannel.api;
      final bool Function() originalCheck = LiveActivityChannel.isSupportedPlatform;
      final _HeldLiveActivityApi activity = _HeldLiveActivityApi();
      LiveActivityChannel.api = activity;
      LiveActivityChannel.isSupportedPlatform = () => true;
      addTearDown(() {
        LiveActivityChannel.api = originalApi;
        LiveActivityChannel.isSupportedPlatform = originalCheck;
      });
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: <Object?>[], refunds: refunds),
      );
      connectivity.setOnline(true);
      for (int i = 0; i < 10 && activity.starts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(activity.starts, 1);

      await tester.pumpWidget(const SizedBox());
      activity.reply.complete(null);
      await tester.pump(const Duration(seconds: 3));

      final QueuedAiGeneration kept = (await repo.loadQueuedGenerations(userId: 'user-1')).single;
      expect(kept.id, 'queued-aaa');
      expect(kept.chargeStarted, isTrue);
      expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
      expect(posts, isEmpty);
      expect(refunds, isEmpty, reason: 'the next try uses this charge');
    });

    testWidgets('a cancelled request with a saved recovery record is refunded and never sent', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      // Its charge status answers 404, as the old worker does, so a recovery would send the generation.
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      await repo.enqueueGeneration(
        queuedItem('queued-aaa').withChargeStarted().asCancelled(atMs: DateTime.now().millisecondsSinceEpoch),
      );
      await repo.savePendingJob(
        const PendingAiJob(
          userId: 'user-1',
          chargeTxId: 'spend_user-1_queued-aaa',
          prompt: 'Prompt of queued-aaa',
          stylePreset: AiStylePreset.nature,
          qualityTier: AiQualityTier.fast,
          targetSize: '1080x1920',
          chargeMode: AiChargeMode.coinSpend,
          coinsSpent: 10,
          createdAtMs: 1,
          operationId: 'queued-aaa',
        ),
      );
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: <Object?>[], refunds: refunds),
      );

      await reconnect(tester, connectivity);

      expect(posts, isEmpty);
      expect(refunds, <Object?>['spend_user-1_queued-aaa']);
      expect(await repo.loadPendingJobs(userId: 'user-1'), isEmpty);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    testWidgets('a charge that lands after its cancel is still refunded', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), <String>[]);
      final int now = DateTime.now().millisecondsSinceEpoch;
      final int longAgo = now - const Duration(minutes: 11).inMilliseconds;
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted().asCancelled(atMs: now));
      await repo.enqueueGeneration(queuedItem('queued-old').withChargeStarted().asCancelled(atMs: longAgo));
      bool landed = false;
      final List<Object?> refunded = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async {
          if (name != 'awardCoins') return <String, Object>{};
          final Object? txId = (parameters as Map)['transactionId'];
          if (!landed) throw FirebaseFunctionsException(code: 'failed-precondition', message: 'No refundable spend.');
          refunded.add(txId);
          return <String, Object>{'success': true, 'changed': true, 'currentBalance': 100, 'delta': 10};
        },
      );

      await reconnect(tester, connectivity);
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).map((QueuedAiGeneration item) => item.id), <String>[
        'queued-aaa',
      ], reason: 'no charge can still arrive for the old one');

      landed = true;
      await reconnect(tester, connectivity);
      expect(refunded, <Object?>['spend_user-1_queued-aaa']);
      expect(await repo.loadQueuedGenerations(userId: 'user-1'), isEmpty);
    });

    PendingAiJob pendingOf(String id) => PendingAiJob(
      userId: 'user-1',
      chargeTxId: 'spend_user-1_$id',
      prompt: 'Prompt of $id',
      stylePreset: AiStylePreset.nature,
      qualityTier: AiQualityTier.fast,
      targetSize: '1080x1920',
      chargeMode: AiChargeMode.coinSpend,
      coinsSpent: 10,
      createdAtMs: 1,
      operationId: id,
    );

    test('a repeated recovery keeps the saved submission of the wallpaper', () async {
      final FakeFirestoreClient firestore = FakeFirestoreClient();
      getIt.registerSingleton<FirestoreClient>(firestore);
      for (final bool legacyWorker in <bool>[false, true]) {
        final _MemoryDurableStore store = _MemoryDurableStore();
        final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
          client: MockClient((http.Request request) async {
            if (request.method == 'POST') return http.Response(jsonEncode(_workerSuccessPayload), 200);
            return legacyWorker
                ? http.Response('{}', 404)
                : http.Response(
                    jsonEncode(<String, Object?>{'status': 'succeeded', 'result': _workerSuccessPayload}),
                    200,
                  );
          }),
          auth: _FakeAuth(),
          localStore: store,
          chargePollDelays: const <Duration>[],
        );
        await repo.saveHistoryRecord(
          _sampleRecord(
            id: 'gen-recovered-1',
          ).copyWith(submittedWallId: 'wall-9', submittedAt: DateTime.utc(2026, 10, 18), status: 'submitted'),
        );

        final AiChargeRecoveryResult result = await repo.recoverPendingJob(pendingOf('job-1'));

        final AiGenerationRecord record = (result as AiChargeRecovered).record;
        expect(record.submittedWallId, 'wall-9', reason: 'legacy worker: $legacyWorker');
        expect(record.submittedAt?.toUtc(), DateTime.utc(2026, 10, 18));
        expect(record.status, 'submitted');
        expect(store.records['history/user-1/gen-recovered-1']?['submittedWallId'], 'wall-9');
        expect(firestore.writes.last.data?['submittedWallId'], 'wall-9');
      }
    });

    testWidgets('a repeat of a refunded request leaves its cancelled replacement cancelled', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final List<String> posts = <String>[];
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), posts);
      final int now = DateTime.now().millisecondsSinceEpoch;
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted());
      await repo.enqueueGeneration(queuedItem('queued-aaa-r1').withChargeStarted().asCancelled(atMs: now));
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => name == 'spendCoins'
            ? <String, Object>{
                'success': false,
                'changed': false,
                'currentBalance': 100,
                'delta': 0,
                'reason': 'spend_refunded',
              }
            : <String, Object>{
                'success': true,
                'changed': false,
                'currentBalance': 100,
                'delta': 0,
                'reason': 'refund_evidence_unavailable',
              },
      );

      await reconnect(tester, connectivity);

      final QueuedAiGeneration left = (await repo.loadQueuedGenerations(userId: 'user-1')).single;
      expect(left.id, 'queued-aaa-r1');
      expect(left.cancelled, isTrue);
      expect(posts, isEmpty);
    });

    testWidgets('a failed recovery stops the queue for that pass', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response(jsonEncode(<String, Object?>{'status': 'failed'}), 200)),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        chargePollDelays: const <Duration>[],
      );
      await repo.savePendingJob(pendingOf('job-1'));
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final List<Object?> spends = <Object?>[];
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: refunds),
      );

      await reconnect(tester, connectivity);

      expect(refunds, <Object?>['spend_user-1_job-1']);
      expect(spends, isEmpty);
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
    });

    test('a replayed variation keeps the style and quality of its job when the parent is missing', () async {
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (http.Request request) async => request.method == 'POST'
              ? http.Response(jsonEncode(_workerSuccessPayload), 200)
              : http.Response('{}', 404),
        ),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        chargePollDelays: const <Duration>[],
      );

      final AiChargeRecoveryResult result = await repo.recoverPendingJob(
        const PendingAiJob(
          userId: 'user-1',
          chargeTxId: 'tx-variation',
          prompt: 'warmer',
          stylePreset: AiStylePreset.ukiyoE,
          qualityTier: AiQualityTier.quality,
          targetSize: '1080x1920',
          chargeMode: AiChargeMode.coinSpend,
          coinsSpent: 10,
          createdAtMs: 1,
          parentGenerationId: 'gen-missing',
        ),
      );

      final AiGenerationRecord record = (result as AiChargeRecovered).record;
      expect(record.stylePreset, AiStylePreset.ukiyoE);
      expect(record.qualityTier, AiQualityTier.quality);
    });

    testWidgets('a failed manual generation does not start the queue', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (_) async => http.Response(jsonEncode(<String, Object?>{'error': 'provider_error', 'message': 'down'}), 502),
        ),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        providerRetryDelays: const <Duration>[],
        chargePollDelays: const <Duration>[],
      );
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final List<Object?> spends = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: <Object?>[]),
      );

      // Online for the tap only: no connection event, so nothing but the manual generation can start the queue.
      connectivity.online = true;
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(spends, hasLength(1));
      expect(spends, isNot(contains('queued-aaa')));
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
    });

    testWidgets('an account that signs in while a charge is prepared does not pay for it', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final _HeldMarkerStore store = _HeldMarkerStore();
      final AiGenerationRepositoryImpl repo = echoRepo(store, <String>[]);
      await repo.enqueueGeneration(queuedItem('queued-aaa'));
      final List<Object?> spends = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: <Object?>[]),
      );
      connectivity.setOnline(true);
      for (int i = 0; i < 10 && !store.started; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(store.started, isTrue);

      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'user-2'
        ..coins = 100
        ..loggedIn = true;
      store.release.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(spends, isEmpty);
      expect((await repo.loadQueuedGenerations(userId: 'user-1')).single.id, 'queued-aaa');
    });

    testWidgets('a restored request that fails at the provider is not charged again at once', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: false);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient(
          (_) async => http.Response(jsonEncode(<String, Object?>{'error': 'provider_error', 'message': 'down'}), 502),
        ),
        auth: _FakeAuth(),
        localStore: _MemoryDurableStore(),
        providerRetryDelays: const <Duration>[],
        chargePollDelays: const <Duration>[],
      );
      await repo.enqueueGeneration(queuedItem('queued-aaa').withChargeStarted());
      final List<Object?> spends = <Object?>[];
      final List<Object?> refunds = <Object?>[];
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: lossySpend(answers: () => true, spends: spends, refunds: refunds),
      );

      await reconnect(tester, connectivity);

      expect(spends, <Object?>['queued-aaa']);
      expect(refunds, <Object?>['spend_user-1_queued-aaa']);
    });

    testWidgets('Duo turned on and off while the saved draft loads stays off', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);
      final _SlowDraftStore store = _SlowDraftStore();
      final AiGenerationRepositoryImpl repo = echoRepo(store, <String>[]);
      await repo.saveComposeDraft(
        userId: 'user-1',
        draft: const AiComposeDraft(
          prompt: 'Saved prompt',
          stylePreset: AiStylePreset.ukiyoE,
          qualityTier: AiQualityTier.balanced,
          duoReveal: true,
        ),
      );
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );
      final Finder duo = find.byType(Switch);
      for (int tap = 0; tap < 2; tap++) {
        await tester.ensureVisible(duo.first);
        await tester.tap(duo.first);
        await tester.pumpAndSettle();
      }

      store.release.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final AiComposeDraft? draft = await repo.loadComposeDraft(userId: 'user-1');
      expect(draft?.duoReveal, isFalse);
      expect(draft?.qualityTier, AiQualityTier.balanced, reason: 'an untouched field is restored');
    });

    testWidgets('a quality picked while the saved draft loads is kept', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);
      final _SlowDraftStore store = _SlowDraftStore();
      final AiGenerationRepositoryImpl repo = echoRepo(store, <String>[]);
      await repo.saveComposeDraft(
        userId: 'user-1',
        draft: const AiComposeDraft(
          prompt: 'Saved prompt',
          stylePreset: AiStylePreset.ukiyoE,
          qualityTier: AiQualityTier.balanced,
        ),
      );
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );
      final Finder tier = find.text('Quality').last;
      await tester.ensureVisible(tier);
      await tester.tap(tier);
      await tester.pump();

      store.release.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final AiComposeDraft? draft = await repo.loadComposeDraft(userId: 'user-1');
      expect(draft?.qualityTier, AiQualityTier.quality, reason: 'the pick made while loading wins');
      expect(draft?.stylePreset, AiStylePreset.ukiyoE, reason: 'an untouched field is restored');
      expect(draft?.prompt, 'Saved prompt');
    });

    testWidgets('a quality change right after typing still saves the prompt', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);
      final AiGenerationRepositoryImpl repo = echoRepo(_MemoryDurableStore(), <String>[]);
      await pumpStudio(
        tester,
        repository: repo,
        connectivity: connectivity,
        onCall: (String name, dynamic parameters) async => charged(parameters),
      );

      await tester.enterText(find.byType(TextField).first, 'Paper boats at dusk');
      await tester.pump(const Duration(milliseconds: 100));
      final Finder tier = find.text('Quality').last;
      await tester.ensureVisible(tier);
      await tester.tap(tier);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));

      expect(await repo.loadPrompt(userId: 'user-1'), 'Paper boats at dusk');
      final AiComposeDraft? draft = await repo.loadComposeDraft(userId: 'user-1');
      expect(draft?.prompt, 'Paper boats at dusk');
      expect(draft?.qualityTier, AiQualityTier.quality);
    });

    test('AiComposeDraft round-trips prompt, style, tier, duo fields and remix seed', () async {
      final Directory dir = await Directory.systemTemp.createTemp('ai-compose-draft-');
      addTearDown(() => dir.delete(recursive: true));
      getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());

      final AiGenerationRepositoryImpl repo = AiGenerationRepositoryImpl.forTest(
        client: MockClient((_) async => http.Response('{}', 200)),
        auth: _FakeAuth(),
        localStore: DurableJsonStore('ai_compose_draft', directory: dir),
      );
      const AiComposeDraft draft = AiComposeDraft(
        prompt: 'Emerald forest',
        stylePreset: AiStylePreset.ukiyoE,
        qualityTier: AiQualityTier.quality,
        duoReveal: true,
        foldedPrompt: 'Closed lantern',
        revealedPrompt: 'Open paper dragon',
        remixSeed: AiRemixSeed(
          wallDocId: 'orig-99',
          title: 'Lantern',
          creatorName: 'Kai',
          thumbnailUrl: 'https://cdn/t.webp',
          prompt: 'Lantern night',
          sourceType: RemixSourceType.user,
          style: AiStylePreset.ukiyoE,
          model: 'z-image',
        ),
      );

      await repo.saveComposeDraft(userId: 'user-1', draft: draft);
      final AiComposeDraft? restored = await repo.loadComposeDraft(userId: 'user-1');

      expect(restored, isNotNull);
      expect(restored!.prompt, 'Emerald forest');
      expect(restored.stylePreset, AiStylePreset.ukiyoE);
      expect(restored.qualityTier, AiQualityTier.quality);
      expect(restored.duoReveal, isTrue);
      expect(restored.foldedPrompt, 'Closed lantern');
      expect(restored.revealedPrompt, 'Open paper dragon');
      expect(restored.remixSeed?.wallDocId, 'orig-99');
      expect(restored.remixSeed?.style, AiStylePreset.ukiyoE);
    });
  });

  group('PhotoWallpaperPage reconnect and backoff auto-poll recovery', () {
    testWidgets('auto-polls inProgress pending photo job on backoff and recovers without manual tap', (tester) async {
      final _ControllableConnectivity connectivity = _ControllableConnectivity(online: true);
      addTearDown(connectivity.dispose);
      getIt.registerSingleton<ConnectivityService>(connectivity);
      AnalyticsRuntime.instance = FakeAppAnalytics();
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'user-1'
        ..loggedIn = true;

      int lookups = 0;
      String? pendingJson = jsonEncode(<Object?>[
        const PendingPhotoJob(
          userId: 'user-1',
          requestId: 'req-poll-1',
          mode: PhotoJobMode.extend,
          target: PhotoJobTarget.phone,
        ).toJson(),
      ]);

      final PhotoWallpaperRepository repo = PhotoWallpaperRepository(
        () async => null,
        (_) async => const PhotoSize(1080, 1920),
        (bytes, _) async => bytes,
        (_) async => <String, Object?>{'state': 'running'},
        (_) async {
          lookups++;
          if (lookups == 1) {
            return <String, Object?>{'state': 'running'};
          }
          return <String, Object?>{
            'jobId': 'pj_auto_1',
            'state': 'succeeded',
            'imageUrl': 'https://example.com/photo-done.jpg',
            'width': 1080,
            'height': 2340,
            'watermarked': false,
          };
        },
        () async => pendingJson,
        (String? next) async => pendingJson = next,
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PhotoWallpaperPage(
            repository: repo,
            isPro: true,
            screenSize: const PhotoSize(1080, 2340),
            recoveryPollDelays: const <Duration>[Duration(milliseconds: 50)],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(lookups, 1);

      // Advance past the 50ms backoff timer: auto-poll runs and resolves the job automatically.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 50));

      expect(lookups, 2);
      expect(pendingJson, isNull);
    });
  });
}
