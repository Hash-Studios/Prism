import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/auto_rotate/domain/entities/auto_rotate_config.dart';
import 'package:Prism/features/auto_rotate/domain/repositories/auto_rotate_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

class _FakeAutoRotateRepository implements AutoRotateRepository {
  _FakeAutoRotateRepository({this.config = const AutoRotateConfig(), this.running = false});

  AutoRotateConfig config;
  bool running;
  bool startResult = true;
  bool stopResult = true;
  bool rotateNowResult = true;
  bool normalizeEnabled = false;
  bool normalizedStatusReady = false;
  Object? startError;
  Object? stopError;
  Object? statusError;
  String? statusLastError;
  Object? rotateNowError;
  Completer<void>? startGate;
  Completer<void>? startEntered;
  Completer<void>? stopGate;
  Completer<void>? normalizedStatusGate;
  Completer<void>? normalizedStatusEntered;
  int _activeMutations = 0;
  int maxActiveMutations = 0;
  final List<(AutoRotateConfig, List<String>)> starts = <(AutoRotateConfig, List<String>)>[];
  int stops = 0;
  int rotateNows = 0;
  List<String>? applied;

  /// How many sources the platform can use. Null for all.
  int? usableSources;
  final Map<String, ({bool found, List<String> urls})> folderResults = <String, ({bool found, List<String> urls})>{};

  @override
  Future<AutoRotateConfig> loadConfig({String? ownerId}) async => config;

  @override
  Future<void> saveConfig(AutoRotateConfig config, {String? ownerId}) async {
    this.config = normalizeEnabled ? config.copyWith(enabled: false) : config;
    if (normalizeEnabled && starts.isNotEmpty) normalizedStatusReady = true;
    if (normalizeEnabled) running = false;
  }

  @override
  Future<bool> start(AutoRotateConfig config, List<String> imageUrls) async {
    starts.add((config, imageUrls));
    _activeMutations++;
    if (_activeMutations > maxActiveMutations) maxActiveMutations = _activeMutations;
    if (startEntered case final Completer<void> entered when !entered.isCompleted) entered.complete();
    try {
      await startGate?.future;
      if (startError case final Object error) throw error;
      running = startResult;
      if (startResult) applied = imageUrls;
      return startResult;
    } finally {
      _activeMutations--;
    }
  }

  @override
  Future<bool> stop() async {
    stops++;
    _activeMutations++;
    if (_activeMutations > maxActiveMutations) maxActiveMutations = _activeMutations;
    try {
      await stopGate?.future;
      if (stopError case final Object error) throw error;
      running = !stopResult;
      return stopResult;
    } finally {
      _activeMutations--;
    }
  }

  @override
  Future<AutoRotateStatus> status() async {
    if (normalizedStatusReady && normalizedStatusGate != null) {
      if (normalizedStatusEntered case final Completer<void> entered when !entered.isCompleted) entered.complete();
      await normalizedStatusGate?.future;
    }
    if (statusError case final Object error) throw error;
    return AutoRotateStatus(isRunning: running, nextRunEpochMs: running ? 1000 : 0, lastError: statusLastError);
  }

  @override
  Future<bool> rotateNow() async {
    rotateNows++;
    if (rotateNowError case final Object error) throw error;
    statusLastError = rotateNowResult ? null : 'Wallpaper apply failed';
    return rotateNowResult;
  }

  @override
  Future<List<String>> resolveSources(List<String> imageUrls) async =>
      usableSources == null ? imageUrls : imageUrls.take(usableSources!).toList();

  @override
  Future<List<String>?> loadAppliedSources() async => applied;

  @override
  Future<List<String>> listDownloads() async => const <String>[];

  @override
  Future<List<String>?> loadRemoteUrls(AutoRotateSource source, {String? category}) async => const <String>[];

  @override
  Future<({bool found, List<String> urls})?> loadFolderUrls(String folderId, {required String userId}) async =>
      folderResults[folderId];

  @override
  Future<Set<WallpaperTarget>> supportedTargets() async => WallpaperTarget.values.toSet();

  @override
  Future<bool> consumeBatteryTip() async => false;
}

