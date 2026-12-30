import 'dart:async';
import 'dart:io';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:async_wallpaper/pigeon_impl_api.dart' as wallpaper_api;
// ignore: implementation_imports
import 'package:async_wallpaper/src/wallpaper_client.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/profile_user_fixture.dart';

class _HistoryBatch implements FirestoreBatch {
  _HistoryBatch(this.ops);
  final List<String> ops;
  @override
  void addDoc(String collection, Map<String, dynamic> data) => throw UnimplementedError();
  @override
  void deleteDoc(String collection, String id) => ops.add('delete:$collection/$id');
  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) => ops.add('set:$collection/$id');
  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) => throw UnimplementedError();
}

class _HistoryFirestore extends Fake implements FirestoreClient {
  final List<String> ops = <String>[];
  Completer<void>? gate;

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) async {
    await action(_HistoryBatch(ops));
    await gate?.future;
  }
}

class _GatedClient extends _FakeClient {
  _GatedClient({this.status = aw.WallpaperOperationStatus.applied, this.errorCode})
    : super(const <aw.WallpaperOperationStatus>[]);

  final aw.WallpaperOperationStatus status;
  final String? errorCode;
  final Completer<void> started = Completer<void>();
  final Completer<void> finish = Completer<void>();

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    started.complete();
    await finish.future;
    return aw.WallpaperOperationResult(status: status, requestedTarget: request.target, errorCode: errorCode);
  }
}

final AppLocalizationsEn _l10n = AppLocalizationsEn();

class _MockCacheManager extends Mock implements BaseCacheManager {}

class _MockDownloadedWallIndex extends Mock implements DownloadedWallIndex {}

aw.WallpaperOperationResult _result(
  aw.WallpaperOperationStatus status, {
  String? code,
  aw.WallpaperTargetStatus? home,
  aw.WallpaperTargetStatus? lock,
  aw.WallpaperTarget target = aw.WallpaperTarget.home,
}) => aw.WallpaperOperationResult(
  status: status,
  requestedTarget: target,
  errorCode: code,
  home: home == null ? null : aw.WallpaperTargetResult(status: home),
  lock: lock == null ? null : aw.WallpaperTargetResult(status: lock),
);

/// Answers each apply call with the next prepared result.
class _ResultClient extends _FakeClient {
  _ResultClient(this.prepared) : super(const <aw.WallpaperOperationStatus>[]);

  final List<aw.WallpaperOperationResult> prepared;

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    return prepared[(requests.length - 1).clamp(0, prepared.length - 1)];
  }
}

class _FakeClient implements WallpaperClient {
  @override
  Future<aw.LiveWallpaperScreens> getLiveWallpaperScreens() async => const aw.LiveWallpaperScreens();

  _FakeClient(this.results);

  final List<aw.WallpaperOperationStatus> results;
  final List<aw.StaticWallpaperRequest> requests = <aw.StaticWallpaperRequest>[];

