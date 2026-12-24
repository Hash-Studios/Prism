import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter_test/flutter_test.dart';

class _SpecFirestore extends Fake implements FirestoreClient {
  FirestoreQuerySpec? spec;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    this.spec = spec;
    return <T>[
      map(<String, dynamic>{'status': 'frozen', 'startsAt': 1000, 'endsAt': 2000}, '2027-W01'),
    ];
  }
}

void main() {
  Future<PlaceResult> placeWith(Future<Object?> Function(String, Map<String, Object?>) call) =>
      PlaceRepository.withCaller(
        _SpecFirestore(),
        call,
      ).place(x: 1, y: 2, colour: 3, requestId: 'r', weekKey: '2027-W01');

  test('placePixel carries the week the user was looking at', () async {
    Map<String, Object?>? sent;
    await placeWith((String name, Map<String, Object?> data) async {
      sent = data;
      return <String, Object?>{'ok': true, 'nextAtMs': 5, 'cooldownMs': 180000};
    });
    expect(sent!['weekKey'], '2027-W01');
  });

  test('a transport failure is unconfirmed, a definite refusal is not', () async {
    for (final String code in <String>['unavailable', 'deadline-exceeded', 'internal']) {
      final PlaceResult result = await placeWith(
        (_, _) async => throw cf.FirebaseFunctionsException(code: code, message: ''),
      );
      expect((result as PlaceRefused).refusal, PlaceRefusal.unconfirmed, reason: code);
    }
    expect(
      ((await placeWith((_, _) async => throw StateError('socket'))) as PlaceRefused).refusal,
      PlaceRefusal.unconfirmed,
    );
    expect(((await placeWith((_, _) async => null)) as PlaceRefused).refusal, PlaceRefusal.unconfirmed);
    final PlaceResult denied = await placeWith(
      (_, _) async => throw cf.FirebaseFunctionsException(code: 'invalid-argument', message: ''),
    );
    expect((denied as PlaceRefused).refusal, PlaceRefusal.failed);
    final PlaceResult closed = await placeWith(
      (_, _) async => <String, Object?>{'ok': false, 'reason': 'place_closed'},
    );
    expect((closed as PlaceRefused).refusal, PlaceRefusal.closed);
    final PlaceResult guest = await placeWith(
      (_, _) async => throw cf.FirebaseFunctionsException(code: 'unauthenticated', message: ''),
    );
    expect((guest as PlaceRefused).refusal, PlaceRefusal.guest);
  });

  test('latestFrozen asks for the newest frozen canvas only', () async {
    final _SpecFirestore firestore = _SpecFirestore();
    final PlaceCanvas? canvas = await PlaceRepository.withCaller(firestore, (_, _) async => null).latestFrozen();
    expect(canvas?.weekKey, '2027-W01');
    final FirestoreQuerySpec spec = firestore.spec!;
    expect(spec.limit, 1);
    expect(spec.filters.single.field, 'status');
    expect(spec.filters.single.value, 'frozen');
    expect(spec.orderBy.single.field, 'endsAt');
    expect(spec.orderBy.single.descending, isTrue);
  });
}
