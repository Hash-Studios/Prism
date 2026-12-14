import 'dart:async';

import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';
import 'home_fit_fixtures.dart';

/// Fails the delete of [failKey], the way a full disk would.
class _FailingDelete extends SettingsLocalDataSource {
  _FailingDelete(this.failKey) : super(InMemoryLocalStore());

  final String failKey;

  @override
  Future<void> delete(String key) => key == failKey ? Future<void>.error(StateError('disk full')) : super.delete(key);
}

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

/// Puts app-wide settings in GetIt, with a saved mask when [withMask].
Future<void> _registerSettings({required bool withMask}) async {
  final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
  if (withMask) await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
  GetIt.instance.registerSingleton<SettingsLocalDataSource>(settings);
}

void main() {
  setUpAll(
    () => registerFallbackValue(RemoteConfigSettings(fetchTimeout: Duration.zero, minimumFetchInterval: Duration.zero)),
  );
  setUp(() => HomeFit.debugOverride = true);
  tearDown(() {
    HomeFit.debugOverride = null;
    if (GetIt.instance.isRegistered<SettingsLocalDataSource>()) GetIt.instance.unregister<SettingsLocalDataSource>();
  });

  test('Forget tells the feed the sort is off even when the mask delete fails', () async {
    final _FailingDelete settings = _FailingDelete(HomeFit.maskKey);
    await HomeFit.saveMask(settings, homeFixtures().first.expected);
    await HomeFit.setFeedSort(settings, true);
    final int before = personalizedFeedSettingsRevision.value;

    await expectLater(HomeFit.forget(settings), throwsStateError);

    expect(settings.get<bool>(HomeFit.feedSortKey, defaultValue: false), isFalse);
    expect(personalizedFeedSettingsRevision.value, before + 1);
  });

  test('a late Remote Config activation that turns the flag off notifies open screens', () async {
    await _registerSettings(withMask: true);
    final Completer<bool> fetch = Completer<bool>();
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.notifyOnActivation(fetch.future);

    HomeFit.debugOverride = false;
    fetch.complete(true);
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before + 1);
  });

  test('a late Remote Config activation that turns the flag on notifies open screens', () async {
    await _registerSettings(withMask: true);
    HomeFit.debugOverride = false;
    final Completer<bool> fetch = Completer<bool>();
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.notifyOnActivation(fetch.future);

    HomeFit.debugOverride = true;
    fetch.complete(true);
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before + 1);
  });

  test('a flag flip leaves the feed alone for a user with no saved Home Screen', () async {
    await _registerSettings(withMask: false);
    final Completer<bool> off = Completer<bool>();
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.notifyOnActivation(off.future);

    HomeFit.debugOverride = false;
    off.complete(true);
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before);
  });

  test('startup hands the background Remote Config fetch to Home Fit', () async {
    await _registerSettings(withMask: true);
    final _MockRemoteConfig rc = _MockRemoteConfig();
    final Completer<bool> fetch = Completer<bool>();
    when(() => rc.setConfigSettings(any())).thenAnswer((_) async {});
    when(() => rc.setDefaults(any())).thenAnswer((_) async {});
    when(() => rc.activate()).thenAnswer((_) async => true);
    when(() => rc.getDouble(FieldDiagnostics.sampleRateKey)).thenReturn(0);
    when(() => rc.lastFetchStatus).thenReturn(RemoteConfigFetchStatus.success);
    final DateTime now = DateTime(2026, 12, 14);
    when(() => rc.lastFetchTime).thenReturn(now);
    when(() => rc.fetchAndActivate()).thenAnswer((_) => fetch.future);
    addTearDown(FieldDiagnostics.resetSampling);

    // The last fetch is fresh, so startup returns before this one finishes.
    await prepareRemoteConfig(rc, release: true, now: () => now);
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.debugOverride = false;
    fetch.complete(true);
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before + 1);
  });

  test('an activation that keeps the flag, or fails, notifies nobody', () async {
    await _registerSettings(withMask: true);
    final Completer<bool> same = Completer<bool>();
    final Completer<bool> failed = Completer<bool>();
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.notifyOnActivation(same.future);
    HomeFit.notifyOnActivation(failed.future);

    same.complete(true);
    failed.completeError(StateError('offline'));
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before);
  });
}
