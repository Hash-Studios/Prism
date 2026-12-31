import 'dart:convert';
import 'dart:typed_data';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:injectable/injectable.dart';

enum SetupSort { newest, mostSaved }

/// Why the server refused a setup. The page has a line for each.
enum SetupSubmitFailure {
  notPhoneShot,
  tooSmall,
  unreadable,
  textRejected,
  tooManyWaiting,
  dailyLimit,
  wallGone,
  failed,
}

class SetupSubmitException implements Exception {
  const SetupSubmitException(this.failure);

  final SetupSubmitFailure failure;

  @override
  String toString() => 'SetupSubmitException(${failure.name})';
}

/// One page of a list. [cursor] is the last document read, also when it was hidden, and is null on the last page.
typedef SetupsPage = ({List<HomeSetup> setups, String? cursor});

/// What the share page sends.
class SetupSubmission {
  const SetupSubmission({
    this.setupId,
    required this.platform,
    required this.name,
    required this.note,
    required this.styles,
    required this.wallpaper,
    required this.launcher,
    required this.icons,
    required this.widgets,
    this.home,
    this.lock,
    this.removeLock = false,
  });

  /// Set to fix the user's own rejected setup.
  final String? setupId;
  final SetupPlatform platform;
  final String name;
  final String note;
  final List<SetupStyle> styles;
  final SetupWallpaper wallpaper;
  final String launcher;
  final SetupPart? icons;
  final List<SetupPart> widgets;

  /// JPEG bytes. Null keeps the stored screenshot of a setup that is being fixed.
  final Uint8List? home;
  final Uint8List? lock;
  final bool removeLock;

  Map<String, Object?> toWire() => <String, Object?>{
    'setupId': ?setupId,
    'platform': platform.name,
    'name': name.trim(),
    'note': note.trim(),
    'styles': <String>[for (final SetupStyle style in styles) style.name],
    'wallpaper': wallpaper.toWire(),
    if (platform == SetupPlatform.android) 'launcher': launcher.trim(),
    'icons': icons?.toWire(),
    'widgets': <Map<String, Object?>>[for (final SetupPart widget in widgets) widget.toWire()],
    if (home != null) 'homeBase64': base64Encode(home!),
    if (lock != null) 'lockBase64': base64Encode(lock!) else if (removeLock) 'lockBase64': null,
  };
}

@lazySingleton
class SetupsRepository {
  SetupsRepository(this._client, this._blocks) : _call = _callable;

  SetupsRepository.withCaller(this._client, this._blocks, this._call);

  static const int pageSize = 20;

  /// ponytail: a saved list reads one document per setup, so it stops here. Page it when people save more.
  static const int savedLimit = 60;

  final FirestoreClient _client;
  final UserBlockRepository _blocks;
  final Future<Object?> Function(String name, Map<String, Object?> data) _call;

