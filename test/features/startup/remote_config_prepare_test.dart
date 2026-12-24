import 'dart:async';

import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:fake_async/fake_async.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// ignore_for_file: depend_on_referenced_packages

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

void main() {
  late _MockRemoteConfig rc;
  final calls = <String>[];

  setUpAll(
    () => registerFallbackValue(RemoteConfigSettings(fetchTimeout: Duration.zero, minimumFetchInterval: Duration.zero)),
  );

  setUp(() {
    calls.clear();
    FieldDiagnostics.resetSampling();
    rc = _MockRemoteConfig();
    when(() => rc.setConfigSettings(any())).thenAnswer((_) async => calls.add('settings'));
    when(() => rc.setDefaults(any())).thenAnswer((_) async => calls.add('defaults'));
    when(() => rc.activate()).thenAnswer((_) async {
      calls.add('activate');
      return true;
    });
    when(() => rc.getDouble(FieldDiagnostics.sampleRateKey)).thenReturn(0);
    when(() => rc.lastFetchStatus).thenReturn(RemoteConfigFetchStatus.noFetchYet);
    when(() => rc.lastFetchTime).thenReturn(DateTime.fromMillisecondsSinceEpoch(0));
  });

  tearDown(FieldDiagnostics.resetSampling);

  test('sampling waits for cached config activation rather than Firebase availability', () async {
    final Completer<bool> activated = Completer<bool>();
    when(() => rc.activate()).thenAnswer((_) => activated.future);
    when(() => rc.getDouble(FieldDiagnostics.sampleRateKey)).thenReturn(1);
    when(() => rc.fetchAndActivate()).thenAnswer((_) async => true);

    final Future<void> preparation = prepareRemoteConfig(rc, release: true);
    await Future<void>.delayed(Duration.zero);
    expect(FieldDiagnostics.sampled, isFalse);
    activated.complete(true);
    await preparation;
    expect(FieldDiagnostics.sampled, isTrue);
  });

  test('cached values are activated before the fetch starts', () async {
    when(() => rc.fetchAndActivate()).thenAnswer((_) async {
      calls.add('fetch');
      return true;
    });

    await prepareRemoteConfig(rc, release: true);

    expect(calls, <String>['settings', 'defaults', 'activate', 'fetch']);
  });

  test('banner default is an empty sentinel so the feed can localize its fallback', () async {
    when(() => rc.fetchAndActivate()).thenAnswer((_) async => true);

    await prepareRemoteConfig(rc, release: true);

    final Map<String, dynamic> defaults =
        verify(() => rc.setDefaults(captureAny())).captured.single as Map<String, dynamic>;
    expect(defaults['bannerText'], isEmpty);
  });

  test('release builds use a 3 s timeout and a 12 h minimum interval, debug builds fetch every time', () async {
    when(() => rc.fetchAndActivate()).thenAnswer((_) async => true);

    await prepareRemoteConfig(rc, release: true);
    await prepareRemoteConfig(rc, release: false);

    final settings = verify(() => rc.setConfigSettings(captureAny())).captured.cast<RemoteConfigSettings>();
    expect(settings[0].fetchTimeout, const Duration(seconds: 3));
    expect(settings[0].minimumFetchInterval, const Duration(hours: 12));
    expect(settings[1].minimumFetchInterval, Duration.zero);
  });

  test('a fetch that never answers does not hold startup past the budget', () {
    fakeAsync((async) {
      when(() => rc.fetchAndActivate()).thenAnswer((_) => Completer<bool>().future);
      var done = false;

      unawaited(prepareRemoteConfig(rc, release: true).then((_) => done = true));
      async.elapse(const Duration(seconds: 2));
      expect(done, isFalse);
      async.elapse(const Duration(seconds: 2));

      expect(done, isTrue);
    });
  });

  test('a failed fetch, even one that fails after the budget, does not throw', () async {
    when(() => rc.fetchAndActivate()).thenAnswer((_) async => throw StateError('offline'));

    await prepareRemoteConfig(rc, release: true);
  });

  group('when the last fetch was good', () {
    final DateTime now = DateTime(2026, 6, 1, 12);

    test('a fetch under 24 h old does not hold the splash, and the throttled background fetch still starts', () {
      fakeAsync((async) {
        when(() => rc.lastFetchStatus).thenReturn(RemoteConfigFetchStatus.success);
        when(() => rc.lastFetchTime).thenReturn(now.subtract(const Duration(hours: 23)));
        when(() => rc.fetchAndActivate()).thenAnswer((_) => Completer<bool>().future);
        var done = false;

        unawaited(prepareRemoteConfig(rc, release: true, now: () => now).then((_) => done = true));
        async.flushMicrotasks();

        expect(done, isTrue);
        // The SDK's 12 h minimum fetch interval decides whether this reaches the network.
        verify(() => rc.fetchAndActivate()).called(1);
      });
    });

    test('a fetch older than 24 h still waits for the budget', () {
      fakeAsync((async) {
        when(() => rc.lastFetchStatus).thenReturn(RemoteConfigFetchStatus.success);
        when(() => rc.lastFetchTime).thenReturn(now.subtract(const Duration(hours: 25)));
        when(() => rc.fetchAndActivate()).thenAnswer((_) => Completer<bool>().future);
        var done = false;

        unawaited(prepareRemoteConfig(rc, release: true, now: () => now).then((_) => done = true));
        async.flushMicrotasks();
        expect(done, isFalse);
        async.elapse(const Duration(seconds: 4));

        expect(done, isTrue);
      });
    });

    test('a failed last fetch waits for the budget even when it is recent', () {
      fakeAsync((async) {
        when(() => rc.lastFetchStatus).thenReturn(RemoteConfigFetchStatus.failure);
        when(() => rc.lastFetchTime).thenReturn(now.subtract(const Duration(hours: 1)));
        when(() => rc.fetchAndActivate()).thenAnswer((_) => Completer<bool>().future);
        var done = false;

        unawaited(prepareRemoteConfig(rc, release: true, now: () => now).then((_) => done = true));
        async.flushMicrotasks();

        expect(done, isFalse);
      });
    });
  });
}
