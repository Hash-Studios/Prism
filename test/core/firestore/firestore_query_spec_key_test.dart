import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FirestoreQuerySpec spec({List<FirestoreFilter>? filters, List<FirestoreOrderBy>? orderBy, List<Object?>? cursor}) =>
      FirestoreQuerySpec(
        collection: 'walls',
        sourceTag: 'test',
        filters: filters ?? <FirestoreFilter>[],
        orderBy: orderBy ?? <FirestoreOrderBy>[],
        startAfterFieldValues: cursor,
      );

  /// Changes an input in place after both keys were read, and expects the keys of a new spec with the same inputs.
  void expectFollowsChange(FirestoreQuerySpec changed, void Function() change, FirestoreQuerySpec Function() fresh) {
    final (String, String) before = (changed.cacheKey, changed.filtersHash);
    change();
    expect(changed.cacheKey, fresh().cacheKey);
    expect(changed.filtersHash, fresh().filtersHash);
    expect(changed.cacheKey, isNot(before.$1));
    expect(changed.filtersHash, isNot(before.$2));
  }

  test('an unchanged spec returns the same key object without encoding again', () {
    final FirestoreQuerySpec query = spec(
      filters: <FirestoreFilter>[
        FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: <Object?>['a', 1, DateTime.utc(2026)]),
      ],
      orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
      cursor: <Object?>[
        <String, Object?>{'id': 'wall-1'},
      ],
    );
    expect(identical(query.cacheKey, query.cacheKey), isTrue);
    expect(identical(query.filtersHash, query.filtersHash), isTrue);
  });

  test('no cursor change in place returns an old key, also when string hashes collide', () {
    final List<Object?> cursor = <Object?>['wall-0'];
    final FirestoreQuerySpec query = spec(cursor: cursor);
    final Map<String, String> ownerOfKey = <String, String>{};
    // `wall-361` and `wall-14860` had the same hash on the pinned Dart VM.
    for (final String id in <String>['wall-361', 'wall-14860', for (var i = 0; i < 2000; i++) 'wall-$i']) {
      cursor[0] = id;
      expect(ownerOfKey.putIfAbsent(query.cacheKey, () => id), id);
    }
  });

  test('1 and 1.0 keep different keys, as they encode differently', () {
    final List<Object?> cursor = <Object?>[1];
    expectFollowsChange(spec(cursor: cursor), () => cursor[0] = 1.0, () => spec(cursor: <Object?>[1.0]));
  });

  test('a change inside a filter value, a map or the sort order gives a new key', () {
    final List<Object?> ids = <Object?>['a', 'b'];
    final List<FirestoreFilter> filters = <FirestoreFilter>[
      FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: ids),
    ];
    expectFollowsChange(
      spec(filters: filters),
      () => ids[1] = 'c',
      () => spec(
        filters: const <FirestoreFilter>[
          FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: <Object?>['a', 'c']),
        ],
      ),
    );

    final Map<String, Object?> nested = <String, Object?>{'x': 1};
    expectFollowsChange(
      spec(cursor: <Object?>[nested]),
      () => nested['x'] = 2,
      () => spec(
        cursor: <Object?>[
          <String, Object?>{'x': 2},
        ],
      ),
    );

    final List<Object?> mapKey = <Object?>['x'];
    expectFollowsChange(
      spec(
        cursor: <Object?>[
          <Object?, Object?>{mapKey: 1},
        ],
      ),
      () => mapKey[0] = 'y',
      () => spec(
        cursor: <Object?>[
          <Object?, Object?>{
            <Object?>['y']: 1,
          },
        ],
      ),
    );

    final List<FirestoreOrderBy> orderBy = <FirestoreOrderBy>[const FirestoreOrderBy(field: 'createdAt')];
    expectFollowsChange(
      spec(orderBy: orderBy),
      () => orderBy[0] = const FirestoreOrderBy(field: 'createdAt', descending: true),
      () => spec(orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)]),
    );
  });

  test('a set value that changes in place is never read from an old key', () {
    final Set<String> ids = <String>{'a'};
    final List<FirestoreFilter> filters = <FirestoreFilter>[
      FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: ids),
    ];
    expectFollowsChange(
      spec(filters: filters),
      () => ids.add('b'),
      () => spec(
        filters: const <FirestoreFilter>[
          FirestoreFilter(field: 'id', op: FirestoreFilterOp.whereIn, value: <String>['a', 'b']),
        ],
      ),
    );
  });
}
