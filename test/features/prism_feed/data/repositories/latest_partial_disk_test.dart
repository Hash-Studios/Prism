// ignore_for_file: subtype_of_sealed_class, avoid_implementing_value_types, must_be_immutable
import 'package:Prism/core/firestore/firestore_telemetry.dart';
import 'package:Prism/core/firestore/firestore_tracked_client.dart';
import 'package:Prism/features/prism_feed/data/repositories/prism_wallpaper_repository_impl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../support/fake_feed_cache_local_data_source.dart';
import '../../../../support/fake_user_block_repository.dart';

class _Db extends Mock implements FirebaseFirestore {}

class _Snap extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

class _Doc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _Sink implements FirestoreTelemetrySink {
  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {}
}

/// Every filter, order and limit returns this query. The disk holds 2 older walls, the server holds the newest 24.
/// While [offline], the default source answers from the disk without an error, as the SDK does.
class _Walls extends Mock implements CollectionReference<Map<String, dynamic>> {
  bool offline = false;

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #get) {
      final GetOptions? o = i.positionalArguments.isEmpty ? null : i.positionalArguments.first as GetOptions?;
      if (offline && o?.source == Source.server) {
        return Future<QuerySnapshot<Map<String, dynamic>>>.error(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        );
      }
      final List<String> ids = offline || o?.source == Source.cache
          ? <String>['old-1', 'old-2']
          : List<String>.generate(24, (n) => 'new-$n');
      return Future<QuerySnapshot<Map<String, dynamic>>>.value(_snap(ids));
    }
    return this;
  }
}

QuerySnapshot<Map<String, dynamic>> _snap(List<String> ids) {
  final _Snap s = _Snap();
  final docs = ids.map((id) {
    final _Doc d = _Doc();
    when(() => d.id).thenReturn(id);
    when(() => d.exists).thenReturn(true);
    when(
      () => d.data(),
    ).thenReturn(<String, dynamic>{'id': id, 'review': true, 'wallpaper_thumb': 'https://e.test/$id'});
    return d;
  }).toList();
  when(() => s.docs).thenReturn(docs);
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Latest shows the newest page when the disk holds only two older walls', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    final result = await repo.fetchFeed(refresh: true);
    expect(result.data!.map((w) => w.id).first, 'new-0');
    expect(result.data, hasLength(24));
    expect(repo.hasMore, isTrue);
  });

  test('an offline refresh of Latest shows the saved page and does not replace it with the disk rows', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      FakeFeedCacheLocalDataSource(),
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    await repo.fetchFeed(refresh: true);
    walls.offline = true;

    for (int refresh = 0; refresh < 2; refresh++) {
      final result = await repo.fetchFeed(refresh: true);
      expect(result.data, hasLength(24));
      expect(result.isStale, isTrue);
      expect(repo.hasMore, isTrue);
    }
  });

  test('an offline next page of Latest fails and does not end the list', () async {
    final _Db db = _Db();
    final _Walls walls = _Walls();
    when(() => db.collection('walls')).thenReturn(walls);
    final cache = FakeFeedCacheLocalDataSource();
    final repo = PrismWallpaperRepositoryImpl(
      FirestoreTrackedClient(db, _Sink()),
      cache,
      FakeUserBlockRepository.pending()..completeInitial(<String>{}),
    );
    await repo.fetchFeed(refresh: true);
    final Object? saved = cache.snapshots['prism/main']!.payload;
    walls.offline = true;

    expect((await repo.fetchFeed(refresh: false)).isFailure, isTrue);
    expect(repo.hasMore, isTrue);
    expect(cache.snapshots['prism/main']!.payload, saved);
  });
}
