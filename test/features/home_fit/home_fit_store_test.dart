import 'dart:async';

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';
import 'home_fit_fixtures.dart';

/// Fails the delete of [failKey], the way a full disk would.
class _FailingDelete extends SettingsLocalDataSource {
  _FailingDelete(this.failKey) : super(InMemoryLocalStore());

  final String failKey;

  @override
  Future<void> delete(String key) => key == failKey ? Future<void>.error(StateError('disk full')) : super.delete(key);
}

void main() {
  setUp(() => HomeFit.debugOverride = true);
  tearDown(() => HomeFit.debugOverride = null);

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
    final Completer<bool> fetch = Completer<bool>();
    final int before = personalizedFeedSettingsRevision.value;
    HomeFit.notifyOnActivation(fetch.future);

    HomeFit.debugOverride = false;
    fetch.complete(true);
    await pumpEventQueue();

    expect(personalizedFeedSettingsRevision.value, before + 1);
  });

  test('an activation that keeps the flag, or fails, notifies nobody', () async {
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
