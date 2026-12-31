import 'dart:async';
import 'dart:io';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/data/user_blocks/firebase_user_block_repository.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/user_blocks/user_block_snapshot_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_firestore_client.dart';

class _Session extends Fake implements SessionRepository {
  _Session(this.currentUser);

  @override
  final PrismUsersV2 currentUser;

  @override
  Stream<PrismUsersV2> watchCurrentUser() => Stream<PrismUsersV2>.value(currentUser);
}

class _SilentClient extends FakeFirestoreClient {
  @override
  Stream<List<T>> watchQuery<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) =>
      StreamController<List<T>>().stream;
}

/// The app's own block repository for [viewer], with [saved] on disk and a server that never answers.
Future<FirebaseUserBlockRepository> offlineBlockList(String viewer, Set<String> saved) async {
  final Directory directory = Directory.systemTemp.createTempSync('prism-offline-blocks');
  final DurableJsonStore store = DurableJsonStore('user_blocks', directory: directory);
  await store.write('$viewer::server_uids_v2', UserBlockSnapshotCodec.encodeUids(saved));
  final repository = FirebaseUserBlockRepository(
    _Session(
      app_constants.createGuestPrismUser()
        ..id = viewer
        ..loggedIn = true,
    ),
    _SilentClient(),
    store: store,
  );
  addTearDown(() async {
    await repository.dispose();
    directory.deleteSync(recursive: true);
  });
  return repository;
}
