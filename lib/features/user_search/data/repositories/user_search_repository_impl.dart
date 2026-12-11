import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/domain/repositories/user_search_repository.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: UserSearchRepository)
class UserSearchRepositoryImpl implements UserSearchRepository {
  UserSearchRepositoryImpl(this._firestoreClient, this._userBlockRepository);

  final FirestoreClient _firestoreClient;
  final UserBlockRepository _userBlockRepository;

  @override
  Future<Result<List<UserSearchUser>>> searchUsers(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Result.success(const <UserSearchUser>[]);
    }

    try {
      final (results, usernameRows, blocked) = await (
        Future.wait(<Future<List<({String id, String name, String username, String profilePhoto, int followerCount})>>>[
          _prefixNameQuery(trimmed),
          _prefixUsernameQueries(trimmed),
        ]),
        _usernamePrefixQuery(trimmed.toLowerCase()),
        _userBlockRepository.loadBlockedCreators(),
      ).wait;
      if (blocked is UnknownBlockedCreators) {
        return Result.error(const ServerFailure('Unable to load blocked creators.'));
      }

      final users = <String, UserSearchUser>{};
      for (final row in results.expand((rows) => rows)) {
        if (blocked.blocks(row.id)) continue;
        users.putIfAbsent(
          row.id,
          () => UserSearchUser(
            id: row.id,
            name: row.name,
            username: row.username,
            profilePhoto: row.profilePhoto,
            followerCount: row.followerCount,
          ),
        );
      }

      final missingIds = usernameRows
          .map((row) => row.uid)
          .where((uid) => uid.isNotEmpty && !blocked.blocks(uid) && !users.containsKey(uid))
          .toSet()
          .toList(growable: false);
      if (missingIds.isNotEmpty) {
        final List<List<UserSearchUser>> fetchedChunks = await Future.wait(<Future<List<UserSearchUser>>>[
          for (int offset = 0; offset < missingIds.length; offset += 30)
            _firestoreClient.query<UserSearchUser>(
              FirestoreQuerySpec(
                collection: FirebaseCollections.profiles,
                sourceTag: 'user_search.profile_for_username',
                filters: <FirestoreFilter>[
                  FirestoreFilter(
                    field: firestoreDocumentIdField,
                    op: FirestoreFilterOp.whereIn,
                    value: missingIds.sublist(offset, math.min(offset + 30, missingIds.length)),
                  ),
                ],
                limit: math.min(30, missingIds.length - offset),
                cachePolicy: FirestoreCachePolicy.memoryFirst,
                dedupeWindowMs: 30000,
              ),
              (profile, uid) => UserSearchUser(
                id: uid,
                name: profile['name'] is String ? profile['name'] as String : '',
                username: profile['username'] is String ? profile['username'] as String : '',
                profilePhoto: profile['profilePhoto'] is String ? profile['profilePhoto'] as String : '',
                followerCount: profile['followerCount'] is int ? profile['followerCount'] as int : 0,
              ),
            ),
        ]);
        final Map<String, UserSearchUser> byId = <String, UserSearchUser>{
          for (final UserSearchUser user in fetchedChunks.expand((rows) => rows)) user.id: user,
        };
        for (final String uid in missingIds) {
          final UserSearchUser? user = byId[uid];
          if (user != null) users[uid] = user;
        }
      }

      return Result.success(users.values.toList(growable: false));
    } catch (error) {
      return Result.error(ServerFailure('Unable to search users: $error'));
    }
  }

  Future<List<({String id, String name, String username, String profilePhoto, int followerCount})>> _prefixNameQuery(
    String prefix,
  ) {
    return _firestoreClient.query<({String id, String name, String username, String profilePhoto, int followerCount})>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.profiles,
        sourceTag: 'user_search.search_profiles_by_name',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: 'name', op: FirestoreFilterOp.isGreaterThanOrEqualTo, value: prefix),
          FirestoreFilter(field: 'name', op: FirestoreFilterOp.isLessThan, value: '$prefix\uf8ff'),
        ],
        limit: 20,
      ),
      (data, docId) => (
        id: docId,
        name: data['name'] is String ? data['name'] as String : '',
        username: data['username'] is String ? data['username'] as String : '',
        profilePhoto: data['profilePhoto'] is String ? data['profilePhoto'] as String : '',
        followerCount: data['followerCount'] is int ? data['followerCount'] as int : 0,
      ),
    );
  }

  Future<List<({String id, String name, String username, String profilePhoto, int followerCount})>>
  _prefixUsernameQueries(String prefix) async {
    final Set<String> prefixes = <String>{prefix, prefix.toLowerCase()};
    final results = await Future.wait(
      prefixes.map(
        (value) =>
            _firestoreClient.query<({String id, String name, String username, String profilePhoto, int followerCount})>(
              FirestoreQuerySpec(
                collection: FirebaseCollections.profiles,
                sourceTag: 'user_search.search_legacy_usernames',
                filters: <FirestoreFilter>[
                  FirestoreFilter(field: 'username', op: FirestoreFilterOp.isGreaterThanOrEqualTo, value: value),
                  FirestoreFilter(field: 'username', op: FirestoreFilterOp.isLessThan, value: '$value\uf8ff'),
                ],
                limit: 20,
              ),
              (data, docId) => (
                id: docId,
                name: data['name'] is String ? data['name'] as String : '',
                username: data['username'] is String ? data['username'] as String : '',
                profilePhoto: data['profilePhoto'] is String ? data['profilePhoto'] as String : '',
                followerCount: data['followerCount'] is int ? data['followerCount'] as int : 0,
              ),
            ),
      ),
    );
    return results.expand((rows) => rows).toList(growable: false);
  }

  Future<List<({String uid, String username})>> _usernamePrefixQuery(String prefix) =>
      _firestoreClient.query<({String uid, String username})>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.usernames,
          sourceTag: 'user_search.search_username_registry',
          filters: <FirestoreFilter>[
            FirestoreFilter(
              field: firestoreDocumentIdField,
              op: FirestoreFilterOp.isGreaterThanOrEqualTo,
              value: prefix,
            ),
            FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.isLessThan, value: '$prefix\uf8ff'),
          ],
          orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: firestoreDocumentIdField)],
          limit: 20,
        ),
        (data, username) => (uid: data['uid'] is String ? data['uid'] as String : '', username: username),
      );
}