  static Future<Object?> _callable(String name, Map<String, Object?> data) async {
    // Two screenshots go up with this one.
    final Duration timeout = Duration(seconds: name == 'submitHomeSetup' ? 120 : 30);
    return (await appFunctions
            .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: timeout))
            .call<Object?>(data))
        .data;
  }

  Future<List<HomeSetup>> _visible(Iterable<HomeSetup?> setups) async {
    final BlockedCreators blocked = await _blocks.loadBlockedCreators();
    return setups.nonNulls
        .where((HomeSetup setup) => !BlockedCreatorsFilter.hidesCreatorUid(setup.creatorUid, blocked))
        .toList(growable: false);
  }

  /// Public setups with [facet] made on [platform]. Null means any.
  Future<SetupsPage> list({
    SetupFacet? facet,
    SetupPlatform? platform,
    String? creatorUid,
    SetupSort sort = SetupSort.newest,
    String? cursor,
    int limit = pageSize,
  }) async {
    final String? value = SetupFacet.query(facet, platform);
    final List<(String, HomeSetup?)> rows = await _client.query<(String, HomeSetup?)>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.homeSetups,
        sourceTag: 'setups.list',
        filters: <FirestoreFilter>[
          if (creatorUid != null)
            FirestoreFilter(field: 'creatorUid', op: FirestoreFilterOp.isEqualTo, value: creatorUid)
          else if (value != null)
            FirestoreFilter(field: 'facets', op: FirestoreFilterOp.arrayContains, value: value),
          FirestoreFilter(field: 'state', op: FirestoreFilterOp.isEqualTo, value: SetupState.approved.name),
        ],
        orderBy: <FirestoreOrderBy>[
          if (sort == SetupSort.mostSaved) const FirestoreOrderBy(field: 'saveCount', descending: true),
          const FirestoreOrderBy(field: 'approvedAt', descending: true),
        ],
        limit: limit,
        startAfterDocId: cursor,
      ),
      (Map<String, dynamic> data, String id) => (id, HomeSetup.fromData(id, data)),
    );
    return (
      setups: await _visible(rows.map(((String, HomeSetup?) row) => row.$2)),
      cursor: rows.length < limit ? null : rows.last.$1,
    );
  }

  /// Setups that hold every word of [text].
  Future<List<HomeSetup>> search(String text) async {
    final SetupFacet? facet = SetupFacet.word(text);
    if (facet == null) return const <HomeSetup>[];
    final List<String> words = setupWords(text);
    final SetupsPage page = await list(facet: facet, limit: 50);
    return page.setups.where((HomeSetup setup) => setupSearchWords(setup).containsAll(words)).toList(growable: false);
  }

  /// The setup, or null when it is gone, not public, or by a creator the user blocked.
  Future<HomeSetup?> byId(String id) async {
    final HomeSetup? setup;
    try {
      setup = await _client.getById<HomeSetup?>(
        FirebaseCollections.homeSetups,
        id,
        (Map<String, dynamic> data, String docId) => HomeSetup.fromData(docId, data),
        sourceTag: 'setups.by_id',
      );
    } catch (error) {
      // The rules refuse a setup that went back to review, and to others it is gone.
      if (mapFirestoreError(error).code == 'permission-denied') return null;
      rethrow;
    }
    return setup == null ? null : (await _visible(<HomeSetup?>[setup])).firstOrNull;
  }

  Future<List<String>> savedIds(String uid) => _client.query<String>(
    FirestoreQuerySpec(
      collection: FirebaseCollections.savedSetups(uid),
      sourceTag: 'setups.saved_ids',
      orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'savedAt', descending: true)],
      limit: 500,
    ),
    (Map<String, dynamic> _, String id) => id,
  );

  /// The saved setups that are still public, in the order of [ids]. One that cannot be read is left out. When none
  /// can be read, the error goes to the caller, so an offline list does not look empty.
  Future<List<HomeSetup>> byIds(List<String> ids) async {
    Object? failure;
    int read = 0;
    final List<HomeSetup?> setups = await Future.wait(
      ids.take(savedLimit).map((String id) async {
        try {
          final HomeSetup? setup = await byId(id);
          read++;
          return setup?.state == SetupState.approved ? setup : null;
        } catch (error) {
          failure = error;
          return null;
        }
      }),
    );
    if (read == 0 && failure != null) throw failure!;
    return setups.nonNulls.toList(growable: false);
  }

  /// The user's own setups, in every state.
  Stream<List<HomeSetup>> watchMine(String uid) => _watch(
    'setups.mine',
    FirestoreFilter(field: 'creatorUid', op: FirestoreFilterOp.isEqualTo, value: uid),
    const FirestoreOrderBy(field: 'createdAt', descending: true),
  );

  /// Setups that wait for review, the oldest first. Admins only.
  Stream<List<HomeSetup>> watchReviewQueue() => _watch(
    'admin_review.home_setups',
    FirestoreFilter(field: 'state', op: FirestoreFilterOp.isEqualTo, value: SetupState.pending.name),
    const FirestoreOrderBy(field: 'submittedAt'),
  );

  Stream<List<HomeSetup>> _watch(String tag, FirestoreFilter filter, FirestoreOrderBy order) => _client
      .watchQuery<HomeSetup?>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.homeSetups,
          sourceTag: tag,
          filters: <FirestoreFilter>[filter],
          orderBy: <FirestoreOrderBy>[order],
          limit: 100,
          isStream: true,
        ),
        (Map<String, dynamic> data, String id) => HomeSetup.fromData(id, data),
      )
      .map((List<HomeSetup?> setups) => setups.nonNulls.toList(growable: false));

  Future<void> submit(SetupSubmission submission) async {
    try {
      await _call('submitHomeSetup', submission.toWire());
    } on cf.FirebaseFunctionsException catch (error) {
      throw SetupSubmitException(switch (error.message) {
        'setup-image-not-phone' => SetupSubmitFailure.notPhoneShot,
        'setup-image-too-small' => SetupSubmitFailure.tooSmall,
        'setup-image-invalid' || 'setup-image-too-large' => SetupSubmitFailure.unreadable,
        'text-rejected' => SetupSubmitFailure.textRejected,
        'setup-too-many-waiting' => SetupSubmitFailure.tooManyWaiting,
        'setup-wallpaper-missing' => SetupSubmitFailure.wallGone,
        _ when error.code == 'resource-exhausted' => SetupSubmitFailure.dailyLimit,
        _ => SetupSubmitFailure.failed,
      });
    } on Object {
      throw const SetupSubmitException(SetupSubmitFailure.failed);
    }
  }

  /// Removes the user's own setup and its screenshots.
  Future<void> withdraw(String setupId) => _call('withdrawHomeSetup', <String, Object?>{'setupId': setupId});

  Future<void> setSaved(String setupId, {required bool saved}) =>
      _call('setHomeSetupSaved', <String, Object?>{'setupId': setupId, 'saved': saved});

  /// [reason] null approves. A reason rejects, and also takes down a setup that is live.
  Future<void> review(String setupId, {String? reason}) => _call('reviewHomeSetup', <String, Object?>{
    'setupId': setupId,
    'decision': reason == null ? 'approve' : 'reject',
    'reason': ?reason,
  });
}
