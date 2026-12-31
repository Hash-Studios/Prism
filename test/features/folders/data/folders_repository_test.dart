import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/data/repositories/folders_repository_impl.dart';
import 'package:Prism/features/folders/data/repositories/public_folders_repository_impl.dart';
import 'package:Prism/features/folders/data/repositories/shared_folders_repository_impl.dart';
import 'package:Prism/features/folders/domain/entities/discover_folder.dart';
import 'package:Prism/features/folders/domain/entities/folder_edit.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/offline_sdk_firestore_client.dart';
import '../../favourite_walls/support/fav_fixtures.dart';

class _Batch implements FirestoreBatch {
  final List<({String op, String collection, String id, Map<String, dynamic>? data})> writes = [];

  @override
  void addDoc(String collection, Map<String, dynamic> data) => throw UnimplementedError();

  @override
  void setDoc(String collection, String id, Map<String, dynamic> data) =>
      writes.add((op: 'set', collection: collection, id: id, data: data));

  @override
  void updateDoc(String collection, String id, Map<String, dynamic> data) =>
      writes.add((op: 'update', collection: collection, id: id, data: data));

  @override
  void deleteDoc(String collection, String id) =>
      writes.add((op: 'delete', collection: collection, id: id, data: null));
}

class _Client extends FakeFirestoreClient {
  _Client()
    : super(
        docs: <String, Map<String, Map<String, dynamic>>>{
          FirebaseCollections.folders: <String, Map<String, dynamic>>{
            'a': <String, dynamic>{'ownerId': 'u1'},
          },
        },
      );

  final List<({String tag, _Batch batch})> batches = [];
  Future<void> Function(int)? onCommit;
  Map<String, Map<String, Object?>>? cachedMembership;
  Object? membershipError;
  Completer<void>? queryGate;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    await queryGate?.future;
    return super.query(spec, map);
  }

  @override
  Future<void> runBatch(Future<void> Function(FirestoreBatch batch) action, {required String sourceTag}) async {
    final batch = _Batch();
    batches.add((tag: sourceTag, batch: batch));
    await action(batch);
    await onCommit?.call(batches.length);
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, dynamic> data, String docId) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    Duration? cacheWindow,
  }) {
    final Map<String, Object?>? disk = cachedMembership?[id];
    if (disk != null && (preferCacheFirst || membershipError != null)) {
      return Future<T?>.value(map(disk, id));
    }
    if (membershipError case final error?) return Future.error(error);
    return super.getById(collection, id, map, sourceTag: sourceTag, preferCacheFirst: preferCacheFirst);
  }
}

FolderEntity _folder() => FolderEntity(
  id: 'a',
  ownerId: 'u1',
  name: 'A',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  itemCount: 0,
  covers: const [],
);

typedef _ItemRow = ({String collection, String id, Map<String, dynamic> data});

List<FakeDocRow> _queryItems(FirestoreQuerySpec spec, List<_ItemRow> rows) {
  final List<FirestoreFilter> ownerFilters = spec.filters.where((filter) => filter.field == 'ownerId').toList();
  if (ownerFilters.length > 1) throw StateError('Unexpected folder item filters: $ownerFilters');
  final FirestoreFilter? ownerFilter = ownerFilters.isEmpty ? null : ownerFilters.single;
  if (ownerFilter != null &&
      ownerFilter.op != FirestoreFilterOp.isEqualTo &&
      ownerFilter.op != FirestoreFilterOp.isNotEqualTo) {
    throw StateError('Unexpected folder item filter: ${ownerFilter.field} ${ownerFilter.op}');
  }
  final List<_ItemRow> matches = rows.where((row) {
    if (row.collection != spec.collection || ownerFilter == null) return row.collection == spec.collection;
    final Object? ownerId = row.data['ownerId'];
    return switch (ownerFilter.op) {
      FirestoreFilterOp.isEqualTo => ownerId == ownerFilter.value,
      FirestoreFilterOp.isNotEqualTo => ownerId != null && ownerId != ownerFilter.value,
      _ => false,
    };
  }).toList();
  if (spec.orderBy.length > 1) throw StateError('Unexpected folder item ordering: ${spec.orderBy}');
  if (spec.orderBy case [final FirestoreOrderBy order]) {
    if (order.field != 'addedAt') throw StateError('Unexpected folder item order: ${order.field}');
    matches.sort((a, b) {
      final int comparison = (a.data['addedAt'] as DateTime).compareTo(b.data['addedAt'] as DateTime);
      return order.descending ? -comparison : comparison;
    });
  }
  return matches.take(spec.limit ?? matches.length).map((row) => (id: row.id, data: row.data)).toList();
}

List<_ItemRow> _itemRows() => <_ItemRow>[
  (
    collection: FirebaseCollections.folderItems('a'),
    id: 'prism_old',
    data: {'id': 'old', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026)},
  ),
  (
    collection: FirebaseCollections.folderItems('a'),
    id: 'prism_other_owner',
    data: {'id': 'other', 'provider': 'Prism', 'ownerId': 'u2', 'addedAt': DateTime.utc(2026, 3)},
  ),
  (
    collection: FirebaseCollections.folderItems('b'),
    id: 'prism_other_folder',
    data: {'id': 'other_folder', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026, 4)},
  ),
  (
    collection: FirebaseCollections.folderItems('a'),
    id: 'prism_new',
    data: {'id': 'new', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026, 2)},
  ),
  (
    collection: FirebaseCollections.folderItems('a'),
    id: 'prism_middle',
    data: {'id': 'middle', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026, 1, 15)},
  ),
];

class _NoPublicFolders implements PublicFoldersRepository {
  @override
  Future<Result<Set<String>>> fetchFollowedIds(String userId) async => Result.success(<String>{});

  @override
  Future<Result<FolderDiscoverLists>> fetchDiscover() async => Result.success(FolderDiscoverLists.empty);

  @override
  Future<void> recordSignal(String folderId, FolderSignal signal) async {}

  @override
  Future<Result<PublicFolderEntity?>> fetchFolder(String folderId) async => Result.success<PublicFolderEntity?>(null);

