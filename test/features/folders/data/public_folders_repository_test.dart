import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/folders/data/repositories/public_folders_repository_impl.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' show FirebaseFunctionsException;
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_firestore_client.dart';
import '../../../support/fake_user_block_repository.dart';
import '../../../support/offline_sdk_firestore_client.dart';

class _PublicFolderClient extends OfflineSdkFirestoreClient {
  _PublicFolderClient() {
    online = true;
  }

  Object? docError;
  final Map<String, Object> docErrors = {};
  Map<String, Object?>? cachedHeader;
  Future<void>? ownerQueryGate;
  int liveHeaderReads = 0;
  bool offlineWithSdkCache = false;

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, Object?>, String) map) async {
    if (offlineWithSdkCache && spec.cachePolicy == FirestoreCachePolicy.serverOnly) {
      throw FirestoreError(code: 'unavailable', message: 'offline');
    }
    final List<T> result = await super.query(spec, map);
    if (spec.sourceTag == 'public_folders.fetch_owner_folders') await ownerQueryGate;
    return result;
  }

  @override
  Future<T?> getById<T>(
    String collection,
    String id,
    T Function(Map<String, Object?>, String) map, {
    required String sourceTag,
    bool preferCacheFirst = false,
    bool forceServer = false,
    Duration? cacheWindow,
  }) async {
    if (preferCacheFirst && cachedHeader != null) return map(cachedHeader!, id);
    liveHeaderReads++;
    if (docErrors[id] ?? docError case final Object error) throw error;
    return super.getById(collection, id, map, sourceTag: sourceTag);
  }
}

