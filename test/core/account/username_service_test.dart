import 'package:Prism/core/account/username_service.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeFirestoreClient firestore;

  setUp(() async {
    await getIt.reset();
    firestore = FakeFirestoreClient();
    getIt.registerSingleton<FirestoreClient>(firestore);
  });

  tearDown(() => getIt.reset());

  test('returns the server canonical winner, not the provisional initial candidate', () async {
    final service = UsernameService(
      request: (data) async {
        expect(data, <String, Object?>{'username': 'John', 'initial': true});
        return <String, Object?>{'username': 'John_abcd'};
      },
    );
    expect(await service.claim('John', initial: true), 'John_abcd');
  });

  test('a failed claim propagates without a client profile write', () async {
    final service = UsernameService(request: (_) async => throw StateError('already-exists'));
    await expectLater(service.claim('Taken'), throwsStateError);
    expect(firestore.writes, isEmpty);
  });

  test('invalid canonical responses never become usernames', () async {
    for (final Object? response in <Object?>[
      null,
      <String, Object?>{},
      <String, Object?>{'username': ''},
      <String, Object?>{'username': 'bad name'},
    ]) {
      await expectLater(UsernameService(request: (_) async => response).claim('Valid'), throwsStateError);
    }
  });

  test('unreleased reservations are unavailable even without a live profile', () async {
    firestore.docs['usernames'] = <String, Map<String, dynamic>>{
      'deleted': <String, dynamic>{'uid': 'gone'},
    };
    expect(await UsernameService().isAvailable('Deleted', 'me'), isFalse);
    expect(await UsernameService().isAvailable('Deleted', 'gone'), isTrue);
  });

  test('a historical reservation stays unavailable unless the registry belongs to the current user', () async {
    firestore.docs['usernames'] = <String, Map<String, dynamic>>{
      'reuse': <String, dynamic>{'uid': 'gone'},
    };
    expect(await UsernameService().isAvailable('Reuse', 'me'), isFalse);
    expect(await UsernameService().isAvailable('Reuse', 'gone'), isTrue);
    firestore.docs['usernames']!['reuse'] = <String, dynamic>{'uid': 'newOwner'};
    expect(await UsernameService().isAvailable('Reuse', 'me'), isFalse);
    firestore.docs['usernames']!['reuse'] = <String, dynamic>{};
    expect(await UsernameService().isAvailable('Reuse', 'me'), isFalse);
    expect(firestore.writes, isEmpty);
  });

  test('availability rereads the public reservation registry when ownership changes', () async {
    firestore.docs['usernames'] = <String, Map<String, dynamic>>{
      'reuse': <String, dynamic>{'uid': 'gone'},
    };
    expect(await UsernameService().isAvailable('Reuse', 'me'), isFalse);
    firestore.docs['usernames']!['reuse'] = <String, dynamic>{'uid': 'newOwner'};
    expect(await UsernameService().isAvailable('Reuse', 'me'), isFalse);
  });

  test('the transport calls claimUsername without writing profiles', () async {
    final backend = CoinsTestBackend();
    await backend.install();
    backend.onCall = (name, parameters) async {
      expect(name, 'claimUsername');
      expect(parameters, <String, dynamic>{'username': 'NewName'});
      return <String, dynamic>{'username': 'NewName', 'usernameLower': 'newname'};
    };
    expect(await UsernameService().claim('NewName'), 'NewName');
    expect(firestore.writes, isEmpty);
  });

  test('isAllCapsUsername shouts only with three or more letters and no lowercase letter', () {
    expect(isAllCapsUsername('AKSHAY'), isTrue);
    expect(isAllCapsUsername('ABC_123'), isTrue);
    expect(isAllCapsUsername('NASA'), isTrue);
    expect(isAllCapsUsername('AB_12'), isFalse);
    expect(isAllCapsUsername('Akshay'), isFalse);
    expect(isAllCapsUsername('akshay'), isFalse);
    expect(isAllCapsUsername('123_456'), isFalse);
  });

  test('claim tracks analytics only while ownsSession returns true', () async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);

    final UsernameService ok = UsernameService(request: (_) async => <String, Object?>{'username': 'prism_user'});
    final UsernameService failing = UsernameService(request: (_) async => throw StateError('taken'));

    expect(await ok.claim('prism_user', ownsSession: () => false), 'prism_user');
    await expectLater(failing.claim('prism_user', ownsSession: () => false), throwsStateError);
    expect(analytics.events.whereType<UsernameClaimResultEvent>(), isEmpty);

    expect(await ok.claim('prism_user', ownsSession: () => true), 'prism_user');
    await expectLater(failing.claim('prism_user', ownsSession: () => true), throwsStateError);
    expect(analytics.events.whereType<UsernameClaimResultEvent>().map((event) => event.result), <BinaryResultValue>[
      BinaryResultValue.success,
      BinaryResultValue.failure,
    ]);
  });
}
