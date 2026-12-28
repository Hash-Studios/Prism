import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Harness {
  _Harness({this.available = true, this.slotFree = true, this.requestThrows = false, this.realSlot = false}) {
    service = RatePromptService(
      read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
      write: (String key, Object? value) {
        if (key == RatePromptService.askVersionKey) onStoreVersion?.call();
        // Like the real settings store: memory has the value at once, the disk comes later.
        store[key] = value;
        return key == RatePromptService.lastAskAtKey && onStoreAsk != null ? onStoreAsk!() : Future<void>.value();
      },
      clock: () => now,
      firstLaunchAt: () => firstLaunch,
      sessionNumber: () => sessionNumber,
      appVersion: () => version,
      claimStartupSlot: () {
        claims += 1;
        return realSlot ? StartupModalSlot.tryClaim() : slotFree;
      },
      isReviewAvailable: () async {
        onAvailable?.call();
        return available;
      },
      requestReview: () async {
        order.add('request');
        if (requestThrows) throw StateError('store down');
      },
      wait: (Duration duration) async {
        order.add('wait:${duration.inSeconds}');
        onWait?.call();
      },
      track: (AnalyticsEvent event) {
        events.add(event);
        return onTrack?.call() ?? Future<void>.value();
      },
    );
  }

  bool available;
  final bool slotFree;
  final bool requestThrows;
  final bool realSlot;
  void Function()? onWait;
  void Function()? onAvailable;
  Future<void> Function()? onStoreAsk;
  void Function()? onStoreVersion;
  Future<void> Function()? onTrack;
  int sessionNumber = 4;
  final Map<String, Object?> store = <String, Object?>{};
  final List<AnalyticsEvent> events = <AnalyticsEvent>[];
  final List<String> order = <String>[];
  DateTime now = DateTime.utc(2026, 3, 20);
  DateTime firstLaunch = DateTime.utc(2026, 3);
  String version = '3.4.0';
  int claims = 0;
  late final RatePromptService service;

  int get requests => order.where((String step) => step == 'request').length;

  void expectNothingAsked() {
    expect(requests, 0);
    expect(events, isEmpty);
    expect(store.containsKey(RatePromptService.lastAskAtKey), isFalse);
    expect(store.containsKey(RatePromptService.askVersionKey), isFalse);
  }

  Future<void> actions(int count, [RatePromptTrigger trigger = RatePromptTrigger.wallpaperSet]) async {
    for (var i = 0; i < count; i++) {
      await service.maybePrompt(trigger);
    }
  }
}