void main() {
  group('public folder snapshots', () {
    const folder = <String, Object?>{'id': 'f', 'ownerId': 'owner', 'name': 'Folder'};
    const other = <String, Object?>{'id': 'other', 'ownerId': 'owner', 'name': 'Other'};
    late DurableJsonStore store;
    late _PublicFolderClient client;
    late PublicFoldersRepositoryImpl repo;
    late FakeUserBlockRepository blocks;
    late DateTime now;

    setUp(() {
      final Directory dir = Directory.systemTemp.createTempSync('prism-public-folders');
      addTearDown(() => dir.deleteSync(recursive: true));
      store = DurableJsonStore('public_folders', directory: dir);
      client = _PublicFolderClient()
        ..docs[FirebaseCollections.publicFolders] = {'f': folder, 'other': other}
        ..onQuery = (_) => [(id: 'f', data: folder), (id: 'other', data: other)];
      now = DateTime.utc(2026);
      blocks = FakeUserBlockRepository.pending()..completeInitial(<String>{});
      getIt.registerSingleton<UserBlockRepository>(blocks);
      addTearDown(() => getIt.unregister<UserBlockRepository>());
      final oldUser = app_state.prismUser;
      app_state.prismUser = app_constants.createGuestPrismUser()..id = 'viewer';
      addTearDown(() => app_state.prismUser = oldUser);
      repo = PublicFoldersRepositoryImpl(client, store: store, now: () => now, callFunction: (_, _) async => null);
    });

    FirestoreError unavailable() => FirestoreError(code: 'unavailable', message: 'offline');

    test('unfollow removes just that folder from the offline followed list', () async {
      await repo.fetchFollowedFolders('viewer');
      await repo.fetchFollowedFolders('another-viewer');
      expect((await repo.setFollowing('f', following: false)).isSuccess, isTrue);
      client.queryError = unavailable();

      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['other']);
      expect((await repo.fetchFollowedFolders('another-viewer')).data?.map((f) => f.id), ['f', 'other']);
    });

    test('a followed list that ends after the account is gone is not saved', () async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'viewer'
        ..loggedIn = true;
      final Future<void> late = repo.fetchFollowedFolders('viewer');
      app_state.prismUser = app_constants.createGuestPrismUser();
      await late;
      expect(await repo.readCachedFollowedFolders('viewer'), isNull);
    });

    test('making a folder private removes it from the offline owner list', () async {
      await repo.fetchOwnerFolders('owner');
      final gate = Completer<void>();
      client.ownerQueryGate = gate.future;
      final stale = repo.fetchOwnerFolders('owner');
      expect((await repo.setPublic('f', isPublic: false)).data, isFalse);
      gate.complete();
      await stale;
      client.queryError = unavailable();

      expect((await repo.fetchOwnerFolders('owner')).data?.map((f) => f.id), ['other']);
    });

    test('making a folder private also removes it from offline followed and discover lists', () async {
      await repo.fetchFollowedFolders('viewer');
      client.docs[FirebaseCollections.folderTrending] = {
        'current': <String, Object?>{
          'trending': [folder, other],
          'new': [folder],
        },
      };
      await repo.fetchDiscover();
      expect((await repo.setPublic('f', isPublic: false)).data, isFalse);
      client.queryError = unavailable();
      client.docError = unavailable();

      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['other']);
      final discover = (await repo.fetchDiscover()).data;
      expect(discover?.trending.map((f) => f.id), ['other']);
      expect(discover?.fresh, isEmpty);
    });

    test('a stale SDK document cannot restore a private folder to offline Discover', () async {
      final sdk = OfflineSdkFirestoreClient()
        ..online = true
        ..docs[FirebaseCollections.folderTrending] = {
          'current': <String, Object?>{
            'trending': [folder, other],
            'new': [folder],
          },
        };
      final repository = PublicFoldersRepositoryImpl(sdk, store: store, callFunction: (_, _) async => null);
      expect((await repository.fetchDiscover()).data?.trending.map((f) => f.id), ['f', 'other']);
      expect((await repository.setPublic('f', isPublic: false)).data, isFalse);
      sdk.online = false;

      final discover = (await repository.fetchDiscover()).data;
      expect(discover?.trending.map((f) => f.id), ['other']);
      expect(discover?.fresh, isEmpty);
      expect((await repository.readCachedDiscover())?.trending.map((f) => f.id), ['other']);
    });

    test('stale Firestore query snapshots do not undo offline list patches', () async {
      await repo.fetchOwnerFolders('owner');
      await repo.fetchFollowedFolders('viewer');
      await repo.setFollowing('f', following: false);
      await repo.setPublic('f', isPublic: false);
      client.offlineWithSdkCache = true;

      expect((await repo.fetchOwnerFolders('owner')).data?.map((f) => f.id), ['other']);
      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['other']);
    });

    test('unknown blocks hide a fresh followed list without erasing its offline copy', () async {
      blocks.emitUnknown();
      expect((await repo.fetchFollowedFolders('viewer')).data, isEmpty);
      blocks.completeInitial(<String>{});
      client.queryError = unavailable();

      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['f', 'other']);
    });

    test('a transient header read uses the followed snapshot, but a permission denial does not', () async {
      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['f', 'other']);
      now = now.add(const Duration(minutes: 6));
      client.docError = unavailable();

      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['f', 'other']);

      client.docError = FirestoreError(code: 'permission-denied', message: 'private');
      expect((await repo.fetchFollowedFolders('viewer')).data, isEmpty);
    });

    test('a followed fallback cannot bring back a folder confirmed private', () async {
      await repo.fetchFollowedFolders('viewer');
      now = now.add(const Duration(minutes: 6));
      client.docErrors['f'] = FirestoreError(code: 'permission-denied', message: 'private');
      client.docErrors['other'] = unavailable();

      expect((await repo.fetchFollowedFolders('viewer')).data?.map((f) => f.id), ['other']);
    });

    test('header expiry checks the live document even if Firestore still has a disk hit', () async {
      expect((await repo.fetchFolder('f')).data?.name, 'Folder');
      client.cachedHeader = folder;
      client.docs[FirebaseCollections.publicFolders]!['f'] = {...folder, 'name': 'Renamed'};
      expect((await repo.fetchFolder('f')).data?.name, 'Folder');
      expect(client.liveHeaderReads, 1);
      now = now.add(const Duration(minutes: 6));

      expect((await repo.fetchFolder('f')).data?.name, 'Renamed');
      client.docs[FirebaseCollections.publicFolders]!.remove('f');
      now = now.add(const Duration(minutes: 6));
      expect((await repo.fetchFolder('f')).data, isNull);
    });

    for (final bool unknown in <bool>[false, true]) {
      test('public folder snapshots hide blocked owners (unknown: $unknown)', () async {
        await repo.fetchOwnerFolders('owner');
        await repo.fetchFollowedFolders('viewer');
        if (unknown) {
          blocks.emitUnknown();
        } else {
          blocks.completeInitial(<String>{'owner'});
        }
        client.queryError = unavailable();

        expect(await repo.readCachedOwnerFolders('owner'), isEmpty);
        expect((await repo.fetchFollowedFolders('viewer')).data, isEmpty);
        expect((await repo.fetchFolder('f')).data, isNull);
      });
    }
  });

  group('publicFolderFailure', () {
    FirebaseFunctionsException callable(String code, [String message = '']) =>
        FirebaseFunctionsException(code: code, message: message);

    test('maps a precondition failure with a name message to the name refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('failed-precondition', 'name'));

      expect(failure.refusal, PublicFolderRefusal.name);
    });

    test('maps a precondition failure with a hidden message to the hidden refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('failed-precondition', 'hidden'));

      expect(failure.refusal, PublicFolderRefusal.hidden);
    });

    test('maps other precondition failures to the unavailable refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('failed-precondition', 'other'));

      expect(failure.refusal, PublicFolderRefusal.unavailable);
    });

    test('maps not-found to the unavailable refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('not-found'));

      expect(failure.refusal, PublicFolderRefusal.unavailable);
    });

    test('maps resource-exhausted to the limit refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('resource-exhausted'));

      expect(failure.refusal, PublicFolderRefusal.limit);
    });

    test('maps internal errors to no refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(callable('internal'));

      expect(failure.refusal, isNull);
    });

    test('maps a plain exception to no refusal', () {
      final PublicFolderFailure failure = publicFolderFailure(Exception('offline'));

      expect(failure.refusal, isNull);
    });
  });

  group('PublicFoldersRepositoryImpl callables', () {
    late List<({String name, Map<String, Object?> data})> calls;
    late Future<Object?> Function(String name, Map<String, Object?> data) respond;
    late PublicFoldersRepositoryImpl repository;

    setUp(() {
      calls = <({String name, Map<String, Object?> data})>[];
      respond = (name, data) async => null;
      repository = PublicFoldersRepositoryImpl(
        FakeFirestoreClient(),
        callFunction: (name, data) {
          calls.add((name: name, data: data));
          return respond(name, data);
        },
      );
    });

    test('setPublic calls setFolderPublic and returns the server value', () async {
      respond = (name, data) async => <String, Object?>{'public': false};

      final Result<bool> result = await repository.setPublic('f1', isPublic: true);

      expect(calls, hasLength(1));
      expect(calls.single.name, 'setFolderPublic');
      expect(calls.single.data, <String, Object?>{'folderId': 'f1', 'public': true});
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });

    test('setFollowing calls setFolderFollow with the folder and the new state', () async {
      final Result<void> result = await repository.setFollowing('f1', following: true);

      expect(result.isSuccess, isTrue);
      expect(calls.single.name, 'setFolderFollow');
      expect(calls.single.data, <String, Object?>{'folderId': 'f1', 'following': true});
    });

    test('a permission-denied item query is reported as an unavailable folder', () async {
      final PublicFoldersRepositoryImpl repository = PublicFoldersRepositoryImpl(
        FakeFirestoreClient()..queryError = FirestoreError(code: 'permission-denied', message: 'blocked'),
      );

      final Result<List<PublicFolderWall>> result = await repository.fetchWallIds('f1');

      expect(result.isFailure, isTrue);
      expect(result.failure, isA<PublicFolderFailure>());
      expect((result.failure! as PublicFolderFailure).refusal, PublicFolderRefusal.unavailable);
    });

    test('fetchWallIds keeps a valid section id and drops an invalid one', () async {
      final PublicFoldersRepositoryImpl repository = PublicFoldersRepositoryImpl(
        FakeFirestoreClient(
          onQuery: (spec) => <FakeDocRow>[
            (id: 'W1', data: <String, dynamic>{'id': 'W1', 'sectionId': 'lock'}),
            (id: 'W2', data: <String, dynamic>{'id': 'W2', 'sectionId': 'bad id'}),
          ],
        ),
      );

      final Result<List<PublicFolderWall>> result = await repository.fetchWallIds('f1');

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((w) => w.id).toList(), <String>['W1', 'W2']);
      expect(result.data![0].sectionId, 'lock');
      expect(result.data![1].sectionId, isNull);
    });

    test('fetchFolder parses the header sections', () async {
      final PublicFoldersRepositoryImpl repository = PublicFoldersRepositoryImpl(
        FakeFirestoreClient(
          docs: <String, Map<String, Map<String, dynamic>>>{
            'publicFolders': <String, Map<String, dynamic>>{
              'f1': <String, dynamic>{
                'ownerId': 'o1',
                'name': 'Name',
                'itemCount': 1,
                'covers': <String>[],
                'followerCount': 0,
                'sections': <Map<String, String>>[
                  <String, String>{'id': 'lock', 'name': 'Lock screens'},
                ],
              },
            },
          },
        ),
      );

      final Result<PublicFolderEntity?> result = await repository.fetchFolder('f1');

      expect(result.data!.sections, <FolderSection>[const FolderSection(id: 'lock', name: 'Lock screens')]);
    });

    test('fetchFollowedFolders reads each folder by id in follow order and caps unbounded queries', () async {
      final List<String> followedIds = List<String>.generate(35, (i) => 'f$i');
      final FakeFirestoreClient firestore = FakeFirestoreClient(
        docs: <String, Map<String, Map<String, dynamic>>>{
          'publicFolders': <String, Map<String, dynamic>>{
            for (final String id in followedIds)
              id: <String, dynamic>{'ownerId': 'o1', 'name': 'Folder $id', 'itemCount': 1, 'followerCount': 2},
          },
        },
        onQuery: (spec) {
          if (spec.sourceTag == 'public_folders.fetch_followed') {
            return <FakeDocRow>[for (final String id in followedIds) (id: id, data: <String, dynamic>{})];
          }
          return const <FakeDocRow>[];
        },
      );
      final PublicFoldersRepositoryImpl repo = PublicFoldersRepositoryImpl(firestore);

      final Result<List<PublicFolderEntity>> followed = await repo.fetchFollowedFolders('u1');

      expect(followed.isSuccess, isTrue);
      expect(followed.data!.map((f) => f.id).toList(), followedIds);
      // The publicFolders read rule cannot serve a batched `__name__ in` list query to signed-in readers.
      expect(firestore.querySpecs.where((s) => s.collection == 'publicFolders'), isEmpty);
      expect(firestore.querySpecs.singleWhere((s) => s.sourceTag == 'public_folders.fetch_followed').limit, 500);

      await repo.fetchOwnerFolders('o1');
      await repo.fetchWallIds('f0');
      await repo.fetchFollowedIds('u1');

      expect(
        firestore.querySpecs.singleWhere((s) => s.sourceTag == 'public_folders.fetch_owner_folders').limit,
        isNotNull,
      );
      expect(firestore.querySpecs.singleWhere((s) => s.sourceTag == 'public_folders.fetch_items').limit, isNotNull);
      expect(firestore.querySpecs.singleWhere((s) => s.sourceTag == 'public_folders.followed_ids').limit, 500);
    });
  });
}