  @override
  Future<Result<List<PublicFolderWall>>> fetchWallIds(String folderId) async => Result.success(<PublicFolderWall>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchOwnerFolders(String ownerId) async =>
      Result.success(<PublicFolderEntity>[]);

  @override
  Future<Result<List<PublicFolderEntity>>> fetchFollowedFolders(String userId) async =>
      Result.success(<PublicFolderEntity>[]);

  @override
  Future<Result<bool>> isFollowing(String folderId, String userId) async => Result.success(false);

  @override
  Future<Result<void>> setFollowing(String folderId, {required bool following}) async => Result.success<void>(null);

  @override
  Future<Result<bool>> setPublic(String folderId, {required bool isPublic}) async => Result.success(isPublic);
}

void main() {
  test('a failed second organize commit retains committed progress and retries without losing sections', () async {
    List<FolderSection> storedSections = const <FolderSection>[FolderSection(id: 'existing', name: 'Existing')];
    final Map<String, String> storedSectionOf = <String, String>{};
    final client = _Client()
      ..onQuery = (spec) => spec.collection == FirebaseCollections.folders
          ? <FakeDocRow>[
              (
                id: 'a',
                data: <String, dynamic>{
                  'ownerId': 'u1',
                  'itemCount': 401,
                  'sections': storedSections.map((section) => section.toDoc()).toList(),
                },
              ),
            ]
          : <FakeDocRow>[
              for (int i = 0; i < 401; i++)
                (
                  id: 'prism_$i',
                  data: <String, dynamic>{
                    'id': '$i',
                    'provider': 'Prism',
                    'ownerId': 'u1',
                    if (storedSectionOf['prism_$i'] case final String sectionId) 'sectionId': sectionId,
                  },
                ),
            ];
    client.onCommit = (number) async {
      if (number == 2) throw StateError('Second commit failed');
      for (final write in client.batches.last.batch.writes) {
        if (write.collection == FirebaseCollections.folders) {
          storedSections = folderSectionsFromDoc(write.data!['sections']);
        } else {
          storedSectionOf[write.id] = write.data!['sectionId'] as String;
        }
      }
    };
    final bloc = FoldersBloc(FoldersRepositoryImpl(client), _NoPublicFolders());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    final edit = SuggestionsAccepted(<AcceptedGroup>[
      AcceptedGroup(sectionId: 's1', name: 'Dark', itemKeys: <String>[for (int i = 0; i < 401; i++) 'prism_$i']),
    ]);

    expect(await bloc.run((id) => FoldersEvent.organizeRequested(folderId: 'a', edit: edit, operationId: id)), isFalse);
    expect(storedSections, const <FolderSection>[
      FolderSection(id: 'existing', name: 'Existing'),
      FolderSection(id: 's1', name: 'Dark'),
    ]);
    expect(storedSectionOf, <String, String>{for (int i = 0; i < 399; i++) 'prism_$i': 's1'});
    expect(bloc.state.folder('a')!.sections, storedSections);
    expect(bloc.state.itemSections['a'], storedSectionOf);

    expect(await bloc.run((id) => FoldersEvent.organizeRequested(folderId: 'a', edit: edit, operationId: id)), isTrue);
    expect(storedSections, const <FolderSection>[
      FolderSection(id: 'existing', name: 'Existing'),
      FolderSection(id: 's1', name: 'Dark'),
    ]);
    expect(storedSectionOf, <String, String>{for (int i = 0; i < 401; i++) 'prism_$i': 's1'});
    expect(bloc.state.folder('a')!.sections, storedSections);
    expect(bloc.state.itemSections['a'], storedSectionOf);
  });

  test('sign-out stops organizing after the pending chunk', () async {
    final gate = Completer<void>();
    final client = _Client()
      ..onQuery = (spec) => spec.collection == FirebaseCollections.folders
          ? <FakeDocRow>[
              (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'itemCount': 401}),
            ]
          : <FakeDocRow>[
              for (int i = 0; i < 401; i++)
                (id: 'prism_$i', data: <String, dynamic>{'id': '$i', 'provider': 'Prism', 'ownerId': 'u1'}),
            ];
    final bloc = FoldersBloc(FoldersRepositoryImpl(client), _NoPublicFolders());
    addTearDown(bloc.close);
    await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    client.onCommit = (_) => gate.future;
    final organizing = bloc.run(
      (id) => FoldersEvent.organizeRequested(
        folderId: 'a',
        edit: SuggestionsAccepted(<AcceptedGroup>[
          AcceptedGroup(sectionId: 's1', name: 'Dark', itemKeys: <String>[for (int i = 0; i < 401; i++) 'prism_$i']),
        ]),
        operationId: id,
      ),
    );
    await pumpEventQueue();
    expect(client.batches, hasLength(1));

    bloc.add(const FoldersEvent.cleared());
    await pumpEventQueue();
    gate.complete();
    expect(await organizing, isFalse);
    await pumpEventQueue();
    expect(client.batches, hasLength(1));
    expect(bloc.state, FoldersState.initial());
  });

  for (final holdQuery in <bool>[true, false]) {
    test('sign-out stops delete after the pending ${holdQuery ? 'query' : 'chunk'}', () async {
      final gate = Completer<void>();
      final client = _Client()
        ..onQuery = ((spec) => spec.collection == FirebaseCollections.folders
            ? <FakeDocRow>[
                (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'A', 'itemCount': 401}),
              ]
            : List.generate(401, (index) => (id: 'prism_$index', data: <String, dynamic>{})));
      final bloc = FoldersBloc(FoldersRepositoryImpl(client), _NoPublicFolders());
      addTearDown(bloc.close);
      await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      if (holdQuery) {
        client.queryGate = gate;
      } else {
        client.onCommit = (_) => gate.future;
      }
      final deleting = bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'a', operationId: id));
      await pumpEventQueue();
      expect(client.batches.length, holdQuery ? 0 : 1);

