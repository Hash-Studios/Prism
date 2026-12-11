import 'dart:async';
import 'dart:io';

import 'package:Prism/core/network/connectivity_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'package:mocktail/mocktail.dart';

class _MockInternetConnectionChecker extends Mock implements InternetConnectionChecker {}

void main() {
  test('one reachable host means online', () async {
    final checker = buildInternetConnectionChecker(
      httpClient: MockClient((http.Request request) async {
        if (request.url.host == 'prismwalls.com') return http.Response('', 200);
        throw const SocketException('unreachable');
      }),
    );

    expect(await checker.hasConnection, isTrue);
  });

  test('every host failing means offline', () async {
    final checker = buildInternetConnectionChecker(
      httpClient: MockClient((http.Request request) async => throw const SocketException('unreachable')),
    );

    expect(await checker.hasConnection, isFalse);
  });

  test('checks Prism hosts every 20 s with a 3 s timeout and no third-party mock API', () {
    final checker = buildInternetConnectionChecker();

    final List<String> hosts = checker.addresses.map((address) => address.uri.host).toList();
    expect(hosts, <String>['prismwalls.com', 'firestore.googleapis.com']);
    expect(checker.checkInterval, const Duration(seconds: 20));
    expect(checker.checkTimeout, const Duration(seconds: 3));
    for (final AddressCheckOption address in checker.addresses) {
      expect(address.timeout, const Duration(seconds: 3));
    }
  });

  group('InternetConnectivityService', () {
    late _MockInternetConnectionChecker checker;
    late DateTime now;
    late InternetConnectivityService service;

    setUp(() {
      checker = _MockInternetConnectionChecker();
      now = DateTime.utc(2026, 1, 1, 12);
      service = InternetConnectivityService.withClock(checker, now: () => now);
    });

    test('coalesces concurrent hasConnection calls into a single probe', () async {
      final completer = Completer<bool>();
      var calls = 0;
      when(() => checker.hasConnection).thenAnswer((_) {
        calls++;
        return completer.future;
      });

      final List<Future<bool>> futures = List<Future<bool>>.generate(10, (_) => service.hasConnection());
      expect(calls, 1);

      completer.complete(true);
      expect(await Future.wait(futures), List<bool>.filled(10, true));
      expect(calls, 1);
    });

    test('caches result for TTL and re-probes after TTL expires', () async {
      var calls = 0;
      when(() => checker.hasConnection).thenAnswer((_) async => (++calls).isOdd);

      expect(await service.hasConnection(), isTrue);
      expect(calls, 1);

      // Within 5s TTL -> cache hit.
      now = now.add(const Duration(seconds: 4, milliseconds: 999));
      expect(await service.hasConnection(), isTrue);
      expect(calls, 1);

      // At 5s -> TTL expired, re-probes.
      now = now.add(const Duration(milliseconds: 1));
      expect(await service.hasConnection(), isFalse);
      expect(calls, 2);
    });

    test('invalidateCache forces a fresh probe and prevents stale in-flight overwrite', () async {
      final firstProbe = Completer<bool>();
      var calls = 0;
      when(() => checker.hasConnection).thenAnswer((_) {
        calls++;
        return calls == 1 ? firstProbe.future : Future<bool>.value(false);
      });

      final Future<bool> pendingOld = service.hasConnection();
      service.invalidateCache();

      expect(await service.hasConnection(), isFalse);
      expect(calls, 2);

      // Old probe resolves late with stale true; must not overwrite cached false.
      firstProbe.complete(true);
      expect(await pendingOld, isTrue);
      expect(await service.hasConnection(), isFalse);
      expect(calls, 2);
    });

    test('onConnectionChange updates cached connectivity state automatically', () async {
      final controller = StreamController<InternetConnectionStatus>.broadcast();
      addTearDown(controller.close);
      when(() => checker.onStatusChange).thenAnswer((_) => controller.stream);
      when(() => checker.hasConnection).thenAnswer((_) async => true);

      // Populate cache as online.
      expect(await service.hasConnection(), isTrue);
      verify(() => checker.hasConnection).called(1);

      final List<bool> events = <bool>[];
      final StreamSubscription<bool> sub = service.onConnectionChange.listen(events.add);
      addTearDown(sub.cancel);

      controller.add(InternetConnectionStatus.disconnected);
      await Future<void>.delayed(Duration.zero);
      expect(events, <bool>[false]);
      expect(await service.hasConnection(), isFalse);
      verifyNever(() => checker.hasConnection);

      controller.add(InternetConnectionStatus.connected);
      await Future<void>.delayed(Duration.zero);
      expect(events, <bool>[false, true]);
      expect(await service.hasConnection(), isTrue);
      verifyNever(() => checker.hasConnection);
    });

    test('failed probe does not cache error and clears in-flight state', () async {
      var calls = 0;
      when(() => checker.hasConnection).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw const SocketException('dns failure');
        return true;
      });

      await expectLater(service.hasConnection(), throwsA(isA<SocketException>()));
      expect(await service.hasConnection(), isTrue);
      expect(calls, 2);
    });
  });
}
