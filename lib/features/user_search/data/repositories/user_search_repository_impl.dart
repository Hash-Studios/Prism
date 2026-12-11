import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_search/domain/entities/user_search_user.dart';
import 'package:Prism/features/user_search/domain/repositories/user_search_repository.dart';
import 'package:injectable/injectable.dart';

typedef _ProfileSearchRow = ({String id, String name, String username, String profilePhoto, int followerCount});

@LazySingleton(as: UserSearchRepository)
class UserSearchRepositoryImpl implements UserSearchRepository {
  UserSearchRepositoryImpl(this._firestoreClient, this._userBlockRepository);

  final FirestoreClient _firestoreClient;
  final UserBlockRepository _userBlockRepository;
  final Map<String, _CachedUserQuery> _queryCache = <String, _CachedUserQuery>{};

  static const int _queryLimit = 20;
  static const int _whereInChunkSize = 30;
  static const int _queryCacheSize = 64;
  static const Duration _queryCacheTtl = Duration(minutes: 2);

  String _viewerScope() => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '__guest';

  String? _blockedKey(BlockedCreators blocked) => switch (blocked) {
    KnownBlockedCreators(:final uids) => (uids.toList()..sort()).join(','),
    UnknownBlockedCreators() => null,
  };

  _CachedUserQuery? _getCached(String key) {
    final _CachedUserQuery? hit = _queryCache.remove(key);
    if (hit == null) return null;
    if (!DateTime.now().isBefore(hit.expiresAt)) return null;
    _queryCache[key] = hit;
    return hit;
  }

  void _putCached(String key, List<UserSearchUser> users, {required bool saturated}) {
    _queryCache.remove(key);
    _queryCache[key] = _CachedUserQuery(
      users: users,
      saturated: saturated,
      expiresAt: DateTime.now().add(_queryCacheTtl),
    );
    if (_queryCache.length > _queryCacheSize) {
      _queryCache.remove(_queryCache.keys.first);
    }
  }

  bool _matchesQuery(UserSearchUser user, String query, String lowerQuery) =>
      user.name.startsWith(query) ||
      user.username.startsWith(query) ||
      user.username.toLowerCase().startsWith(lowerQuery);

  @override
  Future<Result<List<UserSearchUser>>> searchUsers(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Result.success(const <UserSearchUser>[]);
    }

    final String viewer = _viewerScope();
    final String? blockedSignature = _blockedKey(_userBlockRepository.blockedCreators);
    if (blockedSignature != null) {
      final String cachePrefix = '$viewer::$blockedSignature::';
      final _CachedUserQuery? exact = _getCached('$cachePrefix$trimmed');
      if (exact != null) {
        return Result.success(exact.users);
      }
      // Client-side prefix narrowing: extending any non-saturated cached prefix avoids firing Firestore queries.
      final String lowerTrimmed = trimmed.toLowerCase();
      for (int len = trimmed.length - 1; len >= 1; len--) {
        final String prefix = trimmed.substring(0, len);
        final _CachedUserQuery? parent = _getCached('$cachePrefix$prefix');
        if (parent != null && !parent.saturated) {
          final List<UserSearchUser> narrowed = parent.users
              .where((user) => _matchesQuery(user, trimmed, lowerTrimmed))
              .toList(growable: false);
          _putCached('$cachePrefix$trimmed', narrowed, saturated: false);
          return Result.success(narrowed);
        }
      }
    }

