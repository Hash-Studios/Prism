import 'dart:async';
import 'dart:io';

import 'package:Prism/core/network/connectivity_service.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

void main() {
  group('buildInternetConnectionChecker', () {
    test('uses a single lightweight Prism backend host and no third-party mock API', () {
      final checker = buildInternetConnectionChecker();

      final List<String> hosts = checker.addresses.map((address) => address.uri.host).toList();
      expect(hosts, <String>['firestore.googleapis.com']);
      expect(checker.checkTimeout, const Duration(seconds: 5));
      expect(checker.checkInterval, const Duration(hours: 1));
    });

    test('reachable host means online and failing host means offline', () async {
      final onlineChecker = buildInternetConnectionChecker(
        httpClient: MockClient((http.Request request) async {
          expect(request.method, 'HEAD');
          expect(request.url.host, 'firestore.googleapis.com');
          return http.Response('', 200);
        }),
      );
      final offlineChecker = buildInternetConnectionChecker(
        httpClient: MockClient((http.Request request) async => throw const SocketException('unreachable')),
      );

      expect(await onlineChecker.hasConnection, isTrue);
      expect(await offlineChecker.hasConnection, isFalse);
    });
  });

  group('InternetConnectivityService', () {
    test('probes a single lightweight HEAD endpoint and treats HTTP status as online', () async {
      final List<http.Request> requests = <http.Request>[];
      final InternetConnectivityService service = InternetConnectivityService.forTesting(
        observeLifecycle: false,
        httpClient: MockClient((http.Request request) async {
          requests.add(request);
          return http.Response('', 404);
        }),
      );
      addTearDown(service.dispose);

      expect(await service.hasConnection(), isTrue);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'HEAD');
      expect(requests.single.url, Uri.parse('https://firestore.googleapis.com/'));
    });

    test('coalesces concurrent boot probes across hasConnection and onConnectionChange into one request', () async {
      int requests = 0;
      final Completer<http.Response> gate = Completer<http.Response>();
      final InternetConnectivityService service = InternetConnectivityService.forTesting(
        observeLifecycle: false,
        httpClient: MockClient((http.Request _) {
          requests++;
          return gate.future;
        }),
      );
      addTearDown(service.dispose);

      final List<bool> events = <bool>[];
      final StreamSubscription<bool> sub = service.onConnectionChange.listen(events.add);
      addTearDown(sub.cancel);

      final List<Future<bool>> calls = <Future<bool>>[
        service.hasConnection(),
        service.hasConnection(),
        service.checkConnection(),
      ];

      await Future<void>.delayed(Duration.zero);
      expect(requests, 1);
      gate.complete(http.Response('', 200));

      expect(await Future.wait(calls), <bool>[true, true, true]);
      await Future<void>.delayed(Duration.zero);
      expect(events, <bool>[true]);
      expect(requests, 1);
    });

    test('caches online results for onlineTtl and offline results for offlineTtl unless forced', () async {
      DateTime now = DateTime(2026, 12, 11, 12);
      int requests = 0;
      bool online = true;
      final InternetConnectivityService service = InternetConnectivityService.forTesting(
        observeLifecycle: false,
        clock: () => now,
        httpClient: MockClient((http.Request _) async {
          requests++;
          if (online) return http.Response('', 200);
          throw const SocketException('offline');
        }),
      );
      addTearDown(service.dispose);

      expect(await service.hasConnection(), isTrue);
      expect(requests, 1);

      now = now.add(const Duration(seconds: 59));
      expect(await service.hasConnection(), isTrue);
      expect(requests, 1);

      // Forced check bypasses TTL.
      online = false;
      expect(await service.checkConnection(force: true), isFalse);
      expect(requests, 2);

      // Offline cache holds for offlineTtl (10s).
      now = now.add(const Duration(seconds: 9));
      expect(await service.hasConnection(), isFalse);
      expect(requests, 2);

      // After offlineTtl expires, re-probes and detects recovery.
      online = true;
      now = now.add(const Duration(seconds: 1));
      expect(await service.hasConnection(), isTrue);
      expect(requests, 3);
    });

    test('does not poll periodically while online in foreground', () {
      fakeAsync((FakeAsync async) {
        int requests = 0;
        final InternetConnectivityService service = InternetConnectivityService.forTesting(
          observeLifecycle: false,
          clock: async.getClock(DateTime(2026, 12, 11, 12)).now,
          httpClient: MockClient((http.Request _) async {
            requests++;
            return http.Response('', 200);
          }),
        );
        final StreamSubscription<bool> sub = service.onConnectionChange.listen((_) {});

        async.flushMicrotasks();
        expect(requests, 1);

        // Advance 10 full minutes: zero periodic probes while online.
        async.elapse(const Duration(minutes: 10));
        expect(requests, 1);

        sub.cancel();
        service.dispose();
      });
    });

    test('polls only while offline in foreground and stops immediately after recovery', () {
      fakeAsync((FakeAsync async) {
        int requests = 0;
        bool online = false;
        final List<bool> events = <bool>[];
        final InternetConnectivityService service = InternetConnectivityService.forTesting(
          observeLifecycle: false,
          clock: async.getClock(DateTime(2026, 12, 11, 12)).now,
          httpClient: MockClient((http.Request _) async {
            requests++;
            if (online) return http.Response('', 200);
            throw const SocketException('offline');
          }),
        );
        final StreamSubscription<bool> sub = service.onConnectionChange.listen(events.add);

        async.flushMicrotasks();
        expect(requests, 1);
        expect(events, <bool>[false]);

        // After 29s no retry yet; at 30s one recovery poll runs.
        async.elapse(const Duration(seconds: 29));
        expect(requests, 1);
        async.elapse(const Duration(seconds: 1));
        expect(requests, 2);

        // Network recovers on the next 30s poll.
        online = true;
        async.elapse(const Duration(seconds: 30));
        expect(requests, 3);
        expect(events, <bool>[false, true]);

        // Once back online, polling stops completely.
        async.elapse(const Duration(minutes: 5));
        expect(requests, 3);

        sub.cancel();
        service.dispose();
      });
    });

    test('pauses offline polling in background and checks on resume when offline or stale', () {
      fakeAsync((FakeAsync async) {
        int requests = 0;
        bool online = true;
        final List<bool> events = <bool>[];
        final InternetConnectivityService service = InternetConnectivityService.forTesting(
          observeLifecycle: false,
          clock: async.getClock(DateTime(2026, 12, 11, 12)).now,
          httpClient: MockClient((http.Request _) async {
            requests++;
            if (online) return http.Response('', 200);
            throw const SocketException('offline');
          }),
        );
        final StreamSubscription<bool> sub = service.onConnectionChange.listen(events.add);

        // Initial online check.
        async.flushMicrotasks();
        expect(requests, 1);
        expect(events, <bool>[true]);

        // Quick background + resume within onlineTtl does NOT probe.
        service.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.elapse(const Duration(seconds: 20));
        service.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.flushMicrotasks();
        expect(requests, 1);

        // Background + resume after onlineTtl expires re-checks once.
        service.didChangeAppLifecycleState(AppLifecycleState.hidden);
        async.elapse(const Duration(seconds: 60));
        service.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.flushMicrotasks();
        expect(requests, 2);

        // Caller reports offline -> emits false and starts offline polling.
        online = false;
        service.reportOffline();
        async.flushMicrotasks();
        expect(events, <bool>[true, false]);

        // Pausing stops offline polling completely even across hours in background.
        service.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.elapse(const Duration(hours: 2));
        expect(requests, 2);

        // Resuming while offline immediately probes and emits recovery.
        online = true;
        service.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.flushMicrotasks();
        expect(requests, 3);
        expect(events, <bool>[true, false, true]);

        // Detached also prevents polling.
        service.didChangeAppLifecycleState(AppLifecycleState.detached);
        service.reportOffline();
        async.elapse(const Duration(minutes: 5));
        expect(requests, 3);

        sub.cancel();
        service.dispose();
      });
    });
    test('emits mid-session offline and online from OS network events only while foreground with listeners', () {
      fakeAsync((FakeAsync async) {
        int requests = 0;
        bool online = true;
        final List<bool> events = <bool>[];
        final StreamController<InternetConnectionStatus> os = StreamController<InternetConnectionStatus>.broadcast();
        final InternetConnectivityService service = InternetConnectivityService.forTesting(
          observeLifecycle: false,
          clock: async.getClock(DateTime(2026, 12, 11, 12)).now,
          statusChanges: os.stream,
          httpClient: MockClient((http.Request _) async {
            requests++;
            if (online) return http.Response('', 200);
            throw const SocketException('offline');
          }),
        );
        expect(os.hasListener, isFalse);
        final StreamSubscription<bool> sub = service.onConnectionChange.listen(events.add);
        async.flushMicrotasks();
        expect(os.hasListener, isTrue);
        expect(requests, 1);
        expect(events, <bool>[true]);

        // The OS reports the network gone: emit offline at once, with no probe.
        online = false;
        os.add(InternetConnectionStatus.disconnected);
        async.flushMicrotasks();
        expect(events, <bool>[true, false]);
        expect(requests, 1);

        // The OS reports a network again: one forced probe confirms recovery inside the cache window.
        online = true;
        async.elapse(const Duration(seconds: 2));
        os.add(InternetConnectionStatus.connected);
        async.flushMicrotasks();
        expect(requests, 2);
        expect(events, <bool>[true, false, true]);

        // Background drops the OS subscription; resume restores it.
        service.didChangeAppLifecycleState(AppLifecycleState.paused);
        expect(os.hasListener, isFalse);
        service.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(os.hasListener, isTrue);

        // No listeners means no OS subscription.
        sub.cancel();
        async.flushMicrotasks();
        expect(os.hasListener, isFalse);

        service.dispose();
        os.close();
      });
    });
  });
}