void main() {
  test('happy path waits, then requests the native review and tracks shown and requested', () async {
    final h = _Harness();

    await h.actions(2);
    expect(h.requests, 0);
    expect(h.claims, 0);

    await h.service.maybePrompt(RatePromptTrigger.favourite);

    expect(h.order, <String>['wait:2', 'request']);
    expect(h.events.whereType<RatePromptShownEvent>().single.trigger, 'favourite');
    expect(h.events.whereType<RatePromptShownEvent>().single.sessionNumber, 4);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'requested');
    expect(h.store[RatePromptService.lastAskAtKey], h.now.toIso8601String());
    expect(h.store[RatePromptService.askVersionKey], '3.4.0');
  });

  test('a moment that already opened a sheet counts the action but does not ask', () async {
    final h = _Harness();

    await h.actions(2);
    await h.service.maybePrompt(RatePromptTrigger.download, ask: false);
    expect(h.store[RatePromptService.actionsKey], 3);
    expect(h.claims, 0);
    expect(h.requests, 0);

    await h.service.maybePrompt(RatePromptTrigger.download);
    expect(h.requests, 1);
  });

  test('a store without a card does not start the 90 days, so a later moment asks', () async {
    final h = _Harness(available: false);

    await h.actions(3);

    expect(h.requests, 0);
    expect(h.claims, 0);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'unavailable');
    expect(h.events.whereType<RatePromptShownEvent>(), isEmpty);

    h.available = true;
    await h.service.maybePrompt(RatePromptTrigger.livePhotoSaved);
    expect(h.requests, 1);
  });

  test('blocks a young install', () async {
    final h = _Harness()..firstLaunch = DateTime.utc(2026, 3, 19);

    await h.actions(3);
    expect(h.requests, 0);
    expect(h.claims, 0);

    h.now = DateTime.utc(2026, 3, 20, 23, 59, 59);
    await h.service.maybePrompt(RatePromptTrigger.livePhotoSaved);
    expect(h.requests, 0);
    expect(h.claims, 0);

    h.now = DateTime.utc(2026, 3, 21);
    await h.service.maybePrompt(RatePromptTrigger.livePhotoSaved);
    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptShownEvent>().single.trigger, 'livePhotoSaved');
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'requested');
  });

  test('blocks for 3 days after a failure, then allows', () async {
    final h = _Harness();
    await h.service.recordFailure();
    expect(h.store[RatePromptService.lastFailureAtKey], h.now.toIso8601String());

    await h.actions(3);
    expect(h.requests, 0);

    h.now = h.now.add(const Duration(days: 3));
    await h.service.maybePrompt(RatePromptTrigger.download);
    expect(h.requests, 1);
  });

  test('a failure older than 3 days does not block', () async {
    final h = _Harness();
    h.store[RatePromptService.lastFailureAtKey] = h.now.subtract(const Duration(days: 4)).toIso8601String();

    await h.actions(3);

    expect(h.requests, 1);
  });

  test('leaves 90 days between asks', () async {
    final h = _Harness();
    await h.actions(3);
    expect(h.requests, 1);

    h.version = '3.5.0';
    h.now = h.now.add(const Duration(days: 89));
    await h.service.maybePrompt(RatePromptTrigger.wallpaperSet);
    expect(h.requests, 1);

    h.now = h.now.add(const Duration(days: 1));
    await h.service.maybePrompt(RatePromptTrigger.wallpaperSet);
    expect(h.requests, 2);
    expect(h.store[RatePromptService.askVersionKey], '3.5.0');
  });

  test('asks once per app version', () async {
    final h = _Harness();
    await h.actions(3);
    h.now = h.now.add(const Duration(days: 120));

    await h.service.maybePrompt(RatePromptTrigger.wallpaperSet);

    expect(h.requests, 1);
  });

  test('legacy done flag blocks forever', () async {
    final h = _Harness();
    h.store[RatePromptService.doneKey] = true;

    await h.actions(3);
    h.version = '9.9.9';
    h.now = h.now.add(const Duration(days: 400));
    await h.service.maybePrompt(RatePromptTrigger.wallpaperSet);

    expect(h.requests, 0);
    expect(h.claims, 0);
  });

  test('does not ask in a session that already showed a startup sheet', () async {
    final h = _Harness(slotFree: false);

    await h.actions(3);

    expect(h.claims, 1);
    expect(h.requests, 0);
    expect(h.store.containsKey(RatePromptService.lastAskAtKey), isFalse);
  });

  test('swallows errors from requestReview and tracks error result', () async {
    final h = _Harness(requestThrows: true);

    await h.actions(3);

    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'error');
  });

  test('does not ask over a page that opened during the wait, and asks at a later moment', () async {
    addTearDown(StartupModalSlot.reset);
    final Completer<void> page = Completer<void>();
    late Future<void> open;
    int waits = 0;
    int requests = 0;
    final Map<String, Object?> store = <String, Object?>{
      RatePromptService.actionsKey: RatePromptService.minActions - 1,
    };
    final List<AnalyticsEvent> events = <AnalyticsEvent>[];
    final service = RatePromptService(
      read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
      write: (String key, Object? value) async => store[key] = value,
      clock: () => DateTime.utc(2026, 3, 20),
      firstLaunchAt: () => DateTime.utc(2026, 3),
      sessionNumber: () => 4,
      appVersion: () => '3.4.0',
      isReviewAvailable: () async => true,
      requestReview: () async => requests += 1,
      wait: (Duration duration) async {
        waits += 1;
        if (waits == 1) open = StartupModalSlot.holdWhile(() => page.future);
      },
      track: (AnalyticsEvent event) async => events.add(event),
    );

    await service.maybePrompt(RatePromptTrigger.favourite);
    expect(waits, 1);
    expect(requests, 0);
    expect(events, isEmpty);
    expect(store.containsKey(RatePromptService.lastAskAtKey), isFalse);
    expect(store.containsKey(RatePromptService.askVersionKey), isFalse);

    page.complete();
    await open;
    expect(StartupModalSlot.shown.value, isFalse, reason: 'a skipped ask must not use up the slot of this session');
    await service.maybePrompt(RatePromptTrigger.favourite);
    expect(requests, 1);
    expect(store.containsKey(RatePromptService.lastAskAtKey), isTrue);
  });

  test('does not ask while a paywall that does not hold the slot is open', () async {
    bool paywallOpen = true;
    int requests = 0;
    final Map<String, Object?> store = <String, Object?>{RatePromptService.actionsKey: RatePromptService.minActions};
    final service = RatePromptService(
      read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
      write: (String key, Object? value) async => store[key] = value,
      clock: () => DateTime.utc(2026, 3, 20),
      firstLaunchAt: () => DateTime.utc(2026, 3),
      sessionNumber: () => 4,
      appVersion: () => '3.4.0',
      claimStartupSlot: () => true,
      isPageOpen: () => paywallOpen,
      isReviewAvailable: () async => true,
      requestReview: () async => requests += 1,
      wait: (Duration duration) async {},
      track: (AnalyticsEvent event) async {},
    );

    await service.maybePrompt(RatePromptTrigger.favourite);
    expect(requests, 0);

    paywallOpen = false;
    await service.maybePrompt(RatePromptTrigger.favourite);
    expect(requests, 1);
  });

  test('does not ask over a page that opened while the store answered', () async {
    addTearDown(StartupModalSlot.reset);
    final h = _Harness(realSlot: true);
    final Completer<void> page = Completer<void>();
    h.onAvailable = () => unawaited(StartupModalSlot.holdWhile(() => page.future));

    await h.actions(3);

    h.expectNothingAsked();
    page.complete();
  });

  test('does not ask over a prompt that took the slot during the wait', () async {
    addTearDown(StartupModalSlot.reset);
    final h = _Harness(realSlot: true);
    // The session ended sheet takes the slot this way, also when another prompt has it.
    h.onWait = () => StartupModalSlot.shown.value = true;

    await h.actions(3);

    h.expectNothingAsked();
  });

  test('does not ask while the paywall orchestrator presents', () async {
    addTearDown(StartupModalSlot.reset);
    final presenting = PaywallOrchestrator.instance.presenting as ValueNotifier<bool>;
    addTearDown(() => presenting.value = false);
    final h = _Harness(realSlot: true)..onWait = () => presenting.value = true;

    await h.actions(3);

    h.expectNothingAsked();
  });

  test('does not ask when a set or download failed during the wait', () async {
    final h = _Harness();
    h.onWait = () => unawaited(h.service.recordFailure());

    await h.actions(3);

    h.expectNothingAsked();
  });

  test('stores nothing when the store check fails', () async {
    final h = _Harness()..onAvailable = () => throw StateError('store down');

    await h.actions(3);

    h.expectNothingAsked();
  });

  test('asks without waiting for the phone to store it, so no page can open in between', () async {
    final h = _Harness();
    final Completer<void> disk = Completer<void>();
    int? requestsAtFirstGap;
    h.onStoreAsk = () {
      // Runs in the first gap after the write started, which is the first time a page could open.
      scheduleMicrotask(() => requestsAtFirstGap = h.requests);
      return disk.future;
    };

    await h.actions(2);
    final Future<void> ask = h.service.maybePrompt(RatePromptTrigger.favourite);
    await pumpEventQueue();
    expect(requestsAtFirstGap, 1);
    expect(h.requests, 1);

    disk.complete();
    await ask;
    expect(h.store.containsKey(RatePromptService.lastAskAtKey), isTrue);
  });

  test('still asks when the phone cannot store it', () async {
    final h = _Harness()..onStoreAsk = () async => throw StateError('disk full');

    await h.actions(3);

    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'requested');
  });

  test('does not ask again in the same session when the ask was not stored', () async {
    addTearDown(StartupModalSlot.reset);
    final h = _Harness(realSlot: true);
    // When the phone refuses a write, the settings store loads the old values from the disk again.
    h.onStoreAsk = () async {
      await Future<void>.value();
      h.store.remove(RatePromptService.lastAskAtKey);
      h.store.remove(RatePromptService.askVersionKey);
      throw StateError('disk full');
    };

    await h.actions(4);

    expect(h.store.containsKey(RatePromptService.lastAskAtKey), isFalse);
    expect(h.claims, 2);
    expect(h.requests, 1);
  });

  test('no error escapes when both writes of the ask fail', () async {
    final h = _Harness()
      ..onStoreAsk = (() async => throw StateError('disk full'))
      ..onStoreVersion = () => throw StateError('store closed');

    await h.actions(3);
    await pumpEventQueue();

    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'requested');
  });

  test('still asks when analytics throws', () async {
    final h = _Harness()..onTrack = () => throw StateError('analytics down');

    await h.actions(3);

    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptResultEvent>().single.result, 'requested');
  });

  test('no error escapes when analytics fails later', () async {
    final h = _Harness()..onTrack = () async => throw StateError('analytics down');

    await h.actions(3);
    await pumpEventQueue();

    expect(h.requests, 1);
  });

  test('two moments at once ask one time', () async {
    addTearDown(StartupModalSlot.reset);
    final h = _Harness(realSlot: true);
    h.store[RatePromptService.actionsKey] = RatePromptService.minActions;

    await Future.wait(<Future<void>>[
      h.service.maybePrompt(RatePromptTrigger.favourite),
      h.service.maybePrompt(RatePromptTrigger.download),
    ]);

    expect(h.requests, 1);
    expect(h.events.whereType<RatePromptShownEvent>(), hasLength(1));
    expect(h.store[RatePromptService.actionsKey], RatePromptService.minActions + 2);
  });

  test('recordFailure never throws', () async {
    final service = RatePromptService(
      write: (String key, Object? value) async => throw StateError('disk full'),
      clock: DateTime.now,
    );

    await service.recordFailure();
  });

  test('holds the startup modal slot while the review card is open, and frees it after', () async {
    addTearDown(StartupModalSlot.reset);
    for (final bool throwsError in <bool>[false, true]) {
      StartupModalSlot.reset();
      final Completer<void> card = Completer<void>();
      final Map<String, Object?> store = <String, Object?>{
        RatePromptService.actionsKey: RatePromptService.minActions - 1,
      };
      final service = RatePromptService(
        read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
        write: (String key, Object? value) async => store[key] = value,
        clock: () => DateTime.utc(2026, 3, 20),
        firstLaunchAt: () => DateTime.utc(2026, 3),
        sessionNumber: () => 4,
        appVersion: () => '3.4.0',
        isReviewAvailable: () async => true,
        requestReview: () => card.future,
        wait: (_) async {},
        track: (_) async {},
      );

      final Future<void> prompt = service.maybePrompt(RatePromptTrigger.favourite);
      await pumpEventQueue();
      expect(StartupModalSlot.isHeld, isTrue, reason: 'no sheet or paywall may stack on the review card');

      if (throwsError) {
        card.completeError(StateError('store down'));
      } else {
        card.complete();
      }
      await prompt;
      expect(StartupModalSlot.isHeld, isFalse);
    }
  });

  test('frees the startup modal slot when the store never answers', () {
    addTearDown(StartupModalSlot.reset);
    StartupModalSlot.reset();
    fakeAsync((FakeAsync async) {
      final service = RatePromptService(
        read: <T>(String key, T defaultValue) =>
            (key == RatePromptService.actionsKey ? RatePromptService.minActions as T : defaultValue),
        write: (_, _) async {},
        clock: () => DateTime.utc(2026, 3, 20),
        firstLaunchAt: () => DateTime.utc(2026, 3),
        sessionNumber: () => 4,
        appVersion: () => '3.4.0',
        isReviewAvailable: () async => true,
        requestReview: () => Completer<void>().future,
        wait: (_) async {},
        track: (_) async {},
      );
      unawaited(service.maybePrompt(RatePromptTrigger.favourite));
      async.flushMicrotasks();
      expect(StartupModalSlot.isHeld, isTrue);

      async.elapse(RatePromptService.reviewLimit);
      expect(StartupModalSlot.isHeld, isFalse);
    });
  });
}