      bloc.add(const FoldersEvent.cleared());
      await pumpEventQueue();
      gate.complete();
      expect(await deleting, isFalse);
      await pumpEventQueue();
      expect(client.batches.length, holdQuery ? 0 : 1);
      expect(bloc.state, FoldersState.initial());
    });
  }

  test('folder item mapping preserves the source wallpaper document id', () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_wall', data: {'id': 'wall', 'provider': 'Prism', 'wallpaperDocumentId': 'source-document'}),
      ];
    final repository = FoldersRepositoryImpl(client);
    final result = await repository.fetchItems('a', userId: 'u1');
    expect((result.data!.single.wall as PrismFavouriteWall).wallpaper.firestoreDocumentId, 'source-document');
    await repository.createFolder(_folder(), firstWall: result.data!.single.wall);
    final item = client.batches.single.batch.writes.last;
    expect(item.id, 'prism_wall');
    expect(item.data?['wallpaperDocumentId'], 'source-document');
    expect(item.data?['ownerId'], 'u1');
    expect(item.data?['addedAt'], FieldValue.serverTimestamp());

    await repository.addItem(_folder(), result.data!.single.wall, userId: _folder().ownerId);
    final addedItem = client.batches.last.batch.writes.first;
    expect(addedItem.collection, FirebaseCollections.folderItems('a'));
    expect(addedItem.data?['ownerId'], 'u1');
    expect(addedItem.data?['addedAt'], FieldValue.serverTimestamp());
  });

  test('pinned favourites omit pinnedAt from folder items on both write paths', () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_wall', data: {'id': 'wall', 'provider': 'Prism'}),
      ];
    final repository = FoldersRepositoryImpl(client);
    final fetched = await repository.fetchItems('a', userId: 'u1');
    final wall = fetched.data!.single.wall.withPinnedAt(DateTime.utc(2026));

    await repository.createFolder(_folder(), firstWall: wall);
    final createItem = client.batches.single.batch.writes.last;
    expect(createItem.data, isNot(contains('pinnedAt')));

    await repository.addItem(_folder(), wall, userId: _folder().ownerId);
    final addItem = client.batches.last.batch.writes.first;
    expect(addItem.data, isNot(contains('pinnedAt')));
  });

  test('a limited item read asks Firestore for only that many owned items, newest first', () async {
    final client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows());
    final result = await FoldersRepositoryImpl(client).fetchItems('a', userId: 'u1', limit: 1);

    final spec = client.querySpecs.single;
    expect(spec.sourceTag, 'folders.fetch_items');
    expect(spec.filters.single.field, 'ownerId');
    expect(spec.filters.single.value, 'u1');
    expect(spec.orderBy.single.field, 'addedAt');
    expect(spec.orderBy.single.descending, isTrue);
    expect(spec.limit, 1);
    expect(result.data?.map((item) => item.wall.id), <String>['new']);
  });

  test('unlimited and under-limit reads return all owned items newest first', () async {
    final client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows());
    final repository = FoldersRepositoryImpl(client);

    expect((await repository.fetchItems('a', userId: 'u1')).data?.map((item) => item.wall.id), <String>[
      'new',
      'middle',
      'old',
    ]);
    expect((await repository.fetchItems('a', userId: 'u1', limit: 5)).data?.map((item) => item.wall.id), <String>[
      'new',
      'middle',
      'old',
    ]);
    expect(client.querySpecs.map((spec) => spec.limit), <int?>[null, 5]);
  });

  test('an over-limit read returns only the newest owned items', () async {
    final client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows());
    final result = await FoldersRepositoryImpl(client).fetchItems('a', userId: 'u1', limit: 2);

    expect(result.data?.map((item) => item.wall.id), <String>['new', 'middle']);
  });

  test("an editor reads the owner's items, newest first", () async {
    final client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows());
    final result = await FoldersRepositoryImpl(client).fetchItems('a', userId: 'u3');

    expect(result.data?.map((item) => item.wall.id), <String>['new', 'middle', 'old']);
  });

  test('an item read of a folder that is gone returns null without a query', () async {
    final client = _Client()..onQuery = (_) => throw StateError('queried a missing folder');
    final result = await FoldersRepositoryImpl(client).fetchItems('missing', userId: 'u1');

    expect(result.isSuccess, isTrue);
    expect(result.data, isNull);
  });

  test("an editor writes only the item, as the folder owner's item added by the editor", () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_wall', data: {'id': 'wall', 'provider': 'Prism'}),
      ];
    final repository = FoldersRepositoryImpl(client);
    final wall = (await repository.fetchItems('a', userId: 'u1')).data!.single.wall;

    await repository.addItem(_folder(), wall, userId: 'editor');
    expect(client.batches.last.batch.writes.map((write) => (write.op, write.collection, write.id)), [
      ('set', FirebaseCollections.folderItems('a'), 'prism_wall'),
    ]);
    expect(client.batches.last.batch.writes.single.data?['ownerId'], 'u1');
    expect(client.batches.last.batch.writes.single.data?['addedBy'], 'editor');

    await repository.removeItem(_folder(), wall, userId: 'editor');
    expect(client.batches.last.batch.writes.map((write) => (write.op, write.collection, write.id)), [
      ('delete', FirebaseCollections.folderItems('a'), 'prism_wall'),
    ]);
  });

  test('the owner writes the item with addedBy and the folder counts in one batch', () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_wall', data: {'id': 'wall', 'provider': 'Prism'}),
      ];
    final repository = FoldersRepositoryImpl(client);
    final wall = (await repository.fetchItems('a', userId: 'u1')).data!.single.wall;

    await repository.addItem(_folder(), wall, userId: 'u1');
    expect(client.batches.last.batch.writes.map((write) => (write.op, write.collection, write.id)), [
      ('set', FirebaseCollections.folderItems('a'), 'prism_wall'),
      ('update', FirebaseCollections.folders, 'a'),
    ]);
    expect(client.batches.last.batch.writes.first.data?['addedBy'], 'u1');
  });

  test('item mapping preserves SDK-supplied order when pending addedAt maps to null', () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_pending', data: {'id': 'pending', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': null}),
        (id: 'prism_new', data: {'id': 'new', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026, 2)}),
        (id: 'prism_old', data: {'id': 'old', 'provider': 'Prism', 'ownerId': 'u1', 'addedAt': DateTime.utc(2026)}),
      ];
    final result = await FoldersRepositoryImpl(client).fetchItems('a', userId: 'u1');

    expect(result.data?.map((item) => item.wall.id), <String>['pending', 'new', 'old']);
  });

  test('a denied item read means the folder is gone while other read failures still fail', () async {
    final client = _Client()..queryError = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    final repository = FoldersRepositoryImpl(client);
    final denied = await repository.fetchItems('a', userId: 'u1', limit: 1);
    expect(denied.isSuccess, isTrue);
    expect(denied.data, isNull);

    client.queryError = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    expect((await repository.fetchItems('a', userId: 'u1', limit: 1)).isFailure, isTrue);
  });

  test('wrapped Firestore item read errors map permission denied to absent and preserve other failures', () async {
    final client = _Client();
    final repository = FoldersRepositoryImpl(client);

    client.queryError = FirestoreError(code: 'permission-denied', message: 'blocked');
    final denied = await repository.fetchItems('a', userId: 'u1');
    expect(denied.isSuccess, isTrue);
    expect(denied.data, isNull);

    for (final code in <String>['unavailable', 'failed-precondition']) {
      client.queryError = FirestoreError(code: code, message: code);
      expect((await repository.fetchItems('a', userId: 'u1')).isFailure, isTrue);
    }
  });

  test('delete lists only items owned by this user and stops before parent on chunk failure', () async {
    final client = _Client()
      ..onQuery = ((_) => List.generate(401, (index) => (id: 'prism_$index', data: <String, dynamic>{})))
      ..onCommit = (number) async {
        if (number == 2) throw StateError('chunk rejected');
      };
    final result = await FoldersRepositoryImpl(client).deleteFolder('a', userId: 'u1');

    expect(result.isFailure, isTrue);
    expect(client.querySpecs.single.filters.single.field, 'ownerId');
    expect(client.querySpecs.single.filters.single.value, 'u1');
    expect(client.batches.map((entry) => entry.tag), <String>['folders.delete.items', 'folders.delete.items']);
    expect(client.batches.first.batch.writes, hasLength(400));
    expect(client.batches.last.batch.writes, hasLength(1));
    expect(
      client.batches
          .expand((entry) => entry.batch.writes)
          .where((write) => write.collection == FirebaseCollections.folders),
      isEmpty,
    );
  });

  test('expired membership asks for a live result but still has SDK fallback offline', () async {
    DateTime now = DateTime.utc(2026);
    final client = _Client()..docs[FirebaseCollections.folderItems('a')] = {'prism_old': <String, Object?>{}};
    final repo = FoldersRepositoryImpl(client, now: () => now);
    Future<Set<String>?> containing() async => (await repo.foldersContaining(['a'], 'prism_old')).data;

    expect(await containing(), {'a'});
    client.cachedMembership = {'prism_old': <String, Object?>{}};
    client.docs[FirebaseCollections.folderItems('a')]!.clear();
    expect(await containing(), {'a'});
    now = now.add(const Duration(seconds: 61));

    expect(await containing(), isEmpty);
    now = now.add(const Duration(seconds: 61));
    client.membershipError = FirestoreError(code: 'unavailable', message: 'offline');
    expect(await containing(), {'a'});
  });

  test('adding one item does not renew an expired full membership read', () async {
    final dir = Directory.systemTemp.createTempSync('prism-folder-membership');
    addTearDown(() => dir.deleteSync(recursive: true));
    DateTime now = DateTime.utc(2026);
    final client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows().take(1).toList());
    final repo = FoldersRepositoryImpl(
      client,
      store: DurableJsonStore('folders', directory: dir),
      now: () => now,
    );
    expect((await repo.fetchItems('a', userId: 'u1')).data, hasLength(1));

    client.docs[FirebaseCollections.folderItems('a')] = {'prism_new': <String, Object?>{}};
    now = now.add(const Duration(seconds: 61));
    final local = prismFav('local');
    expect((await repo.addItem(_folder(), local, userId: 'u1')).isSuccess, isTrue);

    expect((await repo.foldersContaining(['a'], folderItemKey(local))).data, {'a'});
    expect((await repo.foldersContaining(['a'], 'prism_new')).data, {'a'});
    await repo.readCachedFolders('u1');
  });

  test('denied orphan membership is absent while other read failures still fail', () async {
    final client = _Client()..membershipError = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    final repository = FoldersRepositoryImpl(client);
    final denied = await repository.foldersContaining(<String>['a'], 'prism_old');
    expect(denied.isSuccess, isTrue);
    expect(denied.data, isEmpty);

    client.membershipError = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    expect((await repository.foldersContaining(<String>['a'], 'prism_old')).isFailure, isTrue);
  });

  test('organize with sections only writes one batch holding one folder update', () async {
    final client = _Client();
    final result = await FoldersRepositoryImpl(client).organize(
      _folder(),
      userId: 'u1',
      sections: const <FolderSection>[
        FolderSection(id: 's1', name: 'Dark'),
        FolderSection(id: 's2', name: 'Light'),
      ],
    );

    expect(result.isSuccess, isTrue);
    expect(client.batches, hasLength(1));
    final writes = client.batches.single.batch.writes;
    expect(writes, hasLength(1));
    expect(writes.single.op, 'update');
    expect(writes.single.collection, FirebaseCollections.folders);
    expect(writes.single.id, 'a');
    expect(writes.single.data, <String, dynamic>{
      'sections': <Map<String, String>>[
        <String, String>{'id': 's1', 'name': 'Dark'},
        <String, String>{'id': 's2', 'name': 'Light'},
      ],
    });
  });

  test('organize moves write sectionId on each item and a null move deletes it', () async {
    final client = _Client();
    final result = await FoldersRepositoryImpl(
      client,
    ).organize(_folder(), userId: 'u1', moves: <String, String?>{'prism_a': 's1', 'prism_b': null});

    expect(result.isSuccess, isTrue);
    expect(client.batches, hasLength(1));
    final writes = client.batches.single.batch.writes;
    expect(writes, hasLength(2));
    expect(writes[0].op, 'update');
    expect(writes[0].collection, FirebaseCollections.folderItems('a'));
    expect(writes[0].id, 'prism_a');
    expect(writes[0].data, <String, dynamic>{'sectionId': 's1'});
    expect(writes[1].id, 'prism_b');
    expect(writes[1].data!['sectionId'], isA<FieldValue>());
    expect(writes[1].data!['sectionId'], isNot(isA<String>()));
  });

  test('organize with sections and 401 moves splits into batches of 400 then 2', () async {
    final client = _Client();
    final moves = <String, String?>{for (var i = 0; i < 401; i++) 'prism_$i': 's1'};
    final result = await FoldersRepositoryImpl(client).organize(
      _folder(),
      userId: 'u1',
      sections: const <FolderSection>[FolderSection(id: 's1', name: 'Dark')],
      moves: moves,
    );

    expect(result.isSuccess, isTrue);
    expect(client.batches, hasLength(2));
    final first = client.batches.first.batch.writes;
    expect(first, hasLength(400));
    expect(first.first.collection, FirebaseCollections.folders);
    expect(first.first.id, 'a');
    expect(first.where((w) => w.collection == FirebaseCollections.folderItems('a')), hasLength(399));
    expect(client.batches.last.batch.writes, hasLength(2));
  });

  test('fetchItems returns the item sectionId, and null for an invalid one', () async {
    final client = _Client()
      ..onQuery = (_) => <FakeDocRow>[
        (id: 'prism_lock', data: {'id': 'lock_wall', 'provider': 'Prism', 'sectionId': 'lock'}),
        (id: 'prism_bad', data: {'id': 'bad_wall', 'provider': 'Prism', 'sectionId': 'bad id'}),
      ];
    final result = await FoldersRepositoryImpl(client).fetchItems('a', userId: 'u1');

    expect(result.data!.map((item) => item.sectionId).toList(), <String?>['lock', null]);
  });

  testWidgets('a write is queued only after eight seconds and a late rejection is handled', (tester) async {
    final commit = Completer<void>();
    final client = _Client()..onCommit = (_) => commit.future;
    final repository = FoldersRepositoryImpl(client);
    final failures = <FolderWriteFailure>[];
    final subscription = repository.writeFailures.listen(failures.add);
    addTearDown(subscription.cancel);
    bool? succeeded;
    final write = repository.renameFolder(_folder()).then((result) => succeeded = result.isSuccess);
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    expect(succeeded, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(succeeded, isTrue);
    expect(client.batches.single.tag, 'folders.rename');

    commit.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
    await tester.pump();
    await write;
    expect(tester.takeException(), isNull);
    expect(client.batches, hasLength(1));
    expect(failures, hasLength(1));
    expect(failures.single.ownerId, 'u1');
    expect(failures.single.revision, 1);
    expect(failures.single.failure.message, contains('permission-denied'));
  });

  testWidgets('a rejection before the queue timeout is returned as a failure', (tester) async {
    final commit = Completer<void>();
    final client = _Client()..onCommit = (_) => commit.future;
    final write = FoldersRepositoryImpl(client).renameFolder(_folder());
    await tester.pump();
    commit.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
    await tester.pump();
    expect((await write).isFailure, isTrue);
  });

  test('an offline write returns immediately after updating durable local snapshot without waiting 8s', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-folders-offline-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('folders', directory: dir);
    final Completer<void> neverCompletes = Completer<void>();
    final _Client client = _Client()..onCommit = (_) => neverCompletes.future;
    final FoldersRepositoryImpl repository = FoldersRepositoryImpl(client, store: store, isOnline: () async => false);

    // Seed initial folders snapshot via fetchFolders, then test offline rename completes immediately.
    client.onQuery = (spec) => spec.sourceTag == 'folders.fetch_folders'
        ? <FakeDocRow>[
            (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'Old', 'itemCount': 0}),
          ]
        : const <FakeDocRow>[];
    expect((await repository.fetchFolders('u1')).data!.single.name, 'Old');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final FolderEntity renamed = _folder().copyWith(name: 'Renamed Offline');
    final Result<void> result = await repository.renameFolder(renamed).timeout(const Duration(seconds: 5));
    expect(result.isSuccess, isTrue);
    expect((await repository.readCachedFolders('u1'))!.single.name, 'Renamed Offline');
  });

  test('foldersContaining reuses cached folder items without redundant Firestore reads', () async {
    final _Client client = _Client()..onQuery = (spec) => _queryItems(spec, _itemRows());
    final FoldersRepositoryImpl repository = FoldersRepositoryImpl(client);
    await repository.fetchItems('a', userId: 'u1');
    final int readsBefore = client.querySpecs.length;

    final Result<Set<String>> containing = await repository.foldersContaining(<String>['a'], 'prism_new');
    expect(containing.data, <String>{'a'});
    expect(client.querySpecs.length, readsBefore);
  });

  test('saved folders and walls paint before the server answers, and a refused reload still shows the error', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-folders-paint-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final DurableJsonStore store = DurableJsonStore('folders', directory: dir);
    final _Client client = _Client()
      ..onQuery = (spec) => switch (spec.sourceTag) {
        'folders.fetch_folders' => <FakeDocRow>[
          (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'Saved', 'itemCount': 1}),
        ],
        'folders.fetch_shared_folders' => const <FakeDocRow>[],
        _ => _queryItems(spec, _itemRows()),
      };
    final FoldersRepositoryImpl repository = FoldersRepositoryImpl(client, store: store);
    final int walls = (await repository.fetchItems('a', userId: 'u1')).data!.length;
    await repository.fetchFolders('u1');
    expect(await repository.readCachedFolders('u1'), hasLength(1));
    expect(await repository.readCachedItems('a', userId: 'u1'), hasLength(walls));

    final FoldersBloc bloc = FoldersBloc(repository, _NoPublicFolders());
    addTearDown(bloc.close);
    client.queryGate = Completer<void>();
    final Future<bool> started = bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
    await bloc.stream.firstWhere((state) => state.folders.isNotEmpty).timeout(const Duration(seconds: 5));
    expect(bloc.state.status, LoadStatus.success);
    expect(bloc.state.folders.single.name, 'Saved');
    client.queryGate!.complete();
    expect(await started, isTrue);

    client.queryGate = Completer<void>();
    final Future<bool> opened = bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id));
    await bloc.stream.firstWhere((state) => state.items['a'] != null).timeout(const Duration(seconds: 5));
    expect(bloc.state.items['a'], hasLength(walls));
    expect(bloc.state.itemsStatus['a'], LoadStatus.loading);
    client.queryGate!.complete();
    expect(await opened, isTrue);
    expect(bloc.state.itemsStatus['a'], LoadStatus.success);

    client.onQuery = (_) => throw StateError('refused');
    expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isFalse);
    expect(bloc.state.status, LoadStatus.failure);
  });

  group('the saved copy', () {
    late DurableJsonStore store;
    late _Client client;
    late FoldersRepositoryImpl repository;

    setUp(() {
      final Directory dir = Directory.systemTemp.createTempSync('prism-folders-snapshot-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      store = DurableJsonStore('folders', directory: dir);
      client = _Client()
        ..onQuery = (spec) => switch (spec.sourceTag) {
          'folders.fetch_folders' => <FakeDocRow>[
            (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'A', 'itemCount': 3}),
            (id: 'b', data: <String, dynamic>{'ownerId': 'u1', 'name': 'B', 'itemCount': 0}),
          ],
          'folders.fetch_shared_folders' => const <FakeDocRow>[],
          _ => _queryItems(spec, _itemRows()),
        };
      repository = FoldersRepositoryImpl(client, store: store);
    });

    void goOffline() => client.onQuery = (_) => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');

    Future<List<String>?> savedKeys(String folderId) async =>
        (await repository.readCachedItems(folderId, userId: 'u1'))?.map((item) => folderItemKey(item.wall)).toList();

    for (final bool succeeds in [true, false]) {
      test('leaving a shared folder changes only the viewer snapshot on success: $succeeds', () async {
        const sharedFolder = <String, Object?>{
          'ownerId': 'u1',
          'name': 'Shared',
          'members': {
            'viewer': {'addedBy': 'u1'},
          },
        };
        client.docs[FirebaseCollections.folders]!['a'] = sharedFolder;
        client.onQuery = (spec) => switch (spec.sourceTag) {
          'folders.fetch_folders' when spec.filters.single.value == 'u1' => [(id: 'a', data: sharedFolder)],
          'folders.fetch_shared_folders' when spec.filters.single.value == 'viewer' => [(id: 'a', data: sharedFolder)],
          'folders.fetch_folders' || 'folders.fetch_shared_folders' => [],
          _ => _queryItems(spec, _itemRows()),
        };
        final shared = SharedFoldersRepositoryImpl(
          client,
          callFunction: (_, _) async {
            if (!succeeds) throw StateError('leave failed');
            return null;
          },
        );
        final bloc = FoldersBloc(repository, _NoPublicFolders(), sharedRepository: shared);
        addTearDown(bloc.close);
        expect(await bloc.run((id) => FoldersEvent.started(userId: 'viewer', operationId: id)), isTrue);
        expect((await repository.fetchItems('a', userId: 'viewer')).data, isNotEmpty);
        await repository.fetchFolders('u1');
        await repository.fetchItems('a', userId: 'u1');
        expect((await repository.readCachedFolders('viewer'))!.single.editors.single.uid, 'viewer');
        expect(await repository.readCachedItems('a', userId: 'viewer'), isNotEmpty);

        expect(await bloc.run((id) => FoldersEvent.folderLeft(folderId: 'a', operationId: id)), succeeds);
        goOffline();

        expect(await repository.readCachedItems('a', userId: 'viewer'), succeeds ? isNull : isNotEmpty);
        expect((await repository.fetchFolders('viewer')).data?.map((f) => f.id), succeeds ? const <String>[] : ['a']);
        expect((await repository.fetchFolders('u1')).data?.map((f) => f.id), ['a']);
        expect(await savedKeys('a'), isNotEmpty);
      });

      test('offline visibility reflects only a confirmed change on success: $succeeds', () async {
        final public = PublicFoldersRepositoryImpl(
          client,
          store: store,
          callFunction: (_, _) async {
            if (!succeeds) throw StateError('visibility failed');
            return {'public': true};
          },
        );
        final bloc = FoldersBloc(repository, public);
        addTearDown(bloc.close);
        expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isTrue);
        expect((await repository.readCachedFolders('u1'))!.first.isPublic, isFalse);

        expect(
          await bloc.run((id) => FoldersEvent.visibilityRequested(folderId: 'a', isPublic: true, operationId: id)),
          succeeds,
        );
        goOffline();
        final folders = (await repository.fetchFolders('u1')).data!;
        expect(folders.map((f) => (f.id, f.isPublic)), [('a', succeeds), ('b', false)]);
      });
    }

    test('gives back every kind of wall as the server sent it', () async {
      final DateTime created = DateTime.utc(2024, 2, 3, 4, 5, 6);
      final DateTime favourited = DateTime.utc(2025, 3, 4, 5, 6, 7);
      Map<String, dynamic> doc(String id, String provider, [Map<String, dynamic> more = const {}]) => <String, dynamic>{
        'ownerId': 'u1',
        'id': id,
        'provider': provider,
        'url': 'https://x.test/$id.jpg',
        'thumb': 'https://x.test/$id-t.jpg',
        'category': 'Space',
        'resolution': '100x200',
        'size': '1234',
        'photographer': provider == 'WallHaven' ? '' : 'Ana',
        'collections': <String>['one', 'two'],
        'views': '7',
        'fav': '9',
        ...more,
      };
      final Map<String, dynamic> dates = <String, dynamic>{'createdAt': created, 'favouritedAt': favourited};
      client.onQuery = (_) => <FakeDocRow>[
        (
          id: 'prism_full',
          data: doc('full', 'Prism', <String, dynamic>{
            ...dates,
            'wallpaperDocumentId': 'doc-full',
            'sectionId': 'lock',
            'depth': <String, Object?>{'tier': 'menu'},
            'spatial': <String, Object?>{'tier': 'great', 'map': 'https://x.test/map.png'},
            'kind': 'live',
            'live': <String, Object?>{
              'video': 'https://x.test/v.mp4',
              'durationMs': 4000,
              'width': 100,
              'height': 200,
              'loop': false,
              'verified': true,
            },
          }),
        ),
        (id: 'prism_undated', data: doc('undated', 'Prism')),
        (id: 'wallhaven_wh', data: doc('wh', 'WallHaven', dates)),
        (id: 'pexels_12', data: doc('12', 'Pexels', dates)),
        (id: 'downloads_dl', data: doc('dl', 'Downloads', dates)),
        (id: 'unknown_old', data: doc('old', 'Unknown')),
      ];
      List<Object?> facts(FolderItem item) {
        final FavouriteWallEntity wall = item.wall;
        return <Object?>[
          wall.runtimeType,
          folderItemKey(wall),
          item.sectionId,
          wall.fullUrl,
          wall.thumbnailUrl,
          wall.authorName,
          wall.category,
          wall.createdAt,
          wall.favouritedAt,
          ...switch (wall) {
            PrismFavouriteWall(:final wallpaper) => <Object?>[
              wallpaper.firestoreDocumentId,
              wallpaper.core.resolution,
              wallpaper.core.sizeBytes,
              wallpaper.collections,
              wallpaper.depthTier,
              wallpaper.spatial,
              wallpaper.live,
            ],
            WallhavenFavouriteWall(:final wallpaper) => <Object?>[
              wallpaper.core.resolution,
              wallpaper.core.sizeBytes,
              wallpaper.views,
              wallpaper.favorites,
              wallpaper.tags,
            ],
            PexelsFavouriteWall(:final wallpaper) => <Object?>[
              wallpaper.core.resolution,
              wallpaper.core.sizeBytes,
              wallpaper.photographer,
            ],
            LegacyFavouriteWall(:final legacyPayload) => <Object?>[
              <String, Object?>{...legacyPayload}..remove('createdAt'),
            ],
          },
        ];
      }

      final List<FolderItem> server = (await repository.fetchItems('a', userId: 'u1')).data!;
      final List<FolderItem> saved = (await repository.readCachedItems('a', userId: 'u1'))!;
      expect(saved.map(facts).toList(), server.map(facts).toList());
    });

    test('keeps both folders when a wall is added to two at once', () async {
      final List<FolderEntity> folders = (await repository.fetchFolders('u1')).data!;
      await repository.readCachedFolders('u1');
      final wall = (await repository.fetchItems('a', userId: 'u1')).data!.first.wall;
      await Future.wait(<Future<Result<void>>>[
        for (final FolderEntity folder in folders)
          repository.addItem(folder.copyWith(itemCount: folder.itemCount + 1), wall, userId: 'u1'),
      ]);

      final Map<String, int> counts = <String, int>{
        for (final FolderEntity folder in (await repository.readCachedFolders('u1'))!) folder.id: folder.itemCount,
      };
      expect(counts, <String, int>{'a': 4, 'b': 1});
    });

    test('answers with an edit that was just made', () async {
      final wall = (await repository.fetchItems('a', userId: 'u1')).data!.first.wall;
      expect(await savedKeys('a'), <String>['prism_new', 'prism_middle', 'prism_old']);
      await repository.removeItem(_folder(), wall, userId: 'u1');
      goOffline();

      final List<FolderItem> items = (await repository.fetchItems('a', userId: 'u1')).data!;
      expect(items.map((item) => folderItemKey(item.wall)), <String>['prism_middle', 'prism_old']);
    });

    test('has the sections and moves of an organize', () async {
      await repository.fetchFolders('u1');
      await repository.fetchItems('a', userId: 'u1');
      expect(await savedKeys('a'), hasLength(3));
      const List<FolderSection> sections = <FolderSection>[FolderSection(id: 's1', name: 'Dark')];
      await repository.organize(
        _folder(),
        userId: 'u1',
        sections: sections,
        moves: <String, String?>{'prism_old': 's1'},
      );

      final List<FolderEntity> folders = (await repository.readCachedFolders('u1'))!;
      expect(folders.map((folder) => (folder.id, folder.sections.map((s) => s.name).join())), <(String, String)>[
        ('a', 'Dark'),
        ('b', ''),
      ]);
      Future<Map<String, String?>> sectionOf() async => <String, String?>{
        for (final FolderItem item in (await repository.readCachedItems('a', userId: 'u1'))!)
          folderItemKey(item.wall): item.sectionId,
      };
      expect(await sectionOf(), <String, String?>{'prism_new': null, 'prism_middle': null, 'prism_old': 's1'});

      await repository.organize(_folder(), userId: 'u1', moves: <String, String?>{'prism_old': null});
      expect((await sectionOf()).values, everyElement(isNull));
    });

    test('opens a folder offline that was made empty and then filled', () async {
      final wall = (await repository.fetchItems('a', userId: 'u1')).data!.first.wall;
      final FolderEntity folder = FolderEntity(
        id: 'n',
        ownerId: 'u1',
        name: 'New',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        itemCount: 0,
        covers: const <String>[],
      );
      client.docs[FirebaseCollections.folders]!['n'] = <String, dynamic>{'ownerId': 'u1'};
      await repository.createFolder(folder);
      await repository.addItem(folder, wall, userId: 'u1');
      goOffline();

      final Result<List<FolderItem>?> opened = await repository.fetchItems('n', userId: 'u1');
      expect(opened.data?.map((item) => folderItemKey(item.wall)), <String>['prism_new']);
    });

    test('a refused offline rename cannot reappear from the saved folder list', () async {
      final commit = Completer<void>();
      client.onCommit = (_) => commit.future;
      final offline = FoldersRepositoryImpl(client, store: store, isOnline: () async => false);
      await offline.fetchFolders('u1');
      expect((await offline.renameFolder(_folder().copyWith(name: 'Rejected'))).isSuccess, isTrue);
      expect((await offline.readCachedFolders('u1'))?.first.name, 'Rejected');

      final refused = offline.writeFailures.first;
      commit.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
      await refused;
      goOffline();

      expect(await offline.readCachedFolders('u1'), isNull);
      final restarted = FoldersRepositoryImpl(client, store: store);
      expect((await restarted.fetchFolders('u1')).isFailure, isTrue);
    });

    test('drops the walls of a folder when the server refuses a queued edit', () async {
      final FoldersRepositoryImpl offline = FoldersRepositoryImpl(client, store: store, isOnline: () async => false);
      final wall = (await offline.fetchItems('a', userId: 'u1')).data!.first.wall;
      final Map<String, Future<Result<void>> Function()> edits = <String, Future<Result<void>> Function()>{
        'add': () => offline.addItem(_folder(), wall, userId: 'u1'),
        'remove': () => offline.removeItem(_folder(), wall, userId: 'u1'),
        'create': () => offline.createFolder(_folder(), firstWall: wall),
        'organize': () => offline.organize(_folder(), userId: 'u1', moves: <String, String?>{'prism_old': 's1'}),
      };
      for (final MapEntry<String, Future<Result<void>> Function()> edit in edits.entries) {
        await offline.fetchItems('a', userId: 'u1');
        final Completer<void> commit = Completer<void>();
        client.onCommit = (_) => commit.future;
        expect((await edit.value()).isSuccess, isTrue, reason: edit.key);
        expect(await offline.readCachedItems('a', userId: 'u1'), isNotNull, reason: edit.key);

        final Future<FolderWriteFailure> refused = offline.writeFailures.first;
        commit.completeError(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
        await refused;
        expect(await offline.readCachedItems('a', userId: 'u1'), isNull, reason: edit.key);
      }
    });
  });

  test('a refused add or remove does not change what foldersContaining says', () async {
    final _Client client = _Client()
      ..onQuery = ((spec) => _queryItems(spec, _itemRows()))
      ..docs[FirebaseCollections.folderItems('a')] = <String, Map<String, dynamic>>{'prism_new': <String, dynamic>{}};
    final FoldersRepositoryImpl repository = FoldersRepositoryImpl(client);
    final wall = (await repository.fetchItems('a', userId: 'u1')).data!.first.wall;
    client.onCommit = (_) async => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');

    expect((await repository.removeItem(_folder(), wall, userId: 'u1')).isFailure, isTrue);
    expect((await repository.foldersContaining(<String>['a'], 'prism_new')).data, <String>{'a'});

    client.docs[FirebaseCollections.folderItems('a')]!.clear();
    expect((await repository.addItem(_folder(), wall, userId: 'u1')).isFailure, isTrue);
    expect((await repository.foldersContaining(<String>['a'], 'prism_new')).data, isEmpty);
  });

  test('a write refused while the connection check runs is a failure, online and offline', () async {
    for (final bool online in <bool>[true, false]) {
      final _Client client = _Client()
        ..onCommit = (_) async => throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
      final FoldersRepositoryImpl repository = FoldersRepositoryImpl(
        client,
        isOnline: () => Future<bool>.delayed(const Duration(milliseconds: 20), () => online),
      );
      expect((await repository.renameFolder(_folder())).isFailure, isTrue, reason: 'online: $online');
    }
  });

  group('after saved folders paint', () {
    late _Client client;
    late FoldersBloc bloc;
    late List<_ItemRow> rows;

    setUp(() async {
      final Directory dir = Directory.systemTemp.createTempSync('prism-folders-reload-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      rows = _itemRows();
      client = _Client()
        ..onQuery = (spec) => switch (spec.sourceTag) {
          'folders.fetch_folders' => <FakeDocRow>[
            (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'Saved', 'itemCount': 3}),
          ],
          'folders.fetch_shared_folders' => const <FakeDocRow>[],
          _ => _queryItems(spec, rows),
        };
      final FoldersRepositoryImpl repository = FoldersRepositoryImpl(
        client,
        store: DurableJsonStore('folders', directory: dir),
        now: () => DateTime.now().add(Duration(minutes: 2 * client.querySpecs.length)),
      );
      await repository.fetchFolders('u1');
      await repository.fetchItems('a', userId: 'u1');
      await repository.readCachedFolders('u1');
      await repository.readCachedItems('a', userId: 'u1');
      bloc = FoldersBloc(repository, _NoPublicFolders());
      addTearDown(bloc.close);
      client.queryGate = Completer<void>();
    });

    test('an edit made before the server answers stays on screen', () async {
      final Future<bool> started = bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      await bloc.stream.firstWhere((state) => state.folders.isNotEmpty).timeout(const Duration(seconds: 5));
      final Future<bool> renamed = bloc.run(
        (id) => FoldersEvent.renameRequested(folderId: 'a', name: 'Renamed', operationId: id),
      );
      final Future<bool> shared = bloc.run(
        (id) => FoldersEvent.visibilityRequested(folderId: 'a', isPublic: true, operationId: id),
      );
      client.queryGate!.complete();
      expect(await Future.wait(<Future<bool>>[started, renamed, shared]), everyElement(isTrue));
      expect(bloc.state.folder('a')!.name, 'Renamed');
      expect(bloc.state.folder('a')!.isPublic, isTrue);
    });

    test('an edit made while an opened folder refreshes the list stays on screen', () async {
      client.queryGate!.complete();
      expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isTrue);
      client.queryGate = Completer<void>();
      final Future<bool> opened = bloc.run(
        (id) => FoldersEvent.folderOpened(folderId: 'a', refreshFolders: true, operationId: id),
      );
      final Future<bool> renamed = bloc.run(
        (id) => FoldersEvent.renameRequested(folderId: 'a', name: 'Renamed', operationId: id),
      );
      client.queryGate!.complete();
      expect(await Future.wait(<Future<bool>>[opened, renamed]), everyElement(isTrue));
      expect(bloc.state.folder('a')!.name, 'Renamed');
    });

    test('a folder deleted before the server answers stays deleted', () async {
      final Future<bool> started = bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      await bloc.stream.firstWhere((state) => state.folders.isNotEmpty).timeout(const Duration(seconds: 5));
      final Future<bool> deleted = bloc.run((id) => FoldersEvent.deleteRequested(folderId: 'a', operationId: id));
      client.queryGate!.complete();
      expect(await Future.wait(<Future<bool>>[started, deleted]), everyElement(isTrue));
      expect(bloc.state.folder('a'), isNull);
    });

    test('removing a wall after a failed open checks the server, not the saved walls', () async {
      client.queryGate!.complete();
      expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isTrue);
      final onQuery = client.onQuery!;
      client.onQuery = (_) => throw StateError('refused');
      expect(await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id)), isFalse);
      final FavouriteWallEntity wall = bloc.state.items['a']!.first;
      expect(folderItemKey(wall), 'prism_new');

      // Another device removed the wall, so a second count change would be wrong.
      client.onQuery = onQuery;
      rows = _itemRows().where((row) => row.id != 'prism_new').toList();
      expect(await bloc.run((id) => FoldersEvent.itemRemoved(folderId: 'a', wall: wall, operationId: id)), isTrue);
      expect(client.batches, isEmpty);
    });

    test('unticking a folder after a failed open takes the covers from the server', () async {
      client.queryGate!.complete();
      expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isTrue);
      final onQuery = client.onQuery!;
      client.onQuery = (_) => throw StateError('refused');
      expect(await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id)), isFalse);
      final FavouriteWallEntity wall = bloc.state.items['a']!.first;

      // Another device replaced the older walls.
      client.onQuery = onQuery;
      client.docs[FirebaseCollections.folderItems('a')] = <String, Map<String, dynamic>>{
        'prism_new': <String, dynamic>{},
      };
      rows = <_ItemRow>[
        ..._itemRows().where((row) => row.id == 'prism_new'),
        (
          collection: FirebaseCollections.folderItems('a'),
          id: 'prism_newest',
          data: <String, dynamic>{
            'id': 'newest',
            'provider': 'Prism',
            'ownerId': 'u1',
            'thumb': 'https://x.test/newest.jpg',
            'addedAt': DateTime.utc(2026, 5),
          },
        ),
      ];
      expect(
        await bloc.run((id) => FoldersEvent.saveRequested(wall: wall, folderIds: const <String>{}, operationId: id)),
        isTrue,
      );
      final folderWrite = client.batches.single.batch.writes.singleWhere((write) => write.op == 'update');
      expect(folderWrite.data!['covers'], <String>['https://x.test/newest.jpg']);
    });

    test('a folder opens offline from the saved copy', () async {
      client.queryGate!.complete();
      client.onQuery = (_) => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      expect(await bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id)), isTrue);
      expect(await bloc.run((id) => FoldersEvent.folderOpened(folderId: 'a', operationId: id)), isTrue);
      expect(bloc.state.status, LoadStatus.success);
      expect(bloc.state.itemsStatus['a'], LoadStatus.success);
      expect(bloc.state.items['a'], hasLength(3));
    });

    test('an account switch during the disk read shows nothing of the first account', () async {
      final List<FoldersState> seen = <FoldersState>[];
      final StreamSubscription<FoldersState> states = bloc.stream.listen(seen.add);
      addTearDown(states.cancel);
      final Future<bool> first = bloc.run((id) => FoldersEvent.started(userId: 'u1', operationId: id));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const FoldersEvent.started(userId: 'u2'));
      expect(await first, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(bloc.state.userId, 'u2');
      expect(seen.expand((state) => state.folders), isEmpty);
    });
  });

  group('an incomplete SDK cache offline', () {
    late Directory dir;
    late DurableJsonStore store;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('prism-folders-sdk-cache');
      store = DurableJsonStore('folders', directory: dir);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    OfflineSdkFirestoreClient client() => OfflineSdkFirestoreClient(
      docs: <String, Map<String, Map<String, dynamic>>>{
        FirebaseCollections.folders: <String, Map<String, dynamic>>{
          'a': <String, dynamic>{'ownerId': 'u1', 'name': 'A'},
        },
      },
      onQuery: (spec) => spec.collection == FirebaseCollections.folders
          ? <FakeDocRow>[
              (id: 'a', data: <String, dynamic>{'ownerId': 'u1', 'name': 'A'}),
            ]
          : <FakeDocRow>[
              (id: 'w', data: <String, dynamic>{'id': 'w', 'provider': 'Prism', 'ownerId': 'u1'}),
            ],
    )..online = true;

    test('cannot replace the saved folders and walls', () async {
      final sdk = client();
      final repo = FoldersRepositoryImpl(sdk, store: store);
      expect((await repo.fetchFolders('u1')).data, hasLength(1));
      expect((await repo.fetchItems('a', userId: 'u1')).data, hasLength(1));

      sdk
        ..online = false
        ..onQuery = (_) => const <FakeDocRow>[];
      expect((await repo.fetchFolders('u1')).data, hasLength(1));
      expect((await repo.fetchItems('a', userId: 'u1')).data, hasLength(1));
      expect(await repo.readCachedFolders('u1'), hasLength(1));
      expect(await repo.readCachedItems('a', userId: 'u1'), hasLength(1));
    });

    test('still shows folders that were never saved, without saving them', () async {
      final sdk = client()..online = false;
      final repo = FoldersRepositoryImpl(sdk, store: store);
      expect((await repo.fetchFolders('u1')).data, hasLength(1));
      expect((await repo.fetchItems('a', userId: 'u1')).data, hasLength(1));
      expect(await repo.readCachedFolders('u1'), isNull);

      sdk.onQuery = (_) => const <FakeDocRow>[];
      expect((await repo.fetchFolders('u1')).isFailure, isTrue);
    });
  });

  test('a folder read that ends after the account is gone does not save it again', () async {
    final Directory dir = Directory.systemTemp.createTempSync('prism-folders-deleted');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = DurableJsonStore('folders', directory: dir);
    final previous = app_state.prismUser;
    addTearDown(() => app_state.prismUser = previous);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'u1'
      ..loggedIn = true;
    final client = _Client()..queryGate = Completer<void>();
    final repo = FoldersRepositoryImpl(client, store: store);
    final folders = repo.fetchFolders('u1');
    final items = repo.fetchItems('a', userId: 'u1');
    await pumpEventQueue();

    app_state.prismUser = app_constants.createGuestPrismUser();
    client.queryGate!.complete();
    await (folders, items).wait;
    await repo.readCachedFolders('u1');

    expect(await store.readAll(), isEmpty);
  });
}