void main() {
  const urls = <String>['https://a.test/1.jpg', 'https://a.test/2.jpg', 'https://a.test/3.jpg'];

  late _FakeAutoRotateRepository repo;
  late FakeAppAnalytics recordingAnalytics;

  setUp(() {
    repo = _FakeAutoRotateRepository();
    recordingAnalytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = recordingAnalytics;
  });
  tearDown(AnalyticsRuntime.reset);

  AutoRotateBloc build() => AutoRotateBloc(repo);

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a competing Day and night claim keeps the playlist disabled after a stale start saves',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      repo.normalizeEnabled = true;
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) {
      expect(repo.starts, hasLength(1));
      expect(bloc.state.config.enabled, isFalse);
      expect(bloc.state.status.isRunning, isFalse);
      expect(recordingAnalytics.events.whereType<AutoRotateEnabledEvent>(), isEmpty);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a session change during normalized-off status does not emit the stale saved config',
    setUp: () {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls;
    },
    build: build,
    act: (bloc) async {
      final List<AutoRotateState> staleEmissions = <AutoRotateState>[];
      bool accountSwitchRequested = false;
      final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen((state) {
        if (accountSwitchRequested && state.isPro && !state.config.enabled && state.config.intervalMinutes == 60) {
          staleEmissions.add(state);
        }
      });
      final Future<AutoRotateState> ready = bloc.stream.firstWhere(
        (state) => state.loaded && state.isPro && state.favouriteCount == urls.length,
      );
      bloc
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'u1'))
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await ready;
      repo
        ..normalizeEnabled = true
        ..normalizedStatusGate = Completer<void>()
        ..normalizedStatusEntered = Completer<void>();
      bloc.add(const AutoRotateEvent.intervalChanged(60));
      await repo.normalizedStatusEntered!.future;

      final Future<AutoRotateState> switched = bloc.stream.firstWhere((state) => !state.isPro);
      accountSwitchRequested = true;
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'u2'));
      repo.normalizedStatusGate!.complete();
      await switched;
      await subscription.cancel();
      expect(staleEmissions, isEmpty);
    },
    verify: (bloc) {
      expect(repo.stops, 1);
      expect(bloc.state.isPro, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'enabling starts rotation with the favourite urls and config',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) {
      expect(repo.starts, hasLength(1));
      expect(repo.starts.single.$1, const AutoRotateConfig(enabled: true));
      expect(repo.starts.single.$2, urls);
      expect(repo.config.enabled, isTrue);
      expect(bloc.state.status.isRunning, isTrue);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'changing the interval while enabled restarts with the new interval',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.intervalChanged(60));
    },
    verify: (bloc) {
      expect(repo.starts, hasLength(2));
      expect(repo.starts.last.$1.intervalMinutes, 60);
      expect(repo.config.intervalMinutes, 60);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'changing a setting while disabled saves without starting',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.targetChanged(WallpaperTarget.both));
    },
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(repo.config.target, WallpaperTarget.both);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'disabling stops rotation',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(false));
    },
    verify: (bloc) {
      expect(repo.stops, 1);
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.status.isRunning, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'fewer than 2 favourites never starts',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: <String>['https://a.test/1.jpg'], isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(bloc.state.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'dropping below 2 favourites while enabled stops rotation',
    build: () => build()..favouritesDebounce = const Duration(milliseconds: 10),
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(<String>['https://a.test/1.jpg']));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    },
    verify: (bloc) {
      expect(repo.stops, 1);
      expect(bloc.state.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'non-Pro user with a running rotation gets it stopped',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) => bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: false)),
    verify: (bloc) {
      expect(repo.stops, 1);
      expect(repo.starts, isEmpty);
      expect(repo.config.enabled, isFalse);
      expect(repo.running, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a failed start leaves rotation off and flags the error',
    setUp: () => repo = _FakeAutoRotateRepository()..startResult = false,
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) {
      expect(bloc.state.startFailed, isTrue);
      expect(bloc.state.config.enabled, isFalse);
      expect(repo.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'change now rotates only while enabled',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.rotateNowPressed());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.rotateNowPressed());
    },
    verify: (bloc) => expect(repo.rotateNows, 1),
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a repeated identical favourite list does not restart rotation',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(urls));
    },
    verify: (bloc) => expect(repo.starts, hasLength(1)),
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'repeating the enabled toggle and current setting does not restart rotation',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.intervalChanged(60));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.intervalChanged(60));
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) => expect(repo.starts, hasLength(2)),
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'counts unique valid HTTPS URLs only',
    build: build,
    act: (bloc) => bloc.add(
      const AutoRotateEvent.started(
        favouriteUrls: <String>[
          'https://a.test/1.jpg',
          'https://a.test/1.jpg',
          'https://b.test/2.jpg',
          'https://',
          'https://?query=only',
          ' https://c.test/3.jpg',
          'http://d.test/4.jpg',
        ],
        isPro: true,
      ),
    ),
    expect: () => <AutoRotateState>[AutoRotateState.initial().copyWith(loaded: true, isPro: true, favouriteCount: 2)],
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a platform exception while starting leaves saved config disabled',
    setUp: () => repo.startError = PlatformException(code: 'start_failed'),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
    },
    verify: (bloc) {
      expect(bloc.state.config.enabled, isFalse);
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.startFailed, isTrue);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a platform exception while reading status disables saved rotation',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true))
          ..statusError = PlatformException(code: 'status_failed'),
    build: build,
    act: (bloc) => bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true)),
    verify: (bloc) {
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'startup refreshes the playlist when rotation is already running',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) => bloc.add(
      const AutoRotateEvent.started(
        favouriteUrls: <String>['https://a.test/new.jpg', 'https://b.test/new.jpg'],
        isPro: true,
      ),
    ),
    verify: (bloc) {
      expect(repo.starts, hasLength(1));
      expect(repo.starts.single.$2, <String>['https://a.test/new.jpg', 'https://b.test/new.jpg']);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'reopening an unchanged running playlist does not restart it twice',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
    },
    verify: (bloc) => expect(repo.starts, hasLength(1)),
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'Pro startup loads rotation before favorite URLs arrive',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(urls));
    },
    verify: (bloc) {
      expect(repo.starts, hasLength(1));
      expect(repo.starts.single.$2, urls);
      expect(repo.stops, 0);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a running schedule with a prior apply error survives favorite and session refreshes',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..statusLastError = 'Wallpaper apply failed',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(urls));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account'));
      bloc.add(const AutoRotateEvent.favouritesChanged(urls));
    },
    verify: (bloc) {
      expect(repo.stops, 0);
      expect(repo.config.enabled, isTrue);
      expect(bloc.state.status.isRunning, isTrue);
      expect(bloc.state.status.lastError, 'Wallpaper apply failed');
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a successful manual retry clears the persisted apply error',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..statusLastError = 'Wallpaper apply failed',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.rotateNowPressed());
    },
    verify: (bloc) {
      expect(repo.config.enabled, isTrue);
      expect(bloc.state.status.isRunning, isTrue);
      expect(bloc.state.status.lastError, isNull);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'the first empty favorites result stops saved rotation',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(<String>[]));
    },
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(repo.stops, 1);
      expect(repo.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'an unknown status does not re-download, and a successful stop confirms off',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..statusError = PlatformException(code: 'status-unavailable'),
    build: build,
    act: (bloc) => bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true)),
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(repo.stops, 1);
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.status.isRunning, isFalse);
      expect(bloc.state.status.lastError, isNull);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a saved-off rotation with a running native worker is stopped on startup',
    setUp: () => repo = _FakeAutoRotateRepository(running: true),
    build: build,
    act: (bloc) => bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true)),
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(repo.stops, 1);
      expect(repo.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a stale Pro startup cannot undo an entitlement revocation',
    setUp: () => repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'account'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
    },
    verify: (bloc) {
      expect(repo.starts, isEmpty);
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.config.enabled, isFalse);
      expect(bloc.state.isPro, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a platform exception while stopping still clears saved config and keeps observed running status',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..stopError = PlatformException(code: 'stop_failed'),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(false));
    },
    verify: (bloc) {
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.config.enabled, isFalse);
      expect(bloc.state.status.isRunning, isTrue);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a failed stop keeps running status and retries when disabled again',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..stopResult = false,
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(false));
      await Future<void>.delayed(Duration.zero);
      repo.stopResult = true;
      bloc.add(const AutoRotateEvent.toggled(false));
    },
    verify: (bloc) {
      expect(repo.stops, 2);
      expect(bloc.state.status.isRunning, isFalse);
      expect(recordingAnalytics.events.whereType<AutoRotateDisabledEvent>(), hasLength(1));
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a platform exception while rotating now keeps a running schedule enabled',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..rotateNowError = PlatformException(code: 'rotate_failed'),
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.rotateNowPressed());
    },
    verify: (bloc) {
      expect(repo.config.enabled, isTrue);
      expect(bloc.state.config.enabled, isTrue);
      expect(bloc.state.status.isRunning, isTrue);
      expect(bloc.state.status.lastError, isNotNull);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a failed manual apply keeps a still-running schedule enabled',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true), running: true)
          ..rotateNowResult = false,
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.rotateNowPressed());
    },
    verify: (bloc) {
      expect(repo.config.enabled, isTrue);
      expect(bloc.state.config.enabled, isTrue);
      expect(bloc.state.status.isRunning, isTrue);
      expect(bloc.state.status.lastError, isNotNull);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'a failed manual rotation disables a schedule only when status confirms it stopped',
    setUp: () =>
        repo = _FakeAutoRotateRepository(config: const AutoRotateConfig(enabled: true))..rotateNowResult = false,
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      repo.running = false;
      bloc.add(const AutoRotateEvent.rotateNowPressed());
    },
    verify: (bloc) {
      expect(repo.config.enabled, isFalse);
      expect(bloc.state.config.enabled, isFalse);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'events from different types do not overlap platform mutations',
    build: () => AutoRotateBloc(
      repo
        ..startGate = Completer<void>()
        ..startEntered = Completer<void>()
        ..stopGate = Completer<void>(),
    ),
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await repo.startEntered!.future;
      bloc.add(const AutoRotateEvent.toggled(false));
      await Future<void>.delayed(Duration.zero);
      repo.startGate!.complete();
      repo.stopGate!.complete();
    },
    verify: (bloc) {
      expect(repo.starts, hasLength(1));
      expect(repo.maxActiveMutations, 1);
    },
  );

  blocTest<AutoRotateBloc, AutoRotateState>(
    'enable and disable analytics each fire once per real transition',
    build: build,
    act: (bloc) async {
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.favouritesChanged(urls));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(false));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(false));
    },
    verify: (bloc) {
      expect(recordingAnalytics.events.whereType<AutoRotateEnabledEvent>(), hasLength(1));
      expect(recordingAnalytics.events.whereType<AutoRotateDisabledEvent>(), hasLength(1));
    },
  );

  group('auto-rotate pass', () {
    test('the rotation stops the moment the pass ends', () async {
      final DateTime until = DateTime.now().add(const Duration(milliseconds: 300));
      final AutoRotateBloc bloc = build()
        ..add(AutoRotateEvent.started(favouriteUrls: urls, isPro: true, passUntil: until))
        ..add(AutoRotateEvent.entitlementChanged(isPro: true, userId: 'u1', passUntil: until));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const AutoRotateEvent.toggled(true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.status.isRunning, isTrue);
      expect(repo.config.passUntil, until);

      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(repo.stops, 1);
      expect(bloc.state.isPro, isFalse);
      expect(bloc.state.proLapsed, isTrue);
      expect(repo.config.enabled, isFalse);
      expect(repo.config.passUntil, isNull);
      await bloc.close();
    });

    test('a stored pass that has ended does not count at launch', () async {
      repo
        ..config = AutoRotateConfig(enabled: true, passUntil: DateTime.now().subtract(const Duration(minutes: 1)))
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: false));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.isPro, isFalse);
      expect(repo.stops, 1);
      expect(repo.config.passUntil, isNull);
      await bloc.close();
    });

    test('a stored pass still counts while the live passes are not loaded', () async {
      repo
        ..config = AutoRotateConfig(enabled: true, passUntil: DateTime.now().add(const Duration(days: 2)))
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'u1'))
        ..add(const AutoRotateEvent.favouritesChanged(urls));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.isPro, isTrue);
      expect(repo.stops, 0);
      await bloc.close();
    });

    test('a stored pass is not trusted before a signed-in owner is known', () async {
      repo
        ..config = AutoRotateConfig(enabled: true, passUntil: DateTime.now().add(const Duration(days: 2)))
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: false));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.isPro, isFalse);
      expect(repo.stops, 1);
      await bloc.close();
    });

    test('a stored pass does not carry over to another account', () async {
      repo
        ..config = AutoRotateConfig(enabled: true, passUntil: DateTime.now().add(const Duration(days: 2)))
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'u1'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'u2'));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.isPro, isFalse);
      expect(repo.config.passUntil, isNull);
      expect(repo.stops, 1);
      await bloc.close();
    });
  });

  group('disable reason and worker error analytics', () {
    test('worker failure while enabled emits worker_error disable reason and safe friction code', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = false
        ..statusLastError = 'java.io.IOException: failed to read /data/user/0/secret/path';
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final AutoRotateDisabledEvent disabled = recordingAnalytics.events.whereType<AutoRotateDisabledEvent>().single;
      expect(disabled.reason, AutomationDisableReasonValue.workerError);
      final AutoRotateFrictionEvent friction = recordingAnalytics.events.whereType<AutoRotateFrictionEvent>().single;
      expect(friction.kind, 'worker_error');
      expect(friction.errorCode, 'worker_error');
      expect(bloc.state.sourceStop, (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'));
      bloc.add(const AutoRotateEvent.sourceStopAcknowledged());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.sourceStop, isNull);
      await bloc.close();
    });

    test('the same worker error is reported again after a clean manual run', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls
        ..statusLastError = 'boom';
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      Iterable<AutoRotateFrictionEvent> errors() => recordingAnalytics.events
          .whereType<AutoRotateFrictionEvent>()
          .where((AutoRotateFrictionEvent event) => event.kind == 'worker_error');
      expect(errors(), hasLength(1));

      repo.statusLastError = null;
      bloc.add(const AutoRotateEvent.rotateNowPressed());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      repo.statusLastError = 'boom';
      bloc.add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(errors(), hasLength(2));
      await bloc.close();
    });

    test('more than 100 favourites do not cap a category source', () async {
      final List<String> many = <String>[for (int i = 0; i < 101; i++) 'https://example.com/$i.jpg'];
      repo.config = const AutoRotateConfig(source: AutoRotateSource.category, categoryName: 'Nature');
      final AutoRotateBloc bloc = build()..add(AutoRotateEvent.started(favouriteUrls: many, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.sourcesCapped, isFalse);
      await bloc.close();

      repo.config = const AutoRotateConfig();
      final AutoRotateBloc favourites = build()..add(AutoRotateEvent.started(favouriteUrls: many, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(favourites.state.sourcesCapped, isTrue);
      await favourites.close();
    });

    test('unsafe_source worker error maps to unsafeSource disable reason', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = false
        ..statusLastError = 'unsafe_source: redirected to local file';
      final AutoRotateBloc bloc = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final AutoRotateDisabledEvent disabled = recordingAnalytics.events.whereType<AutoRotateDisabledEvent>().single;
      expect(disabled.reason, AutomationDisableReasonValue.unsafeSource);
      final AutoRotateFrictionEvent friction = recordingAnalytics.events.whereType<AutoRotateFrictionEvent>().single;
      expect(friction.errorCode, 'unsafe_source');
      expect(bloc.state.sourceStop, (tooFew: false, source: AutoRotateSource.favourites, categoryName: 'Nature'));
      await bloc.close();
    });

    test('does not set sourceStop for user toggle, Pro lapse, or when already off', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls;
      final AutoRotateBloc toggled = build()
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true))
        ..add(const AutoRotateEvent.toggled(false));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(toggled.state.sourceStop, isNull);
      await toggled.close();

      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls;
      final AutoRotateBloc lapsed = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: false));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lapsed.state.sourceStop, isNull);
      await lapsed.close();

      repo
        ..config = const AutoRotateConfig(enabled: false)
        ..running = false
        ..statusLastError = 'boom';
      final AutoRotateBloc alreadyOff = build()..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(alreadyOff.state.sourceStop, isNull);
      await alreadyOff.close();
    });

    test('account change clears a pending sourceStop and never sets one', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = false
        ..statusLastError = 'boom';
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.sourceStop, isNotNull);

      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = false
        ..statusLastError = 'boom';
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.sourceStop, isNull);
      await bloc.close();
    });

    for (final (String name, void Function(_FakeAutoRotateRepository) fail, bool tooFew)
        in <(String, void Function(_FakeAutoRotateRepository), bool)>[
          ('is refused', (_FakeAutoRotateRepository r) => r.startResult = false, false),
          ('throws', (_FakeAutoRotateRepository r) => r.startError = PlatformException(code: 'start_failed'), false),
          ('finds too few usable files', (_FakeAutoRotateRepository r) => r.usableSources = 1, true),
        ]) {
      test('a restart by the app that $name publishes why, once', () async {
        repo.config = const AutoRotateConfig(enabled: true);
        fail(repo);
        final AutoRotateBloc bloc = build();
        final List<AutoRotateSourceStop?> stops = <AutoRotateSourceStop?>[];
        final StreamSubscription<AutoRotateSourceStop?> subscription = bloc.stream
            .map((AutoRotateState state) => state.sourceStop)
            .distinct()
            .listen(stops.add);
        bloc
          ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
          ..add(const AutoRotateEvent.favouritesChanged(urls));
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(bloc.state.config.enabled, isFalse);
        expect(bloc.state.startFailed, isTrue);
        expect(bloc.state.sourceStop, (tooFew: tooFew, source: AutoRotateSource.favourites, categoryName: 'Nature'));

        bloc
          ..add(const AutoRotateEvent.sourceStopAcknowledged())
          ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
          ..add(const AutoRotateEvent.favouritesChanged(urls));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(stops.whereType<AutoRotateSourceStop>(), hasLength(1));
        await subscription.cancel();
        await bloc.close();
      });

      test('a start the user taps that $name keeps its error on the screen only', () async {
        fail(repo);
        final AutoRotateBloc bloc = build()
          ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
          ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true))
          ..add(const AutoRotateEvent.toggled(true));
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(bloc.state.startFailed, isTrue);
        expect(bloc.state.sourceStop, isNull);
        await bloc.close();
      });
    }

    test('a failed restart after a change on the screen keeps its error there only', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      repo.startResult = false;
      bloc.add(const AutoRotateEvent.intervalChanged(60));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.startFailed, isTrue);
      expect(bloc.state.sourceStop, isNull);
      await bloc.close();
    });

    test('a restart that fails after switching A to B and back to A never announces', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..startResult = false
        ..startGate = Completer<void>()
        ..startEntered = Completer<void>();
      final AutoRotateBloc bloc = build();
      final List<AutoRotateState> states = <AutoRotateState>[];
      final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen(states.add);
      bloc
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
        ..add(const AutoRotateEvent.favouritesChanged(urls));
      await repo.startEntered!.future;
      bloc
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      repo.startGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(states.where((AutoRotateState state) => state.sourceStop != null), isEmpty);
      await subscription.cancel();
      await bloc.close();
    });

    for (final (String name, void Function(_FakeAutoRotateRepository) fail)
        in <(String, void Function(_FakeAutoRotateRepository))>[
          ('is refused', (_FakeAutoRotateRepository r) => r.startResult = false),
          ('throws', (_FakeAutoRotateRepository r) => r.startError = PlatformException(code: 'start_failed')),
        ]) {
      test('a restart that $name after switching accounts does not leak startFailed to the next account', () async {
        repo
          ..config = const AutoRotateConfig(enabled: true)
          ..startGate = Completer<void>()
          ..startEntered = Completer<void>();
        fail(repo);
        final AutoRotateBloc bloc = build()
          ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'))
          ..add(const AutoRotateEvent.favouritesChanged(urls));
        await repo.startEntered!.future;
        bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
        repo.startGate!.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(bloc.state.startFailed, isFalse);
        expect(bloc.state.sourceStop, isNull);
        await bloc.close();
      });
    }

    test('disabling after switching A to B and back to A does not keep an old notice', () async {
      repo
        ..config = const AutoRotateConfig(
          enabled: true,
          source: AutoRotateSource.folder,
          folderId: 'folder-1',
          folderName: 'Road',
        )
        ..running = true
        ..stopResult = false
        ..folderResults['folder-1'] = (found: false, urls: const <String>[]);
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final AutoRotateState oldNotice = bloc.state;
      expect(oldNotice.folderStop, (reason: AutoRotateStopReason.folderDeleted, folderName: 'Road'));

      repo.stopResult = true;
      bloc
        ..add(const AutoRotateEvent.toggled(false))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.ownsNotices(oldNotice), isFalse);
      expect(bloc.state.folderStop, isNull);
      await bloc.close();
    });

    test('pro lapse announces once even when the first stop fails and resume retries', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..stopResult = false;
      final AutoRotateBloc bloc = build();
      int lapses = 0;
      final StreamSubscription<bool> subscription = bloc.stream
          .map((AutoRotateState state) => state.proLapsed)
          .distinct()
          .listen((bool lapsed) {
            if (lapsed) lapses++;
          });
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.proLapsed, isFalse);

      repo.stopResult = true;
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.proLapsed, isTrue);

      bloc
        ..add(const AutoRotateEvent.proLapseAcknowledged())
        ..add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lapses, 1);
      await subscription.cancel();
      await bloc.close();
    });

    test('a stop that ends after the account changed never announces the old account', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..statusLastError = 'boom'
        ..stopGate = Completer<void>();
      final AutoRotateBloc bloc = build();
      final List<AutoRotateState> states = <AutoRotateState>[];
      final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen(states.add);
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.stops, 1);

      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'));
      repo.stopGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(states, isNotEmpty);
      expect(states.where((AutoRotateState state) => state.sourceStop != null), isEmpty);
      await subscription.cancel();
      await bloc.close();
    });

    test('a stop that ends after switching A to B and back to A never announces the old session', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..statusLastError = 'boom'
        ..stopGate = Completer<void>();
      final AutoRotateBloc bloc = build();
      final List<AutoRotateState> states = <AutoRotateState>[];
      final StreamSubscription<AutoRotateState> subscription = bloc.stream.listen(states.add);
      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.stops, 1);

      bloc
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-b'))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      repo.stopGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(states.where((AutoRotateState state) => state.sourceStop != null), isEmpty);
      await subscription.cancel();
      await bloc.close();
    });

    test('started queued ahead of the first entitlement announces for signed-in and stays silent for guest', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..statusLastError = 'boom';
      final AutoRotateBloc signedIn = build()
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(signedIn.state.sourceStop, isNotNull);
      await signedIn.close();

      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..statusLastError = 'boom';
      final AutoRotateBloc signedOut = build()
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true))
        ..add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(signedOut.state.sourceStop, isNull);
      await signedOut.close();
    });

    test('sign-out clears pending folderStop and proLapsed notices', () async {
      repo
        ..config = const AutoRotateConfig(
          enabled: true,
          source: AutoRotateSource.folder,
          folderId: 'folder-1',
          folderName: 'Road',
        )
        ..folderResults['folder-1'] = (found: false, urls: const <String>[]);
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.entitlementChanged(isPro: true, userId: 'account-a'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.folderStop, (reason: AutoRotateStopReason.folderDeleted, folderName: 'Road'));

      bloc.add(const AutoRotateEvent.entitlementChanged(isPro: false, userId: ''));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.folderStop, isNull);
      expect(bloc.state.proLapsed, isFalse);
      await bloc.close();
    });

    test('toggled(false, disableReason: modeConflict) records mode_conflict directly on the event', () async {
      repo
        ..config = const AutoRotateConfig(enabled: true)
        ..running = true
        ..applied = urls;
      final AutoRotateBloc bloc = build()
        ..add(const AutoRotateEvent.started(favouriteUrls: urls, isPro: true))
        ..add(const AutoRotateEvent.toggled(false, disableReason: AutomationDisableReasonValue.modeConflict));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final AutoRotateDisabledEvent disabled = recordingAnalytics.events.whereType<AutoRotateDisabledEvent>().single;
      expect(disabled.reason, AutomationDisableReasonValue.modeConflict);
      await bloc.close();
    });
  });
}