    try {
      final (results, usernameRows, blockedResult) = await (
        Future.wait(<Future<({List<_ProfileSearchRow> rows, bool saturated})>>[
          _prefixNameQuery(trimmed),
          _prefixUsernameQueries(trimmed),
        ]),
        _usernamePrefixQuery(trimmed.toLowerCase()),
        _userBlockRepository.fetchBlockedUsersList(),
      ).wait;
      if (blockedResult.isFailure) return Result.error(blockedResult.failure!);
      final Set<String> blocked = blockedResult.data!.map((row) => row.blockedUid).toSet();

      final bool saturated = results.any((batch) => batch.saturated) || usernameRows.length >= _queryLimit;

      final users = <String, UserSearchUser>{};
      for (final row in results.expand((batch) => batch.rows)) {
        if (blocked.contains(row.id)) continue;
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
          .where((uid) => uid.isNotEmpty && !blocked.contains(uid) && !users.containsKey(uid))
          .toSet()
          .toList(growable: false);
      if (missingIds.isNotEmpty) {
        final List<List<_ProfileSearchRow>> batches = await Future.wait<List<_ProfileSearchRow>>(
          <Future<List<_ProfileSearchRow>>>[
            for (int offset = 0; offset < missingIds.length; offset += _whereInChunkSize)
              _firestoreClient.query<_ProfileSearchRow>(
                FirestoreQuerySpec(
                  collection: FirebaseCollections.profiles,
                  sourceTag: 'user_search.profile_for_username',
                  filters: <FirestoreFilter>[
                    FirestoreFilter(
                      field: firestoreDocumentIdField,
                      op: FirestoreFilterOp.whereIn,
                      value: missingIds.sublist(offset, math.min(offset + _whereInChunkSize, missingIds.length)),
                    ),
                  ],
                  limit: math.min(_whereInChunkSize, missingIds.length - offset),
                  cachePolicy: FirestoreCachePolicy.memoryFirst,
                ),
                (data, docId) => (
                  id: docId,
                  name: data['name'] is String ? data['name'] as String : '',
                  username: data['username'] is String ? data['username'] as String : '',
                  profilePhoto: data['profilePhoto'] is String ? data['profilePhoto'] as String : '',
                  followerCount: data['followerCount'] is int ? data['followerCount'] as int : 0,
                ),
              ),
          ],
        );
        final Map<String, _ProfileSearchRow> byId = <String, _ProfileSearchRow>{
          for (final _ProfileSearchRow row in batches.expand((rows) => rows)) row.id: row,
        };
        for (final String uid in missingIds) {
          final _ProfileSearchRow? profile = byId[uid];
          if (profile == null) continue;
          users[uid] = UserSearchUser(
            id: profile.id,
            name: profile.name,
            username: profile.username,
            profilePhoto: profile.profilePhoto,
            followerCount: profile.followerCount,
          );
        }
      }

      final List<UserSearchUser> list = users.values.toList(growable: false);
      if (_viewerScope() == viewer) {
        final String resolvedBlockedSig = (blocked.toList()..sort()).join(',');
        _putCached('$viewer::$resolvedBlockedSig::$trimmed', list, saturated: saturated);
      }
      return Result.success(list);
    } catch (error) {
      return Result.error(ServerFailure('Unable to search users: $error'));
    }
  }

  Future<({List<_ProfileSearchRow> rows, bool saturated})> _prefixNameQuery(String prefix) async {
    final List<_ProfileSearchRow> rows = await _firestoreClient.query<_ProfileSearchRow>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.profiles,
        sourceTag: 'user_search.search_profiles_by_name',
        filters: <FirestoreFilter>[
          FirestoreFilter(field: 'name', op: FirestoreFilterOp.isGreaterThanOrEqualTo, value: prefix),
          FirestoreFilter(field: 'name', op: FirestoreFilterOp.isLessThan, value: '$prefix\uf8ff'),
        ],
        limit: _queryLimit,
      ),
      (data, docId) => (
        id: docId,
        name: data['name'] is String ? data['name'] as String : '',
        username: data['username'] is String ? data['username'] as String : '',
        profilePhoto: data['profilePhoto'] is String ? data['profilePhoto'] as String : '',
        followerCount: data['followerCount'] is int ? data['followerCount'] as int : 0,
      ),
    );
    return (rows: rows, saturated: rows.length >= _queryLimit);
  }

  Future<({List<_ProfileSearchRow> rows, bool saturated})> _prefixUsernameQueries(String prefix) async {
    final Set<String> prefixes = <String>{prefix, prefix.toLowerCase()};
    final List<List<_ProfileSearchRow>> results = await Future.wait(
      prefixes.map(
        (value) => _firestoreClient.query<_ProfileSearchRow>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.profiles,
            sourceTag: 'user_search.search_legacy_usernames',
            filters: <FirestoreFilter>[
              FirestoreFilter(field: 'username', op: FirestoreFilterOp.isGreaterThanOrEqualTo, value: value),
              FirestoreFilter(field: 'username', op: FirestoreFilterOp.isLessThan, value: '$value\uf8ff'),
            ],
            limit: _queryLimit,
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
    final bool saturated = results.any((rows) => rows.length >= _queryLimit);
    return (rows: results.expand((rows) => rows).toList(growable: false), saturated: saturated);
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
          limit: _queryLimit,
        ),
        (data, username) => (uid: data['uid'] is String ? data['uid'] as String : '', username: username),
      );
}

class _CachedUserQuery {
  const _CachedUserQuery({required this.users, required this.saturated, required this.expiresAt});

  final List<UserSearchUser> users;
  final bool saturated;
  final DateTime expiresAt;
}