  @override
  Future<aw.WallpaperCapabilities> getCapabilities() async => const aw.WallpaperCapabilities();

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) async {
    requests.add(request);
    final aw.WallpaperOperationStatus status = results[(requests.length - 1).clamp(0, results.length - 1)];
    return aw.WallpaperOperationResult(
      status: status,
      requestedTarget: request.target,
      errorCode: status == aw.WallpaperOperationStatus.failed ? 'boom' : null,
    );
  }

  @override
  Future<aw.WallpaperOperationResult> prepareVideoWallpaper(aw.VideoWallpaperRequest request) =>
      throw UnimplementedError();

  @override
  Future<aw.WallpaperOperationResult> openLiveWallpaperPreview(aw.VideoWallpaperRequest request) =>
      throw UnimplementedError();

  @override
  Future<aw.WallpaperOperationResult> applyOpenGlWallpaper(aw.OpenGlLiveWallpaperRequest request) =>
      throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.async_wallpaper.WallpaperApi.applyWallpaper',
    wallpaper_api.WallpaperApi.pigeonChannelCodec,
  );
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late OfflineAssetFixture assets;

  setUp(() async {
    app_state.prismUser = profileUser();
    assets = await OfflineAssetFixture.create();
    assets.install();
  });

  tearDown(() => assets.dispose());
  tearDown(() => app_state.prismUser = profileUser(loggedIn: false));
  tearDown(() => messenger.setMockDecodedMessageHandler<Object?>(channel, null));

  test('a guest with local premium cannot resolve or apply even a local wallpaper', () async {
    app_state.prismUser = profileUser(loggedIn: false, premium: true);
    final client = _FakeClient(<aw.WallpaperOperationStatus>[aw.WallpaperOperationStatus.applied]);
    aw.AsyncWallpaper.debugSetClient(client);
    addTearDown(aw.AsyncWallpaper.debugResetClient);

    final result = await WallpaperService.setWallpaper('/guest-local.png', WallpaperTarget.home);

    expect(result.status, WallpaperSetStatus.cancelled);
    expect(client.requests, isEmpty);
    verifyNever(() => assets.cacheManager.getSingleFile(any()));
  });

  test('a local-only cache miss reports unavailable without a network request', () async {
    const String source = 'https://example.test/not-saved.jpg';
    when(() => assets.cacheManager.getFileFromCache(source)).thenAnswer((_) async => null);

    await expectLater(
      WallpaperService.resolveToLocalFile(source, allowNetwork: false),
      throwsA(isA<OfflineAssetUnavailableException>()),
    );

    verifyNever(() => assets.cacheManager.getSingleFile(any()));
  });

  test('an unavailable original fails before any native wallpaper action', () async {
    const String source = 'https://example.test/not-saved.jpg';
    when(() => assets.cacheManager.getFileFromCache(source)).thenAnswer((_) async => null);
    when(() => assets.cacheManager.getSingleFile(source)).thenAnswer((_) async {
      throw const OfflineAssetUnavailableException(source);
    });
    final _FakeClient client = _FakeClient(<aw.WallpaperOperationStatus>[aw.WallpaperOperationStatus.applied]);
    aw.AsyncWallpaper.debugSetClient(client);
    addTearDown(aw.AsyncWallpaper.debugResetClient);

    final WallpaperSetResult result = await WallpaperService.setWallpaper(
      source,
      WallpaperTarget.home,
      recordHistory: false,
    );

    expect(result.isFailure, isTrue);
    expect(result.localizedMessage(_l10n), _l10n.coreWallpaperOfflineUnavailable);
    expect(result.errorCode, 'offline_unavailable');
    expect(client.requests, isEmpty);
  });

  test('a network socket failure reports offline availability before any native action', () async {
    const String source = 'https://example.test/socket-failure.jpg';
    when(() => assets.cacheManager.getFileFromCache(source)).thenAnswer((_) async => null);
    when(() => assets.cacheManager.getSingleFile(source)).thenThrow(const SocketException('Network is unreachable'));
    final _FakeClient client = _FakeClient(<aw.WallpaperOperationStatus>[aw.WallpaperOperationStatus.applied]);
    aw.AsyncWallpaper.debugSetClient(client);
    addTearDown(aw.AsyncWallpaper.debugResetClient);

    final WallpaperSetResult result = await WallpaperService.setWallpaper(
      source,
      WallpaperTarget.home,
      recordHistory: false,
    );

    expect(result.localizedMessage(_l10n), _l10n.coreWallpaperOfflineUnavailable);
    expect(result.errorCode, 'offline_unavailable');
    expect(client.requests, isEmpty);
  });

  test('a corrupt original is not reported as an offline availability failure', () async {
    const String source = 'https://example.test/corrupt.jpg';
    when(() => assets.cacheManager.getFileFromCache(source)).thenAnswer((_) async => null);
    when(() => assets.cacheManager.getSingleFile(source)).thenThrow(const FormatException('Invalid image'));
    final _FakeClient client = _FakeClient(<aw.WallpaperOperationStatus>[aw.WallpaperOperationStatus.applied]);
    aw.AsyncWallpaper.debugSetClient(client);
    addTearDown(aw.AsyncWallpaper.debugResetClient);

    final WallpaperSetResult result = await WallpaperService.setWallpaper(
      source,
      WallpaperTarget.home,
      recordHistory: false,
    );

    expect(result.localizedMessage(_l10n), _l10n.coreWallpaperErrorGeneric);
    expect(result.errorCode, 'load_failed');
    expect(client.requests, isEmpty);
  });

  group('prewarm', () {
    late List<aw.StaticWallpaperRequest> prepared;

    late _FakeClient client;

    setUp(() {
      prepared = <aw.StaticWallpaperRequest>[];
      client = _FakeClient(<aw.WallpaperOperationStatus>[aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);
      aw.AsyncWallpaper.debugSetPrewarmHandler((request) async {
        prepared.add(request);
        return true;
      });
    });
    tearDown(aw.AsyncWallpaper.debugResetClient);

    test('prepares the same file and crop that the set uses', () async {
      final File image = await assets.createImage('prewarm.png');

      await WallpaperService.prewarm(image.uri.toString());
      await WallpaperService.setWallpaper(image.uri.toString(), WallpaperTarget.home, recordHistory: false);

      expect(prepared.single.source.filePath, client.requests.single.source.filePath);
      expect(prepared.single.scaleMode, client.requests.single.scaleMode);
      expect(prepared.single.strategy, client.requests.single.strategy);
    });

    test('does nothing for a picture that is not on the phone, and never downloads it', () async {
      const String source = 'https://example.test/not-saved.jpg';
      when(() => assets.cacheManager.getFileFromCache(source)).thenAnswer((_) async => null);

      await WallpaperService.prewarm(source, wallpaperId: 'web', wallpaperSource: WallpaperSource.wallhaven);

      expect(prepared, isEmpty);
      verifyNever(() => assets.cacheManager.getSingleFile(any()));
    });

    test('uses the kept original of a Prism wall, never the cached picture of its link', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final WallpaperHistoryStore history = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(history);
      addTearDown(getIt.reset);

      const String link = 'https://example.test/prism-preview.jpg';
      // The link itself is cached, as after a preview. Only the kept original may be prepared.
      when(() => assets.cacheManager.getFileFromCache('prism:wall-prewarm')).thenAnswer((_) async => null);
      await WallpaperService.prewarm(link, wallpaperId: 'wall-prewarm', wallpaperSource: WallpaperSource.prism);
      expect(prepared, isEmpty);

      final File image = await assets.createImage('prism-original.png');
      final File kept = await OfflineAssetStore.instance.retain('prism:wall-prewarm', file: image);
      await history.record(
        AppliedWallpaper(
          id: 'kept-1',
          source: WallpaperSource.prism.wireValue,
          wallpaperId: 'wall-prewarm',
          originalIdentity: 'prism:wall-prewarm',
          thumbnailUrl: '',
          fullUrl: kept.path,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2026),
        ),
      );
      await WallpaperService.prewarm(link, wallpaperId: 'wall-prewarm', wallpaperSource: WallpaperSource.prism);
      expect(prepared.single.source.filePath, kept.path);
    });

    test('never prepares a kept Prism original for another account or a signed-out user', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final WallpaperHistoryStore history = WallpaperHistoryStore(settings);
      getIt.registerSingleton<WallpaperHistoryStore>(history);
      addTearDown(getIt.reset);

      app_state.prismUser = profileUser(id: 'owner-a');
      final File image = await assets.createImage('paid-original.png');
      final File kept = await OfflineAssetStore.instance.retain('prism:wall-paid', file: image);
      await history.record(
        AppliedWallpaper(
          id: 'paid-1',
          source: WallpaperSource.prism.wireValue,
          wallpaperId: 'wall-paid',
          originalIdentity: 'prism:wall-paid',
          thumbnailUrl: '',
          fullUrl: kept.path,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2026),
        ),
      );

      // Signed-out user must not touch the kept paid original.
      app_state.prismUser = profileUser(loggedIn: false);
      await WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-paid',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared, isEmpty);

      // A different signed-in account must not touch the first account's kept paid original.
      app_state.prismUser = profileUser(id: 'owner-b');
      await WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-paid',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared, isEmpty);

      // The original owner still prepares the kept file.
      app_state.prismUser = profileUser(id: 'owner-a');
      await WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-paid',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared.single.source.filePath, kept.path);
    });

    test('stops preparing when the account changes while the file lookup is in flight', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final WallpaperHistoryStore history = WallpaperHistoryStore(settings);
      final _MockDownloadedWallIndex downloads = _MockDownloadedWallIndex();
      getIt.registerSingleton<WallpaperHistoryStore>(history);
      getIt.registerSingleton<DownloadedWallIndex>(downloads);
      addTearDown(getIt.reset);

      app_state.prismUser = profileUser(id: 'owner-a');
      final File image = await assets.createImage('switch-original.png');
      final File kept = await OfflineAssetStore.instance.retain('prism:wall-switch', file: image);
      await history.record(
        AppliedWallpaper(
          id: 'switch-1',
          source: WallpaperSource.prism.wireValue,
          wallpaperId: 'wall-switch',
          originalIdentity: 'prism:wall-switch',
          thumbnailUrl: '',
          fullUrl: kept.path,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2026),
        ),
      );

      // Account switches while DownloadedWallIndex is awaiting; must not fall through to OfflineAssetStore.
      final Completer<File?> gate = Completer<File?>();
      when(
        () => downloads.localFileForIdentity(id: 'wall-switch', source: WallpaperSource.prism),
      ).thenAnswer((_) => gate.future);
      final Future<void> pendingSwitch = WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-switch',
        wallpaperSource: WallpaperSource.prism,
      );
      app_state.prismUser = profileUser(id: 'owner-b');
      gate.complete(null);
      await pendingSwitch;
      expect(prepared, isEmpty);

      // Sign-out and return to the same account during resolve also cancels prewarm.
      app_state.prismUser = profileUser(id: 'owner-a');
      OfflineAssetStore.testOverride = _SwitchOnResolveStore(
        directory: assets.directory,
        onResolve: () {
          WallpaperService.invalidatePendingHistoryWrites();
          app_state.prismUser = profileUser(id: 'owner-a');
          return image;
        },
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      await WallpaperService.prewarm(image.path);
      expect(prepared, isEmpty);
    });

    test('verifies and normalizes a downloaded Prism original and skips a corrupt one', () async {
      final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
      final WallpaperHistoryStore history = WallpaperHistoryStore(settings);
      final _MockDownloadedWallIndex downloads = _MockDownloadedWallIndex();
      getIt.registerSingleton<WallpaperHistoryStore>(history);
      getIt.registerSingleton<DownloadedWallIndex>(downloads);
      addTearDown(getIt.reset);

      // A valid downloaded original with repeated separator is normalized to match setWallpaper.
      final File valid = await assets.createImage('dl-prism.png');
      final String normalizedPath = valid.path.replaceFirst('/images/', '/images/0/');
      final String rawPath = valid.path.replaceFirst('/images/', '/images/0//');
      await Directory('${assets.directory.path}/images/0').create(recursive: true);
      await valid.copy(normalizedPath);
      when(
        () => downloads.localFileForIdentity(id: 'wall-dl', source: WallpaperSource.prism),
      ).thenAnswer((_) async => File(rawPath));
      await WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-dl',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared.single.source.filePath, normalizedPath);

      // A 0-byte or corrupt downloaded file is skipped and does not fall back to a retained copy.
      prepared.clear();
      final File corrupt = File('${assets.directory.path}/images/corrupt-dl.png')..writeAsBytesSync(<int>[]);
      when(() => assets.cacheManager.getFileFromCache(corrupt.path)).thenAnswer((_) async => null);
      final File kept = await OfflineAssetStore.instance.retain('prism:wall-corrupt', file: valid);
      await history.record(
        AppliedWallpaper(
          id: 'corrupt-1',
          source: WallpaperSource.prism.wireValue,
          wallpaperId: 'wall-corrupt',
          originalIdentity: 'prism:wall-corrupt',
          thumbnailUrl: '',
          fullUrl: kept.path,
          target: WallpaperTarget.home.name,
          appliedAt: DateTime(2026),
        ),
      );
      when(
        () => downloads.localFileForIdentity(id: 'wall-corrupt', source: WallpaperSource.prism),
      ).thenAnswer((_) async => corrupt);
      await WallpaperService.prewarm(
        'https://example.test/prism-preview.jpg',
        wallpaperId: 'wall-corrupt',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared, isEmpty);
    });

    test('prepares an unlocked Drop wall and a Prism Place wall from cache without downloading', () async {
      addTearDown(CoinsService.instance.resetSession);
      const String dropUrl = 'https://example.test/drop-wall.jpg';
      final File dropFile = await assets.createImage('drop.png');
      final File dropRetained = await OfflineAssetStore.instance.retain(dropUrl, file: dropFile);
      when(() => assets.cacheManager.getFileFromCache('prism:drop-1')).thenAnswer((_) async => null);
      CoinsService.instance.setDropUnlocksForTest(<String, DropUnlock>{
        'drop-1': const DropUnlock(wallId: 'drop-1', weekKey: '2026-W01', url: dropUrl),
      });

      await WallpaperService.prewarm(dropUrl, wallpaperId: 'drop-1', wallpaperSource: WallpaperSource.prism);
      await WallpaperService.setWallpaper(
        dropUrl,
        WallpaperTarget.home,
        recordHistory: false,
        wallpaperId: 'drop-1',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared.single.source.filePath, dropRetained.path);
      expect(prepared.single.source.filePath, client.requests.single.source.filePath);
      verifyNever(() => assets.cacheManager.getSingleFile(any()));

      prepared.clear();
      client.requests.clear();
      const String placeUrl = 'https://example.test/place-tokyo.jpg';
      final File placeFile = await assets.createImage('place.png');
      final File placeRetained = await OfflineAssetStore.instance.retain(placeUrl, file: placeFile);
      when(() => assets.cacheManager.getFileFromCache('prism:placewall:tokyo')).thenAnswer((_) async => null);

      await WallpaperService.prewarm(placeUrl, wallpaperId: 'placewall:tokyo', wallpaperSource: WallpaperSource.prism);
      await WallpaperService.setWallpaper(
        placeUrl,
        WallpaperTarget.home,
        recordHistory: false,
        wallpaperId: 'placewall:tokyo',
        wallpaperSource: WallpaperSource.prism,
      );
      expect(prepared.single.source.filePath, placeRetained.path);
      expect(prepared.single.source.filePath, client.requests.single.source.filePath);
      verifyNever(() => assets.cacheManager.getSingleFile(any()));
    });

    test('does nothing on iOS and does nothing for a deleted local file', () async {
      final File image = await assets.createImage('ios-or-deleted.png');
      when(() => assets.cacheManager.getFileFromCache(image.path)).thenAnswer((_) async => null);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await WallpaperService.prewarm(image.path);
      expect(prepared, isEmpty);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await image.delete();
      await WallpaperService.prewarm(image.path);
      expect(prepared, isEmpty);
    });

    test('a failure stays silent', () async {
      final File image = await assets.createImage('prewarm-fails.png');
      aw.AsyncWallpaper.debugSetPrewarmHandler((_) => throw StateError('no codec'));
      await WallpaperService.prewarm(image.path);
    });
  });

  test('resolves stale cached originals locally without requesting the network', () async {
    final Directory root = Directory.systemTemp.createTempSync('wallpaper-resolver-test-');
    const MethodChannel pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => root.path,
    );
    late String cachedPath;
    addTearDown(() async {
      await root.delete(recursive: true);
      OfflineAssetStore.testOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathProvider, null);
    });
    const String source = 'https://example.test/stale-wallpaper.jpg';
    final File stale = File('${root.path}/stale.jpg');
    await stale.writeAsBytes(await (await assets.createImage('stale.jpg')).readAsBytes());
    final _MockCacheManager cache = _MockCacheManager();
    when(() => cache.getFileFromCache(source)).thenAnswer((_) async {
      final cacheFile = await IOFileSystem('wallpaper-resolver-test').createFile('stale-cache.jpg');
      await cacheFile.writeAsBytes(await stale.readAsBytes());
      cachedPath = cacheFile.path;
      return FileInfo(cacheFile, FileSource.Cache, DateTime(2000), source);
    });
    OfflineAssetStore.testOverride = OfflineAssetStore(
      directory: Directory('${root.path}/retained'),
      cacheManager: cache,
    );

    final File resolved = await WallpaperService.resolveToLocalFile(source, allowNetwork: false);

    expect(resolved.path, cachedPath);
    verifyNever(() => cache.getSingleFile(any()));
  });

  test('decodes a file URI before passing the local image path to the platform', () async {
    final File image = await assets.createImage('filtered wall#one.png');
    final String source = image.uri.toString();
    final String expectedPath = image.path;
    wallpaper_api.StaticWallpaperRequestData? request;
    messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
      request = (message! as List<Object?>).single! as wallpaper_api.StaticWallpaperRequestData;
      return <Object?>[
        wallpaper_api.OperationResultData(
          status: wallpaper_api.OperationStatusData.applied,
          requestedTarget: wallpaper_api.WallpaperTargetData.home,
          home: wallpaper_api.TargetResultData(status: wallpaper_api.TargetStatusData.applied),
        ),
      ];
    });

    final WallpaperSetResult result = await WallpaperService.setWallpaper(source, WallpaperTarget.home);
    expect(result.status, WallpaperSetStatus.applied);
    expect(request?.source?.filePath, expectedPath);
    expect(request?.source?.kind, wallpaper_api.WallpaperSourceKindData.filePath);
    expect(request?.target, wallpaper_api.WallpaperTargetData.home);
  });

  test('normalizes a repeated separator in a local image path', () async {
    final File image = await assets.createImage('wall.png');
    final String source = image.path.replaceFirst('/images/', '/images/0//');
    final String expectedPath = image.path.replaceFirst('/images/', '/images/0/');
    await Directory('${assets.directory.path}/images/0').create(recursive: true);
    await image.copy(expectedPath);
    wallpaper_api.StaticWallpaperRequestData? request;
    messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
      request = (message! as List<Object?>).single! as wallpaper_api.StaticWallpaperRequestData;
      return <Object?>[
        wallpaper_api.OperationResultData(
          status: wallpaper_api.OperationStatusData.applied,
          requestedTarget: wallpaper_api.WallpaperTargetData.home,
          home: wallpaper_api.TargetResultData(status: wallpaper_api.TargetStatusData.applied),
        ),
      ];
    });

    final WallpaperSetResult result = await WallpaperService.setWallpaper(source, WallpaperTarget.home);
    expect(result.status, WallpaperSetStatus.applied);
    expect(request?.source?.filePath, expectedPath);
    expect(request?.source?.kind, wallpaper_api.WallpaperSourceKindData.filePath);
    expect(request?.target, wallpaper_api.WallpaperTargetData.home);
  });

  group('status mapping', () {
    tearDown(aw.AsyncWallpaper.debugResetClient);

    Future<WallpaperSetResult> run(List<aw.WallpaperOperationStatus> statuses) {
      aw.AsyncWallpaper.debugSetClient(_FakeClient(statuses));
      return WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.both, recordHistory: false);
    }

    test('applied is success', () async {
      final WallpaperSetResult result = await run([aw.WallpaperOperationStatus.applied]);
      expect(result.status, WallpaperSetStatus.applied);
      expect(result.isSuccess, isTrue);
    });

    test('cancelled is silent', () async {
      final WallpaperSetResult result = await run([aw.WallpaperOperationStatus.cancelled]);
      expect(result.status, WallpaperSetStatus.cancelled);
      expect(result.isSilent, isTrue);
      expect(result.isFailure, isFalse);
    });

    for (final status in <aw.WallpaperOperationStatus>[
      aw.WallpaperOperationStatus.previewOpened,
      aw.WallpaperOperationStatus.awaitingUserConfirmation,
    ]) {
      test('$status is an info result', () async {
        final WallpaperSetResult result = await run([status]);
        expect(result.status, WallpaperSetStatus.pending);
        expect(result.isInfo, isTrue);
        expect(result.isSuccess, isFalse);
      });
    }

    test('unsupported says the device cannot set that screen', () async {
      final WallpaperSetResult result = await run([aw.WallpaperOperationStatus.unsupported]);
      expect(result.status, WallpaperSetStatus.unsupported);
      expect(result.localizedMessage(_l10n), _l10n.coreDeviceCannotSetScreen);
      expect(result.canRetry, isFalse);
    });

    test('foregroundRequired can be retried', () async {
      final WallpaperSetResult result = await run([aw.WallpaperOperationStatus.foregroundRequired]);
      expect(result.status, WallpaperSetStatus.foregroundRequired);
      expect(result.canRetry, isTrue);
    });

    test('a failed direct apply is retried once with the automatic strategy', () async {
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.failed, aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);
      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      expect(result.isSuccess, isTrue);
      expect(client.requests.map((r) => r.strategy), [
        aw.WallpaperApplyStrategy.direct,
        aw.WallpaperApplyStrategy.automatic,
      ]);
    });

    test('a second failure is reported as failed and retryable', () async {
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.failed]);
      aw.AsyncWallpaper.debugSetClient(client);
      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      expect(client.requests, hasLength(2));
      expect(result.status, WallpaperSetStatus.failed);
      expect(result.canRetry, isTrue);
      expect(result.errorCode, 'boom');
    });

    test(
      'every apply goes out as a file path with the direct strategy first unless the cropper is asked for',
      () async {
        final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.failed]);
        aw.AsyncWallpaper.debugSetClient(client);
        await WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.home, recordHistory: false);
        expect(client.requests.first.strategy, aw.WallpaperApplyStrategy.direct);
        expect(client.requests.map((r) => r.strategy), isNot(contains(aw.WallpaperApplyStrategy.systemCropper)));
      },
    );

    test('the system cropper gets a content URI and is not retried', () async {
      const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
      final List<Object?> cropArguments = <Object?>[];
      final File image = await assets.createImage('crop-wall.png');
      messenger.setMockMethodCallHandler(cropChannel, (MethodCall call) async {
        cropArguments.add(call.arguments);
        return 'content://com.hash.prism.wallpaper_crop/wallpaper_crop/wallpaper.png';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(cropChannel, null));
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.failed]);
      aw.AsyncWallpaper.debugSetClient(client);
      await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        useSystemCropper: true,
        recordHistory: false,
      );
      expect(cropArguments, [image.path]);
      expect(client.requests, hasLength(1));
      expect(client.requests.single.strategy, aw.WallpaperApplyStrategy.systemCropper);
      expect(
        client.requests.single.source.contentUri,
        'content://com.hash.prism.wallpaper_crop/wallpaper_crop/wallpaper.png',
      );
      expect(client.requests.single.source.filePath, isNull);
    });

    test('a missing or null crop URI becomes a retryable failure', () async {
      const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
      addTearDown(() => messenger.setMockMethodCallHandler(cropChannel, null));
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);

      messenger.setMockMethodCallHandler(cropChannel, null);
      final WallpaperSetResult missingPlugin = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        useSystemCropper: true,
        recordHistory: false,
      );
      expect(missingPlugin.status, WallpaperSetStatus.failed);
      expect(missingPlugin.canRetry, isTrue);
      expect(client.requests, isEmpty);

      messenger.setMockMethodCallHandler(cropChannel, (_) async => null);
      final WallpaperSetResult nullUri = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        useSystemCropper: true,
        recordHistory: false,
      );
      expect(nullUri.status, WallpaperSetStatus.failed);
      expect(nullUri.canRetry, isTrue);
      expect(client.requests, isEmpty);
    });

    test('fit maps to the plugin scale mode', () async {
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);
      await WallpaperService.setWallpaper('/tmp/a.png', WallpaperTarget.home, recordHistory: false);
      await WallpaperService.setWallpaper(
        '/tmp/a.png',
        WallpaperTarget.home,
        fit: WallpaperFit.whole,
        recordHistory: false,
      );
      expect(client.requests.map((r) => r.scaleMode), [
        aw.WallpaperScaleMode.centerCrop,
        aw.WallpaperScaleMode.fitCenter,
      ]);
    });

    test('a plugin exception is a retryable failure', () async {
      aw.AsyncWallpaper.debugSetClient(_ThrowingClient());
      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      expect(result.status, WallpaperSetStatus.failed);
      expect(result.canRetry, isTrue);
    });
  });

  group('error codes', () {
    tearDown(aw.AsyncWallpaper.debugResetClient);

    Future<WallpaperSetResult> set(_FakeClient client, {WallpaperTarget target = WallpaperTarget.home}) {
      aw.AsyncWallpaper.debugSetClient(client);
      return WallpaperService.setWallpaper('/tmp/wall.png', target, recordHistory: false);
    }

    test('image-too-large explains the problem, offers no retry and skips the second attempt', () async {
      final _ResultClient client = _ResultClient([
        _result(aw.WallpaperOperationStatus.failed, code: 'image-too-large'),
      ]);
      final WallpaperSetResult result = await set(client);
      expect(result.localizedMessage(_l10n), _l10n.coreWallpaperErrorImageTooLarge);
      expect(result.canRetry, isFalse);
      expect(result.isFailure, isTrue);
      expect(client.requests, hasLength(1));
    });

    test('wallpaper-not-allowed arrives as unsupported and names the work profile', () async {
      final _ResultClient client = _ResultClient([
        _result(aw.WallpaperOperationStatus.unsupported, code: 'wallpaper-not-allowed'),
      ]);
      final WallpaperSetResult result = await set(client);
      expect(result.status, WallpaperSetStatus.unsupported);
      expect(result.localizedMessage(_l10n), _l10n.coreWallpaperErrorNotAllowed);
      expect(result.canRetry, isFalse);
      expect(result.isFailure, isTrue);
      expect(client.requests, hasLength(1));
    });

    test('unsupported without a code keeps the screen message', () async {
      final WallpaperSetResult result = await set(_ResultClient([_result(aw.WallpaperOperationStatus.unsupported)]));
      expect(result.localizedMessage(_l10n), _l10n.coreDeviceCannotSetScreen);
    });

    test('out-of-memory is retryable with its own message', () async {
      final _ResultClient client = _ResultClient([_result(aw.WallpaperOperationStatus.failed, code: 'out-of-memory')]);
      final WallpaperSetResult result = await set(client);
      expect(result.localizedMessage(_l10n), _l10n.coreWallpaperErrorMemory);
      expect(result.canRetry, isTrue);
      expect(client.requests, hasLength(2));
    });

    test('partial-apply names the screen that worked and the one that failed', () async {
      final _ResultClient client = _ResultClient([
        _result(
          aw.WallpaperOperationStatus.failed,
          code: 'partial-apply',
          home: aw.WallpaperTargetStatus.applied,
          lock: aw.WallpaperTargetStatus.failed,
          target: aw.WallpaperTarget.both,
        ),
      ]);
      final WallpaperSetResult result = await set(client, target: WallpaperTarget.both);
      expect(
        result.localizedMessage(_l10n),
        _l10n.coreWallpaperPartialSet(_l10n.coreWallpaperHomeScreen, _l10n.coreWallpaperLockScreen),
      );
      expect(result.isPartial, isTrue);
      expect(result.appliedTarget, WallpaperTarget.home);
      expect(result.failedTarget, WallpaperTarget.lock);
      expect(result.canRetry, isTrue);
    });

    test('a partial apply keeps the screen that changed and is not retried as a whole (#555)', () async {
      final _ResultClient client = _ResultClient([
        _result(
          aw.WallpaperOperationStatus.failed,
          code: 'partial-apply',
          home: aw.WallpaperTargetStatus.applied,
          lock: aw.WallpaperTargetStatus.failed,
          target: aw.WallpaperTarget.both,
        ),
        _result(aw.WallpaperOperationStatus.failed, code: 'wallpaper-apply-failed', target: aw.WallpaperTarget.both),
      ]);
      final WallpaperSetResult result = await set(client, target: WallpaperTarget.both);
      expect(result.appliedTarget, WallpaperTarget.home);
      expect(result.failedTarget, WallpaperTarget.lock);
      expect(client.requests, hasLength(1));
    });

    for (final WallpaperTarget target in WallpaperTarget.values) {
      test('a slow ${target.name} apply is still setting, not a load timeout (#555)', () async {
        final _GatedClient client = _GatedClient();
        aw.AsyncWallpaper.debugSetClient(client);
        WallpaperService.applyTimeout = const Duration(milliseconds: 10);
        addTearDown(() => WallpaperService.applyTimeout = const Duration(seconds: 30));

        final WallpaperSetResult result = await WallpaperService.setWallpaper(
          '/tmp/wall.png',
          target,
          recordHistory: false,
        );
        client.finish.complete();

        expect(result.status, WallpaperSetStatus.pending);
        expect(result.errorCode, 'still-setting');
        expect(result.canRetry, isFalse);
        expect(result.localizedMessage(_l10n), _l10n.coreWallpaperStillSetting);
        expect(client.requests, hasLength(1));
      });
    }

    test('partial-apply with only the lock screen changed says so', () async {
      final WallpaperSetResult result = await set(
        _ResultClient([
          _result(
            aw.WallpaperOperationStatus.failed,
            code: 'partial-apply',
            home: aw.WallpaperTargetStatus.failed,
            lock: aw.WallpaperTargetStatus.applied,
            target: aw.WallpaperTarget.both,
          ),
        ]),
        target: WallpaperTarget.both,
      );
      expect(
        result.localizedMessage(_l10n),
        _l10n.coreWallpaperPartialSet(_l10n.coreWallpaperLockScreen, _l10n.coreWallpaperHomeScreen),
      );
      expect(result.failedTarget, WallpaperTarget.home);
    });
  });

  group('history recording', () {
    late WallpaperHistoryStore store;
    late SyncedHistoryStore syncedStore;
    late _HistoryFirestore firestore;
    late SettingsLocalDataSource settings;
    late Directory temporaryDirectory;
    late Directory cacheDirectory;

    setUp(() async {
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      store = WallpaperHistoryStore(settings);
      firestore = _HistoryFirestore();
      syncedStore = SyncedHistoryStore(settings, firestore);
      app_state.prismUser = profileUser(id: 'test-user');
      getIt.registerSingleton<WallpaperHistoryStore>(store);
      getIt.registerSingleton<SyncedHistoryStore>(syncedStore);
      temporaryDirectory = Directory('${assets.directory.path}/temporary');
      cacheDirectory = Directory('${assets.directory.path}/cache');
      await temporaryDirectory.create(recursive: true);
      await cacheDirectory.create(recursive: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getTemporaryDirectory' ? temporaryDirectory.path : cacheDirectory.path,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      await getIt.reset();
      app_state.prismUser = profileUser(id: '', loggedIn: false);
      aw.AsyncWallpaper.debugResetClient();
    });

    Future<File> createHistoryImage(String path) async {
      final File source = await assets.createImage('history-source.png');
      final File image = File(path);
      await image.parent.create(recursive: true);
      return source.copy(image.path);
    }

    test('a success is recorded once with its target', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      await WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.lock, thumbnailUrl: '/tmp/thumb.png');
      expect(store.items(), hasLength(1));
      expect(store.items().single.target, 'lock');
      expect(store.items().single.fullUrl, '/tmp/wall.png');
      expect(store.items().single.thumbnailUrl, '/tmp/thumb.png');
    });

    test('protected originals retain local bytes and deduplicate across signed grants', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final file = await assets.createImage('acquired.png');
      for (final grant in ['first', 'second']) {
        await WallpaperService.setWallpaper(
          file.path,
          WallpaperTarget.home,
          wallpaperId: 'protected-wall',
          wallpaperSource: WallpaperSource.prism,
          historySource: 'https://signed.example/original?grant=$grant',
        );
      }
      final item = store.items().single;
      expect(item.fullUrl, file.path);
      expect(item.identity, 'prism:protected-wall');
      expect(item.wallpaperId, 'protected-wall');
      expect(item.toJson().values.whereType<String>().any((value) => value.contains('grant=')), isFalse);
      final reloaded = AppliedWallpaper.tryFromJson(item.toJson())!;
      expect(reloaded.identity, item.identity);
      expect(await File(reloaded.fullUrl).exists(), isTrue);
      await WallpaperService.setWallpaper(
        reloaded.fullUrl,
        WallpaperTarget.home,
        wallpaperId: reloaded.wallpaperId,
        wallpaperSource: WallpaperSource.prism,
      );
      expect(store.items(), hasLength(1));
      expect(store.items().single.identity, item.identity);
    });

    test('cached pair originals survive cache removal and retain their catalogue identities', () async {
      assets.install();
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final original = await createHistoryImage('${cacheDirectory.path}/home-original.png');
      final originalBytes = await original.readAsBytes();
      final rendered = await createHistoryImage('${temporaryDirectory.path}/rendered-home.png');
      await rendered.writeAsBytes([...originalBytes, 0]);
      expect(await rendered.readAsBytes(), isNot(originalBytes));
      final lock = await createHistoryImage('${cacheDirectory.path}/lock-original.png');

      final homeResult = await WallpaperService.setWallpaper(
        rendered.path,
        WallpaperTarget.home,
        wallpaperId: 'home-wall',
        wallpaperSource: WallpaperSource.prism,
        historySource: original.path,
        historyOriginalIdentity: 'prism:home-wall',
      );
      final lockResult = await WallpaperService.setWallpaper(
        lock.path,
        WallpaperTarget.lock,
        wallpaperId: 'lock-wall',
        wallpaperSource: WallpaperSource.prism,
        historySource: 'https://signed.example/lock?grant=first',
      );

      expect(homeResult.historyIds, hasLength(1));
      expect(lockResult.historyIds, hasLength(1));
      expect(store.items(), hasLength(2));
      await temporaryDirectory.delete(recursive: true);
      await cacheDirectory.delete(recursive: true);
      for (final item in store.items()) {
        expect(await File(item.fullUrl).exists(), isTrue);
        expect(item.identity, 'prism:${item.wallpaperId}');
        expect(item.fullUrl, isNot(contains('grant=')));
      }
      final retainedHome = store.items().singleWhere((item) => item.target == 'home');
      expect(await File(retainedHome.fullUrl).readAsBytes(), originalBytes);
      expect(retainedHome.fullUrl, isNot(rendered.path));
    });

    test('edited local copies of the same original keep distinct history identities', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      for (final name in ['tint-a.png', 'tint-b.png']) {
        final file = await assets.createImage(name);
        await WallpaperService.setWallpaper(
          file.path,
          WallpaperTarget.home,
          wallpaperId: 'protected-wall',
          wallpaperSource: WallpaperSource.prism,
        );
      }
      expect(store.items(), hasLength(2));
      expect(store.items().map((item) => item.identity).toSet(), hasLength(2));
    });

    test('a file in the temp or cache directory is not recorded, other local files are', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));

      final File temporaryImage = await createHistoryImage('${temporaryDirectory.path}/ai_1.png');
      final File cachedImage = await createHistoryImage('${cacheDirectory.path}/libCachedImageData/x.png');
      await WallpaperService.setWallpaper(temporaryImage.path, WallpaperTarget.home);
      await WallpaperService.setWallpaper(cachedImage.path, WallpaperTarget.home);
      expect(store.items(), isEmpty);

      await WallpaperService.setWallpaper('/storage/emulated/0/Pictures/Prism/saved.png', WallpaperTarget.home);
      expect(store.items().single.fullUrl, '/storage/emulated/0/Pictures/Prism/saved.png');
    });

    test('history keeps the original wall when a rendered copy is set', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final File renderedImage = await createHistoryImage(
        '${temporaryDirectory.path}/prism_edit/position_1/placement.png',
      );
      await WallpaperService.setWallpaper(
        renderedImage.path,
        WallpaperTarget.home,
        historySource: 'https://img.prismwalls.com/full.jpg',
        historyThumbnail: 'https://img.prismwalls.com/thumb.jpg',
      );
      expect(store.items().single.fullUrl, 'https://img.prismwalls.com/full.jpg');
      expect(store.items().single.thumbnailUrl, 'https://img.prismwalls.com/thumb.jpg');
      expect(store.items().single.source, 'prism');
    });

    test('a success returns the previous wall of each affected screen and the new history row', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.home);
      await WallpaperService.setWallpaper('/storage/b.jpg', WallpaperTarget.lock);

      final WallpaperSetResult result = await WallpaperService.setWallpaper('/storage/c.jpg', WallpaperTarget.both);

      expect(result.restore.map((r) => (r.target, r.previous.fullUrl)), [
        (WallpaperTarget.home, '/storage/a.jpg'),
        (WallpaperTarget.lock, '/storage/b.jpg'),
      ]);
      expect(result.historyIds, [store.items().first.id]);
    });

    test('one previous wall on both screens becomes one both entry', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.both);

      final WallpaperSetResult result = await WallpaperService.setWallpaper('/storage/c.jpg', WallpaperTarget.home);

      expect(result.restore.single.target, WallpaperTarget.home);
      final WallpaperSetResult both = await WallpaperService.setWallpaper('/storage/d.jpg', WallpaperTarget.both);
      expect(both.restore.map((r) => (r.target, r.previous.fullUrl)), [
        (WallpaperTarget.home, '/storage/c.jpg'),
        (WallpaperTarget.lock, '/storage/a.jpg'),
      ]);
    });

    test('setting the wall that is already there offers no undo', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.home);
      final WallpaperSetResult result = await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.home);
      expect(result.restore, isEmpty);
    });

    test('the first set has nothing to restore and recordHistory false returns no row', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final WallpaperSetResult first = await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.home);
      expect(first.restore, isEmpty);
      expect(first.historyIds, hasLength(1));
      final WallpaperSetResult silent = await WallpaperService.setWallpaper(
        '/storage/b.jpg',
        WallpaperTarget.home,
        recordHistory: false,
      );
      expect(silent.restore, isEmpty);
      expect(silent.historyIds, isEmpty);
    });

    test('a partial apply records only the screen that changed', () async {
      aw.AsyncWallpaper.debugSetClient(
        _ResultClient([
          _result(
            aw.WallpaperOperationStatus.failed,
            code: 'partial-apply',
            home: aw.WallpaperTargetStatus.applied,
            lock: aw.WallpaperTargetStatus.failed,
            target: aw.WallpaperTarget.both,
          ),
        ]),
      );
      final WallpaperSetResult result = await WallpaperService.setWallpaper('/storage/a.jpg', WallpaperTarget.both);
      expect(result.isPartial, isTrue);
      expect(store.items().single.target, 'home');
      expect(result.historyIds, [store.items().single.id]);
    });

    test('a Prism original passed as the thumbnail is not synced', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final File image = await assets.createImage('prism-original.png');
      const String original = 'https://img.prismwalls.com/full.jpg';

      await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-1',
        wallpaperSource: WallpaperSource.prism,
        historySource: original,
        thumbnailUrl: original,
      );
      await Future<void>.delayed(Duration.zero);

      expect(syncedStore.items(), isEmpty);
      expect(firestore.ops, isEmpty);
      expect(store.items().single.thumbnailUrl, isEmpty);
    });

    test('the safe history thumbnail overrides a raw original candidate and records one synced action', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final File image = await assets.createImage('prism-original.png');
      const String original = 'https://img.prismwalls.com/full.jpg';
      const String thumbnail = 'https://img.prismwalls.com/thumb.jpg';

      await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-1',
        wallpaperSource: WallpaperSource.prism,
        historySource: original,
        thumbnailUrl: original,
        historyThumbnail: thumbnail,
      );
      await Future<void>.delayed(Duration.zero);

      expect(syncedStore.items(), hasLength(1));
      expect(syncedStore.items().single.thumbnailUrl, thumbnail);
      expect(syncedStore.items().single.action.name, 'set');
      expect(firestore.ops, hasLength(1));
      expect(firestore.ops.single, startsWith('set:'));
      expect(store.items().single.thumbnailUrl, thumbnail);
    });

    test('recordHistory false and an unsuccessful set do not sync', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      final File image = await assets.createImage('prism-original.png');
      await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-silent',
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: 'https://img.prismwalls.com/thumb.jpg',
        recordHistory: false,
      );
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.unsupported]));
      await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-failed',
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: 'https://img.prismwalls.com/failed.jpg',
      );
      await Future<void>.delayed(Duration.zero);

      expect(syncedStore.items(), isEmpty);
      expect(firestore.ops, isEmpty);
    });

    test('a partial successful set syncs once and does not wait for the batch', () async {
      aw.AsyncWallpaper.debugSetClient(
        _ResultClient([
          _result(
            aw.WallpaperOperationStatus.failed,
            code: 'partial-apply',
            home: aw.WallpaperTargetStatus.applied,
            lock: aw.WallpaperTargetStatus.failed,
            target: aw.WallpaperTarget.both,
          ),
        ]),
      );
      final File image = await assets.createImage('prism-partial.png');
      firestore.gate = Completer<void>();

      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.both,
        wallpaperId: 'wall-partial',
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: 'https://img.prismwalls.com/partial.jpg',
      ).timeout(const Duration(seconds: 1));

      expect(result.isPartial, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(syncedStore.items(), hasLength(1));
      expect(firestore.ops, hasLength(1));
      expect(firestore.ops.single, startsWith('set:'));
      firestore.gate!.complete();
    });

    test('a set started by one account records neither history after sign-out and account switch', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final _GatedClient client = _GatedClient();
      aw.AsyncWallpaper.debugSetClient(client);
      final File image = await assets.createImage('prism-switch.png');

      final Future<WallpaperSetResult> pending = WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-switch',
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: 'https://img.prismwalls.com/switch.jpg',
      );
      await client.started.future;
      WallpaperService.invalidatePendingHistoryWrites();
      app_state.prismUser = profileUser(id: 'user-b');
      client.finish.complete();
      await pending;

      expect(store.items(), isEmpty);
      expect(syncedStore.items(), isEmpty);
      expect(firestore.ops, isEmpty);
    });

    test('a sign-out and return to the same account invalidates the pending set history', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final _GatedClient client = _GatedClient();
      aw.AsyncWallpaper.debugSetClient(client);
      final File image = await assets.createImage('prism-same-account.png');

      final Future<WallpaperSetResult> pending = WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        wallpaperId: 'wall-same-account',
        wallpaperSource: WallpaperSource.prism,
        thumbnailUrl: 'https://img.prismwalls.com/same-account.jpg',
      );
      await client.started.future;
      WallpaperService.invalidatePendingHistoryWrites();
      await syncedStore.clearLocal();
      app_state.prismUser = profileUser(id: 'user-a');
      client.finish.complete();
      await pending;

      expect(store.items(), isEmpty);
      expect(syncedStore.items(), isEmpty);
      expect(firestore.ops, isEmpty);
    });

    test('failures, pending results and opt-outs are not recorded', () async {
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.unsupported]));
      await WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.lock);
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.previewOpened]));
      await WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.lock);
      aw.AsyncWallpaper.debugSetClient(_FakeClient([aw.WallpaperOperationStatus.applied]));
      await WallpaperService.setWallpaper('/tmp/wall.png', WallpaperTarget.lock, recordHistory: false);
      expect(store.items(), isEmpty);
    });

    test('resolveToLocalFile reuses a retained prism original without touching the network', () async {
      final File image = await assets.createImage('retained-prism.png');
      final File retained = await OfflineAssetStore.instance.retain('prism:wall-retained', file: image);

      final File resolved = await WallpaperService.resolveToLocalFile(
        'https://bucket.r2.cloudflarestorage.com/originals/wall-retained.jpg?X-Amz-Signature=new',
        allowNetwork: false,
        wallpaperId: 'wall-retained',
        wallpaperSource: WallpaperSource.prism,
      );

      expect(resolved.path, retained.path);
    });

    test('load timeout after an account change is silent and marked accountChanged', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      OfflineAssetStore.testOverride = _SwitchOnResolveStore(
        directory: assets.directory,
        onResolve: () {
          app_state.prismUser = profileUser(id: 'user-b');
          throw TimeoutException('load timed out');
        },
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);

      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );

      expect(result.isSilent, isTrue);
      expect(result.accountChanged, isTrue);
      expect(result.isFailure, isFalse);
      expect(client.requests, isEmpty);
    });

    test('sign-out and return to the same account before apply is silent and marked accountChanged', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final File image = await assets.createImage('relogin.png');
      OfflineAssetStore.testOverride = _SwitchOnResolveStore(
        directory: assets.directory,
        onResolve: () {
          WallpaperService.invalidatePendingHistoryWrites();
          app_state.prismUser = profileUser(id: 'user-a');
          return image;
        },
      );
      addTearDown(() => OfflineAssetStore.testOverride = null);
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);

      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        image.path,
        WallpaperTarget.home,
        recordHistory: false,
      );

      expect(result.isSilent, isTrue);
      expect(result.accountChanged, isTrue);
      expect(client.requests, isEmpty);
    });

    test('a cropper URI exception after an account change is silent and marked accountChanged', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(cropChannel, (
        _,
      ) async {
        app_state.prismUser = profileUser(id: 'user-b');
        throw PlatformException(code: 'crop_failed');
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          cropChannel,
          null,
        ),
      );
      final _FakeClient client = _FakeClient([aw.WallpaperOperationStatus.applied]);
      aw.AsyncWallpaper.debugSetClient(client);

      final WallpaperSetResult result = await WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.lock,
        useSystemCropper: true,
        recordHistory: false,
      );

      expect(result.isSilent, isTrue);
      expect(result.accountChanged, isTrue);
      expect(client.requests, isEmpty);
    });

    test('a failed native apply after an account change is silent and marked accountChanged', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final _GatedClient client = _GatedClient(status: aw.WallpaperOperationStatus.failed, errorCode: 'apply-failed');
      aw.AsyncWallpaper.debugSetClient(client);

      final Future<WallpaperSetResult> pending = WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      await client.started.future;
      app_state.prismUser = profileUser(id: 'user-b');
      client.finish.complete();
      final WallpaperSetResult result = await pending;

      expect(result.isSilent, isTrue);
      expect(result.accountChanged, isTrue);
      expect(client.requests, hasLength(1));
    });

    test('a slow apply timeout after an account change is silent without marking accountChanged', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final _GatedClient client = _GatedClient();
      aw.AsyncWallpaper.debugSetClient(client);
      WallpaperService.applyTimeout = const Duration(milliseconds: 30);
      addTearDown(() => WallpaperService.applyTimeout = const Duration(seconds: 30));

      final Future<WallpaperSetResult> pending = WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      await client.started.future;
      app_state.prismUser = profileUser(id: 'user-b');
      final WallpaperSetResult result = await pending;
      client.finish.complete();

      expect(result.isSilent, isTrue);
      expect(result.accountChanged, isFalse);
      expect(result.isFailure, isFalse);
      expect(result.isInfo, isFalse);
    });

    test('a slow apply still says so after a sign-out and sign-in to the same account', () async {
      app_state.prismUser = profileUser(id: 'user-a');
      final _GatedClient client = _GatedClient();
      aw.AsyncWallpaper.debugSetClient(client);
      WallpaperService.applyTimeout = const Duration(milliseconds: 30);
      addTearDown(() => WallpaperService.applyTimeout = const Duration(seconds: 30));

      final Future<WallpaperSetResult> pending = WallpaperService.setWallpaper(
        '/tmp/wall.png',
        WallpaperTarget.home,
        recordHistory: false,
      );
      await client.started.future;
      WallpaperService.invalidatePendingHistoryWrites();
      app_state.prismUser = profileUser(id: 'user-a');
      final WallpaperSetResult result = await pending;
      client.finish.complete();

      expect(result.isInfo, isTrue);
      expect(result.accountChanged, isFalse);
    });
  });
}

class _SwitchOnResolveStore extends OfflineAssetStore {
  _SwitchOnResolveStore({required super.directory, required this.onResolve});

  final File Function() onResolve;

  @override
  Future<File> resolve(String source, {bool allowNetwork = true}) => Future<File>.sync(onResolve);
}

class _ThrowingClient extends _FakeClient {
  _ThrowingClient() : super(const <aw.WallpaperOperationStatus>[]);

  @override
  Future<aw.WallpaperOperationResult> applyWallpaper(aw.StaticWallpaperRequest request) =>
      throw PlatformException(code: 'boom');
}
