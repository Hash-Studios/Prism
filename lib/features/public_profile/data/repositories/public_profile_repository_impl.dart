import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/converters/firestore_json_converters.dart';
import 'package:Prism/core/firestore/dtos/public_user_doc_dto.dart';
import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_relation_kind.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:Prism/features/public_profile/domain/public_profile_snapshot_codec.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: PublicProfileRepository)
class PublicProfileRepositoryImpl implements PublicProfileRepository {
  PublicProfileRepositoryImpl(
    this._firestoreClient,
    this._userBlockRepository, {
    @ignoreParam Future<void> Function(String, bool)? setFollow,
    @ignoreParam DateTime Function()? clock,
    @ignoreParam Duration? wallsQueryTimeout,
  }) : _setFollow = setFollow ?? _callSetFollow,
       _clock = clock ?? DateTime.now,
       _wallsQueryTimeout = wallsQueryTimeout ?? _defaultWallsQueryTimeout;

  final FirestoreClient _firestoreClient;
  final UserBlockRepository _userBlockRepository;
  final Future<void> Function(String targetUid, bool following) _setFollow;
  final DateTime Function() _clock;
  final Duration _wallsQueryTimeout;
  final DurableJsonStore _profileSnapshots = DurableJsonStore('public_profiles');
  static final Map<String, Future<void>> _sharedSnapshotWriteTails = <String, Future<void>>{};
  final Set<String> _clearingSnapshotOwners = <String>{};
  final Map<String, String> _wallCursorByUid = <String, String>{};
  final Map<String, int> _wallGenerationByUid = <String, int>{};
  final Map<String, _CachedProfile> _profileCache = <String, _CachedProfile>{};
  final Map<String, ({PublicProfileEntity profile, DateTime cachedAt})> _fetchedProfileCache =
      <String, ({PublicProfileEntity profile, DateTime cachedAt})>{};
  final Map<String, Future<PublicProfileEntity?>> _inflightProfileFetches = <String, Future<PublicProfileEntity?>>{};
  final Map<String, _CachedUid> _uidCache = <String, _CachedUid>{};
  final Map<String, _CachedWalls> _wallsCache = <String, _CachedWalls>{};
  final Map<String, _CachedRelationScope> _relationSearchCache = <String, _CachedRelationScope>{};
  final Map<String, _CachedRelationPage> _relationPageCache = <String, _CachedRelationPage>{};
  final Set<String> _relationPageRevalidating = <String>{};

  /// Goes up with every follow and unfollow. A relation read that started before one is not saved.
  int _followEpoch = 0;

  /// Relation reads in start order, and the newest saved one per page, so an older read never replaces a newer one.
  int _relationReadCount = 0;
  final Map<String, int> _savedRelationReads = <String, int>{};
  int? _wallSession;
  bool _loggedWallSnapshotWriteError = false;
  static const int _profileReadDedupeMs = 30000;
  static const Duration _profileMemoryCacheTtl = Duration(minutes: 5);
  static const int _maxProfileCacheEntries = 200;
  static const int _searchChunkSize = 30;
  static const int _searchLimit = 5;
  static const Duration _profileMemoryTtl = Duration(minutes: 3);
  static const int _profileMemoryCacheSize = 64;
  static const Duration _uidCacheTtl = Duration(minutes: 5);
  static const int _uidCacheSize = 128;
  static const Duration _wallsMemoryTtl = Duration(minutes: 2);
  static const int _wallsMemoryCacheSize = 32;
  static const Duration _defaultWallsQueryTimeout = Duration(seconds: 8);
  static const int _wallPageSize = 12;

  /// Each next page rewrites the saved list, so the list stops growing here.
  static const int _maxSavedWalls = 120;
  static const Duration _relationSearchTtl = Duration(seconds: 60);
  static const int _relationSearchCacheSize = 16;
  static const Duration _relationPageCacheTtl = Duration(minutes: 5);
  static const int _relationPageCacheSize = 16;

  @visibleForTesting
  Future<void> flushPendingSnapshotWrites() async {
    final List<Future<void>> pending = _sharedSnapshotWriteTails.values.toList(growable: false);
    if (pending.isNotEmpty) await Future.wait<void>(pending);
  }

  @override
  Stream<PublicProfileEntity?> watchProfile(String identifier) {
    final String value = identifier.trim();
    return _watchProfileWithCache(value);
  }

  @override
  Future<PublicProfileEntity?> fetchProfile(String identifier) {
    final String value = identifier.trim();
    if (value.isEmpty || value.contains('@')) return Future<PublicProfileEntity?>.value();
    final ({PublicProfileEntity profile, DateTime cachedAt})? cached = _fetchedProfileCache[value];
    if (cached != null && _clock().difference(cached.cachedAt) < _profileMemoryCacheTtl) {
      return Future<PublicProfileEntity?>.value(cached.profile);
    }
    final Future<PublicProfileEntity?>? inflight = _inflightProfileFetches[value];
    if (inflight != null) return inflight;
    final Future<PublicProfileEntity?> future = _fetchProfileOnce(value);
    _inflightProfileFetches[value] = future;
    return future.whenComplete(() {
      if (identical(_inflightProfileFetches[value], future)) _inflightProfileFetches.remove(value);
    });
  }

  Future<PublicProfileEntity?> _fetchProfileOnce(String value) async {
    final ({String uid, PublicProfileEntity? profile})? resolved = await _resolveProfile(value);
    if (resolved == null) return null;
    PublicProfileEntity? profile = resolved.profile;
    profile ??= await _firestoreClient.getById<PublicProfileEntity?>(
      FirebaseCollections.profiles,
      resolved.uid,
      (data, docId) {
        final PublicUserDocDto doc = PublicUserDocDto.fromJson(data);
        if (doc.name.trim().isEmpty || doc.username.trim().isEmpty) return null;
        return _profileEntityFromDto(docId, doc);
      },
      sourceTag: 'profile.fetch.public_projection',
      preferCacheFirst: true,
    );
    if (profile != null) {
      _rememberProfile(value, profile);
      _rememberProfile(resolved.uid, profile);
    }
    return profile;
  }

  void _rememberProfile(String key, PublicProfileEntity profile) {
    _fetchedProfileCache.remove(key);
    _fetchedProfileCache[key] = (profile: profile, cachedAt: _clock());
    while (_fetchedProfileCache.length > _maxProfileCacheEntries) {
      _fetchedProfileCache.remove(_fetchedProfileCache.keys.first);
    }
  }

  PublicProfileEntity _profileEntityFromDto(String docId, PublicUserDocDto doc) => PublicProfileEntity(
    id: docId,
    name: doc.name,
    email: '',
    username: doc.username,
    profilePhoto: doc.profilePhoto,
    bio: doc.bio,
    links: doc.links,
    coverPhoto: doc.coverPhoto,
    followerCount: doc.followerCount,
    followingCount: doc.followingCount,
    badges: doc.badges,
    proBadge: doc.proBadge,
    frameId: _cosmeticId(doc.cosmetics['frame']),
    nameGlowId: _cosmeticId(doc.cosmetics['nameGlow']),
    xp: doc.xp,
  );

  @override
  Future<void> clearForUser(String userId) async {
    final String owner = userId.trim();
    if (owner.isEmpty) return;
    _profileCache.removeWhere((key, _) => key.startsWith('$owner::'));
    _fetchedProfileCache.clear();
    _wallsCache.removeWhere((key, _) => key.startsWith('$owner::'));
    _relationSearchCache.removeWhere((key, _) => key.startsWith('$owner::'));
    _relationPageCache.removeWhere((key, _) => key.startsWith('$owner::'));
    _clearingSnapshotOwners.add(owner);
    await _serializeSnapshotWrite(owner, () async {
      final Map<String, Map<String, Object?>> records = await _profileSnapshots.readAll();
      for (final String key in records.keys.where(
        (key) => key.startsWith('$owner::') || key.startsWith('v2::$owner::') || key.startsWith('v3::$owner::'),
      )) {
        await _profileSnapshots.delete(key);
      }
    }, allowClearing: true);
  }

  _CachedProfile? _getProfileCache(String owner, String uid) {
    final String cacheKey = '$owner::$uid';
    final _CachedProfile? hit = _profileCache.remove(cacheKey);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    _profileCache[cacheKey] = hit;
    return hit;
  }

  void _putProfileCache(String owner, String uid, PublicProfileEntity profile, {bool? isFollowed}) {
    final String cacheKey = '$owner::$uid';
    final _CachedProfile? existing = _profileCache.remove(cacheKey);
    _profileCache[cacheKey] = _CachedProfile(
      profile: profile,
      isFollowed: isFollowed ?? existing?.isFollowed,
      expiresAt: _clock().add(_profileMemoryTtl),
    );
    if (_profileCache.length > _profileMemoryCacheSize) {
      _profileCache.remove(_profileCache.keys.first);
    }
  }

  void _removeProfileCache(String owner, String uid) {
    _profileCache.remove('$owner::$uid');
  }

  String? _getUidCache(String identifier) {
    final _CachedUid? hit = _uidCache.remove(identifier);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    _uidCache[identifier] = hit;
    return hit.uid;
  }

  void _putUidCache(String identifier, String uid) {
    _uidCache.remove(identifier);
    _uidCache[identifier] = _CachedUid(uid: uid, expiresAt: _clock().add(_uidCacheTtl));
    if (_uidCache.length > _uidCacheSize) {
      _uidCache.remove(_uidCache.keys.first);
    }
  }

  _CachedWalls? _getWallsCache(String key) {
    final _CachedWalls? hit = _wallsCache.remove(key);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    _wallsCache[key] = hit;
    return hit;
  }

  void _putWallsCache(String key, List<PublicProfileWallEntity> items, {required bool hasMore}) {
    _wallsCache.remove(key);
    _wallsCache[key] = _CachedWalls(items: items, hasMore: hasMore, expiresAt: _clock().add(_wallsMemoryTtl));
    if (_wallsCache.length > _wallsMemoryCacheSize) {
      _wallsCache.remove(_wallsCache.keys.first);
    }
  }

  List<UserSummaryEntity>? _getRelationSearchCache(String key) {
    final _CachedRelationScope? hit = _relationSearchCache.remove(key);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    _relationSearchCache[key] = hit;
    return hit.summaries;
  }

  void _putRelationSearchCache(String key, List<UserSummaryEntity> summaries) {
    _relationSearchCache.remove(key);
    _relationSearchCache[key] = _CachedRelationScope(summaries: summaries, expiresAt: _clock().add(_relationSearchTtl));
    if (_relationSearchCache.length > _relationSearchCacheSize) {
      _relationSearchCache.remove(_relationSearchCache.keys.first);
    }
  }

  _CachedRelationPage? _getRelationPageCache(String key) {
    final _CachedRelationPage? hit = _relationPageCache.remove(key);
    if (hit == null) return null;
    if (!_clock().isBefore(hit.expiresAt)) return null;
    _relationPageCache[key] = hit;
    return hit;
  }

  bool _claimRelationSave(String key, int read) {
    if (read < (_savedRelationReads[key] ?? 0)) return false;
    _savedRelationReads[key] = read;
    return true;
  }

  void _putRelationPageCache(String key, RelationPage page, Set<String> blockedUids, {DateTime? savedAt}) {
    _relationPageCache.remove(key);
    _relationPageCache[key] = _CachedRelationPage(
      page: page,
      blockedUids: blockedUids,
      expiresAt: (savedAt ?? _clock()).add(_relationPageCacheTtl),
    );
    if (_relationPageCache.length > _relationPageCacheSize) {
      _relationPageCache.remove(_relationPageCache.keys.first);
    }
  }

  PublicProfileEntity _entityFromDto(String docId, PublicUserDocDto doc) => PublicProfileEntity(
    id: docId,
    name: doc.name,
    email: '',
    username: doc.username,
    profilePhoto: doc.profilePhoto,
    bio: doc.bio,
    links: doc.links,
    coverPhoto: doc.coverPhoto,
    followerCount: doc.followerCount,
    followingCount: doc.followingCount,
    badges: doc.badges,
    proBadge: doc.proBadge,
    frameId: _cosmeticId(doc.cosmetics['frame']),
    nameGlowId: _cosmeticId(doc.cosmetics['nameGlow']),
    xp: doc.xp,
  );

  bool _sameProfile(PublicProfileEntity a, PublicProfileEntity b) =>
      a.id == b.id &&
      a.name == b.name &&
      a.username == b.username &&
      a.profilePhoto == b.profilePhoto &&
      a.bio == b.bio &&
      a.coverPhoto == b.coverPhoto &&
      a.followerCount == b.followerCount &&
      a.followingCount == b.followingCount &&
      a.isFollowedByCurrentUser == b.isFollowedByCurrentUser &&
      a.proBadge == b.proBadge &&
      a.frameId == b.frameId &&
      a.nameGlowId == b.nameGlowId &&
      a.xp == b.xp &&
      a.premium == b.premium &&
      listEquals(a.badges, b.badges) &&
      mapEquals(a.links, b.links);

  Stream<PublicProfileEntity?> _watchProfileWithCache(String value) {
    final String owner = _snapshotOwner;
    final String key = 'v2::$owner::$value';
    if (value.contains('@')) return Stream<PublicProfileEntity?>.value(null);
    return Stream<PublicProfileEntity?>.multi((controller) {
      var cancelled = false;
      StreamSubscription<List<_UserRow>>? subscription;
      StreamSubscription<bool>? followSubscription;
      bool isFollowed = false;
      PublicProfileEntity? baseProfile;
      PublicProfileEntity? lastPublished;

      void publishProfile() {
        final PublicProfileEntity? base = baseProfile;
        if (base == null || cancelled || _snapshotOwner != owner) return;
        final PublicProfileEntity next = PublicProfileEntity(
          id: base.id,
          name: base.name,
          email: '',
          username: base.username,
          profilePhoto: base.profilePhoto,
          bio: base.bio,
          links: base.links,
          coverPhoto: base.coverPhoto,
          followerCount: base.followerCount,
          followingCount: base.followingCount,
          isFollowedByCurrentUser: isFollowed,
          badges: base.badges,
          proBadge: base.proBadge,
          frameId: base.frameId,
          nameGlowId: base.nameGlowId,
          xp: base.xp,
        );
        if (lastPublished != null && _sameProfile(lastPublished!, next)) return;
        lastPublished = next;
        controller.add(next);
      }

      void attachStreams(String uid) {
        final String viewerUid = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
        if (viewerUid.isNotEmpty && viewerUid != uid) {
          followSubscription = _watchFollowingEdge(viewerUid, uid).listen((followed) {
            isFollowed = followed;
            if (baseProfile != null) {
              _putProfileCache(owner, uid, baseProfile!, isFollowed: isFollowed);
            }
            publishProfile();
          }, onError: controller.addError);
        }
        subscription = _firestoreClient
            .watchQuery<_UserRow>(
              FirestoreQuerySpec(
                collection: FirebaseCollections.profiles,
                sourceTag: 'profile.stream.public_projection',
                filters: <FirestoreFilter>[
                  FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.isEqualTo, value: uid),
                ],
                limit: 1,
                isStream: true,
              ),
              (data, docId) => _UserRow(docId: docId, doc: PublicUserDocDto.fromJson(data)),
            )
            .listen((rows) {
              if (cancelled || _snapshotOwner != owner) return;
              if (rows.isEmpty) {
                baseProfile = null;
                lastPublished = null;
                _removeProfileCache(owner, uid);
                unawaited(_deleteSnapshot(owner, key));
                controller.add(null);
                return;
              }
              final PublicUserDocDto doc = rows.first.doc;
              if (doc.name.trim().isEmpty || doc.username.trim().isEmpty) {
                baseProfile = null;
                lastPublished = null;
                _removeProfileCache(owner, uid);
                unawaited(_deleteSnapshot(owner, key));
                controller.add(null);
                return;
              }
              baseProfile = _entityFromDto(rows.first.docId, doc);
              _putProfileCache(owner, uid, baseProfile!, isFollowed: isFollowed);
              _rememberProfile(value, baseProfile!);
              _rememberProfile(uid, baseProfile!);
              unawaited(_writeSnapshot(owner, key, _profileToMap(baseProfile!)).catchError((Object _) {}));
              publishProfile();
            }, onError: controller.addError);
      }

      controller.onCancel = () async {
        cancelled = true;
        await Future.wait<void>(<Future<void>>[
          if (subscription != null) subscription!.cancel(),
          if (followSubscription != null) followSubscription!.cancel(),
        ]);
      };

      // Memory cache hit: emit synchronously at 0ms and attach live watchers immediately.
      final String? cachedUid = _getUidCache(value);
      final _CachedProfile? memoryHit = cachedUid != null ? _getProfileCache(owner, cachedUid) : null;
      if (memoryHit != null && cachedUid != null) {
        baseProfile = memoryHit.profile;
        if (memoryHit.isFollowed != null) isFollowed = memoryHit.isFollowed!;
        attachStreams(cachedUid);
        publishProfile();
        unawaited(() async {
          try {
            await Future.wait<void>(<Future<void>>[
              subscription!.asFuture<void>(),
              if (followSubscription != null) followSubscription!.asFuture<void>(),
            ]);
          } catch (error, stackTrace) {
            if (!cancelled) controller.addError(error, stackTrace);
          } finally {
            if (!cancelled) controller.close();
          }
        }());
        return;
      }

      unawaited(() async {
        try {
          // Emit any valid disk snapshot IMMEDIATELY before awaiting network resolution so cold offline opens paint at 0ms.
          PublicProfileEntity? diskProfile;
          Map<String, Object?>? diskCached;
          try {
            diskCached = await _readSnapshot(owner, key);
          } catch (_) {
            // The saved copy is optional: load the profile from the network.
          }
          if (cancelled || _snapshotOwner != owner) return;
          if (diskCached != null) {
            final PublicProfileEntity candidate = _profileFromMap(diskCached);
            if (candidate.id.isNotEmpty && candidate.name.trim().isNotEmpty && candidate.username.trim().isNotEmpty) {
              diskProfile = candidate;
              baseProfile = candidate;
              _putProfileCache(owner, candidate.id, candidate);
              publishProfile();
            } else {
              unawaited(_deleteSnapshot(owner, key));
            }
          }

          String uid;
          if (diskProfile != null && diskProfile.id == value) {
            // Identifier is already the verified UID from disk snapshot: skip redundant pre-stream getById.
            uid = value;
            _putUidCache(value, value);
          } else {
            ({String uid, PublicProfileEntity? profile})? resolved;
            try {
              resolved = await _resolveProfile(value);
            } catch (error, stackTrace) {
              if (cancelled || _snapshotOwner != owner) return;
              if (diskProfile != null) {
                // Offline fallback: keep the already-emitted disk profile and attach streams on its UID.
                uid = diskProfile.id;
                attachStreams(uid);
                await Future.wait<void>(<Future<void>>[
                  subscription!.asFuture<void>(),
                  if (followSubscription != null) followSubscription!.asFuture<void>(),
                ]);
                return;
              }
              controller.addError(error, stackTrace);
              return;
            }
            if (cancelled || _snapshotOwner != owner) return;
            if (resolved == null) {
              baseProfile = null;
              lastPublished = null;
              unawaited(_deleteSnapshot(owner, key));
              controller.add(null);
              return;
            }
            uid = resolved.uid;
            if (resolved.profile != null) {
              _rememberProfile(value, resolved.profile!);
              _rememberProfile(uid, resolved.profile!);
            }
            PublicProfileEntity? profile = resolved.profile;
            if (diskProfile != null && diskProfile.id != uid) {
              // The username belongs to someone else now, so the saved profile must leave the screen.
              baseProfile = null;
              lastPublished = null;
              unawaited(_deleteSnapshot(owner, key));
              if (profile == null && _getProfileCache(owner, uid) == null) {
                try {
                  profile = (await _resolveProfile(uid))?.profile;
                } catch (_) {
                  // The live profile below still loads it.
                }
                if (cancelled || _snapshotOwner != owner) return;
                if (profile == null) controller.add(null);
              }
            }
            final _CachedProfile? byUidCache = _getProfileCache(owner, uid);
            if (byUidCache != null) {
              baseProfile = byUidCache.profile;
              if (byUidCache.isFollowed != null) isFollowed = byUidCache.isFollowed!;
              publishProfile();
            } else if (profile != null) {
              baseProfile = profile;
              _putProfileCache(owner, uid, profile);
              publishProfile();
            }
          }

          attachStreams(uid);
          await Future.wait<void>(<Future<void>>[
            subscription!.asFuture<void>(),
            if (followSubscription != null) followSubscription!.asFuture<void>(),
          ]);
        } catch (error, stackTrace) {
          if (!cancelled) controller.addError(error, stackTrace);
        } finally {
          if (!cancelled) controller.close();
        }
      }());
    });
  }

  Stream<bool> _watchFollowingEdge(String currentUserId, String targetUserId) => _firestoreClient
      .watchQuery<String>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.profileFollowing(currentUserId),
          sourceTag: 'profile.following_edge',
          filters: <FirestoreFilter>[
            FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.isEqualTo, value: targetUserId),
          ],
          limit: 1,
          isStream: true,
        ),
        (_, docId) => docId,
      )
      .map((rows) => rows.isNotEmpty);

  Future<({String uid, PublicProfileEntity? profile})?> _resolveProfile(String identifier) async {
    final String? cachedUid = _getUidCache(identifier);
    if (cachedUid != null) {
      return (uid: cachedUid, profile: null);
    }
    final Map<String, dynamic>? directProfile = await _firestoreClient.getById<Map<String, dynamic>>(
      FirebaseCollections.profiles,
      identifier,
      (data, _) => data,
      sourceTag: 'profile.resolve_by_uid',
      preferCacheFirst: true,
    );
    if (directProfile != null &&
        directProfile['name'] is String &&
        (directProfile['name'] as String).trim().isNotEmpty) {
      _putUidCache(identifier, identifier);
      final PublicUserDocDto dto = PublicUserDocDto.fromJson(directProfile);
      final PublicProfileEntity? entity = dto.username.trim().isNotEmpty
          ? _profileEntityFromDto(identifier, dto)
          : null;
      return (uid: identifier, profile: entity);
    }
    final String? registeredUid = await _firestoreClient
        .getById<String>(
          FirebaseCollections.usernames,
          identifier.toLowerCase(),
          (data, _) => data['uid'] is String ? data['uid'] as String : '',
          // Not cache-first: a username can move to another account.
          sourceTag: 'profile.resolve_username',
        )
        .then((uid) => uid?.isNotEmpty == true ? uid : null);
    if (registeredUid != null) {
      _putUidCache(identifier, registeredUid);
      return (uid: registeredUid, profile: null);
    }

    // Older public profiles predate the username registry. Only resolve when the allowlisted projection
    // has one unambiguous exact username match.
    final List<String> candidates = <String>{identifier, identifier.toLowerCase()}.toList(growable: false);
    final List<List<_UserRow>> batches = await Future.wait<List<_UserRow>>(
      candidates.map(
        (username) => _firestoreClient.query<_UserRow>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.profiles,
            sourceTag: 'profile.resolve_legacy_username',
            filters: <FirestoreFilter>[
              FirestoreFilter(field: 'username', op: FirestoreFilterOp.isEqualTo, value: username),
            ],
            limit: 2,
            cachePolicy: FirestoreCachePolicy.memoryFirst,
            dedupeWindowMs: _profileReadDedupeMs,
          ),
          (data, docId) => _UserRow(docId: docId, doc: PublicUserDocDto.fromJson(data)),
        ),
      ),
    );
    final Map<String, _UserRow> matches = <String, _UserRow>{
      for (final _UserRow row in batches.expand((rows) => rows)) row.docId: row,
    };
    if (matches.length != 1) return null;
    final _UserRow match = matches.values.single;
    _putUidCache(identifier, match.docId);
    final PublicProfileEntity? entity = match.doc.name.trim().isNotEmpty && match.doc.username.trim().isNotEmpty
        ? _profileEntityFromDto(match.docId, match.doc)
        : null;
    return (uid: match.docId, profile: entity);
  }

  PublicProfileEntity _profileFromMap(Map<String, Object?> data) => PublicProfileEntity(
    id: data['id']?.toString() ?? '',
    name: data['name']?.toString() ?? '',
    email: '',
    username: data['username']?.toString() ?? '',
    profilePhoto: data['profilePhoto']?.toString() ?? '',
    bio: data['bio']?.toString() ?? '',
    links: Map<String, String>.from(data['links'] as Map? ?? const <String, String>{}),
    coverPhoto: data['coverPhoto']?.toString() ?? '',
    followerCount: data['followerCount'] is int ? data['followerCount']! as int : 0,
    followingCount: data['followingCount'] is int ? data['followingCount']! as int : 0,
    badges: const FirestoreStringListConverter().fromJson(data['badges']),
    frameId: _cosmeticId(data['frameId']?.toString()),
    nameGlowId: _cosmeticId(data['nameGlowId']?.toString()),
    xp: data['xp'] is int ? data['xp']! as int : 0,
  );

  String? _cosmeticId(String? id) => id == null || id.isEmpty ? null : id;

  Map<String, Object?> _profileToMap(PublicProfileEntity profile) => <String, Object?>{
    'id': profile.id,
    'name': profile.name,
    'username': profile.username,
    'profilePhoto': profile.profilePhoto,
    'bio': profile.bio,
    'links': profile.links,
    'followerCount': profile.followerCount,
    'followingCount': profile.followingCount,
    'coverPhoto': profile.coverPhoto,
    'badges': profile.badges,
    'frameId': profile.frameId,
    'nameGlowId': profile.nameGlowId,
    'xp': profile.xp,
  };

  Future<Map<String, Object?>?> _readSnapshot(String owner, String key) async {
    final Future<void>? tail = _sharedSnapshotWriteTails[owner];
    if (tail != null) await tail;
    return _profileSnapshots.read(key);
  }

  /// The saved walls of a creator, or null when there are none or they cannot be read.
  Future<({List<PublicProfileWallEntity> items, bool hasMore})?> _readSavedWalls(String owner, String key) async {
    try {
      final Map<String, Object?>? saved = await _readSnapshot(owner, key);
      if (saved == null) return null;
      return (
        items: PublicProfileSnapshotCodec.decodeWalls(saved)
            .map((w) => PublicProfileSnapshotCodec.wallFromDto(w.doc, w.doc.id, firestoreDocumentId: w.documentId))
            .toList(growable: false),
        hasMore: saved['hasMore'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSnapshot(String owner, String key, Map<String, Object?> value) =>
      _serializeSnapshotWrite(owner, () => _profileSnapshots.write(key, value));

  Future<void> _deleteSnapshot(String owner, String key) async {
    try {
      await _serializeSnapshotWrite(owner, () => _profileSnapshots.delete(key));
    } catch (_) {}
  }

  Future<void> _serializeSnapshotWrite(String owner, Future<void> Function() action, {bool allowClearing = false}) {
    final Future<void> previous = _sharedSnapshotWriteTails[owner] ?? Future<void>.value();
    final Future<void> next = previous.catchError((Object _) {}).then((_) async {
      if (!allowClearing && _clearingSnapshotOwners.contains(owner)) return;
      try {
        await action();
      } on DurableJsonRecordTooLargeException {
        // The store has room, so the other saved profiles stay.
        rethrow;
      } on DurableJsonStoreLimitException {
        // A full store refuses every new profile. These are copies of server data, so start again.
        await _profileSnapshots.clear();
      }
    });
    final Future<void> tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _sharedSnapshotWriteTails[owner] = tail;
    return next.whenComplete(() {
      if (identical(_sharedSnapshotWriteTails[owner], tail)) _sharedSnapshotWriteTails.remove(owner);
    });
  }

  @override
  Future<Result<({List<PublicProfileWallEntity> items, bool hasMore})>> fetchWalls({
    required String userId,
    required bool refresh,
    void Function(({List<PublicProfileWallEntity> items, bool hasMore}))? onCached,
  }) async {
    final String owner = _snapshotOwner;
    final int session = CoinsService.instance.economySession;
    if (_wallSession != session) {
      _wallSession = session;
      _wallCursorByUid.clear();
      _wallGenerationByUid.clear();
      _wallsCache.clear();
    }
    final String uid = userId.trim();
    if (uid.isEmpty || uid.contains('@')) {
      return Result.success((items: const <PublicProfileWallEntity>[], hasMore: false));
    }
    final String cursorKey = '$owner::$uid';
    final String wallsCacheKey = '$owner::$uid::$session';
    final int generation = (_wallGenerationByUid[cursorKey] ?? 0) + (refresh ? 1 : 0);
    _wallGenerationByUid[cursorKey] = generation;
    if (refresh) _wallCursorByUid.remove(cursorKey);
    final String? startAfterDocId = _wallCursorByUid[cursorKey];
    bool isCurrent() =>
        _snapshotOwner == owner &&
        CoinsService.instance.economySession == session &&
        _wallGenerationByUid[cursorKey] == generation;
    final String snapshotKey = 'v2::$owner::walls:$uid';
    // Fast-path: if the creator is already known to be blocked, skip firing the walls query.
    final BlockedCreators knownBlocked = _userBlockRepository.blockedCreators;
    if (knownBlocked is KnownBlockedCreators && knownBlocked.uids.contains(uid)) {
      final BlockedCreators verified = await _userBlockRepository.loadBlockedCreators();
      if (verified is UnknownBlockedCreators) {
        return Result.error(const ServerFailure('Unable to load blocked creators.'));
      }
      if (!isCurrent()) {
        return Result.error(const ServerFailure('Profile wall request was superseded.'));
      }
      if (verified.blocks(uid)) {
        return Result.success((items: const <PublicProfileWallEntity>[], hasMore: false));
      }
    }

    // Check fresh in-memory walls cache BEFORE querying network on profile opens (onCached != null)
    // or non-refresh first-page reads. Explicit pull-to-refresh (refresh: true, onCached: null) bypasses this.
    if (onCached != null || (!refresh && startAfterDocId == null)) {
      final _CachedWalls? memoryWalls = _getWallsCache(wallsCacheKey);
      if (memoryWalls != null) {
        final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
        if (!isCurrent()) {
          return Result.error(const ServerFailure('Profile wall request was superseded.'));
        }
        if (blocked is KnownBlockedCreators && blocked.blocks(uid)) {
          _wallsCache.remove(wallsCacheKey);
          return Result.success((items: const <PublicProfileWallEntity>[], hasMore: false));
        }
        final String? lastDocId = memoryWalls.items.lastOrNull?.firestoreDocumentId;
        if (lastDocId != null) _wallCursorByUid[cursorKey] = lastDocId;
        return Result.success((items: memoryWalls.items, hasMore: memoryWalls.hasMore));
      }
    }

    // Overlap blocked-creators load with the Firestore walls query.
    final Future<BlockedCreators> blockedFuture = _userBlockRepository.loadBlockedCreators();
    bool queryFinished = false;
    if (onCached != null) {
      () async {
        final saved = await _readSavedWalls(owner, snapshotKey);
        await blockedFuture;
        final BlockedCreators blocked = _userBlockRepository.blockedCreators;
        if (queryFinished || !isCurrent() || saved == null || saved.items.isEmpty) return;
        if (blocked is! KnownBlockedCreators || blocked.blocks(uid)) return;
        // Only the first page: the fresh page replaces it, so a longer list would shrink under the user's finger.
        onCached((
          items: saved.items.take(_wallPageSize).toList(growable: false),
          hasMore: saved.hasMore || saved.items.length > _wallPageSize,
        ));
      }().ignore();
    }
    String? queryError;
    List<_WallRow>? fetchedRows;
    final Future<void> queryFuture = _firestoreClient
        .query<_WallRow>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.walls,
            sourceTag: 'public_profile.fetch_walls',
            filters: <FirestoreFilter>[
              const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
              FirestoreFilter(field: 'creatorUid', op: FirestoreFilterOp.isEqualTo, value: uid),
            ],
            orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: _wallPageSize,
            startAfterDocId: startAfterDocId,
            cachePolicy: refresh ? FirestoreCachePolicy.networkOnly : FirestoreCachePolicy.memoryFirst,
            dedupeWindowMs: refresh ? 0 : _profileReadDedupeMs,
          ),
          (data, docId) => _WallRow(docId: docId, doc: WallDocDto.fromJson(data)),
        )
        .timeout(_wallsQueryTimeout)
        .then<void>((rows) => fetchedRows = rows, onError: (Object error) => queryError = '$error')
        .whenComplete(() => queryFinished = true);

    await Future.wait<void>(<Future<void>>[blockedFuture, queryFuture]);
    final BlockedCreators blocked = _userBlockRepository.blockedCreators;
    if (!isCurrent()) {
      return Result.error(const ServerFailure('Profile wall request was superseded.'));
    }
    if (blocked is KnownBlockedCreators && blocked.blocks(uid)) {
      _wallsCache.remove(wallsCacheKey);
      return Result.success((items: const <PublicProfileWallEntity>[], hasMore: false));
    }
    if (blocked is UnknownBlockedCreators && queryError == null) {
      return Result.error(const ServerFailure('Unable to load blocked creators.'));
    }

    if (queryError == null && fetchedRows != null) {
      final List<_WallRow> rows = fetchedRows!;
      final items = rows
          .map((row) => PublicProfileSnapshotCodec.wallFromDto(row.doc, row.docId, firestoreDocumentId: row.docId))
          .toList(growable: false);
      if (rows.isNotEmpty) _wallCursorByUid[cursorKey] = rows.last.docId;
      if (refresh) _putWallsCache(wallsCacheKey, items, hasMore: rows.length == _wallPageSize);

      // Persist durable snapshot off the critical response path.
      unawaited(
        _serializeSnapshotWrite(owner, () async {
          if (!isCurrent()) return;
          List<PublicProfileSnapshotWall> previous = const <PublicProfileSnapshotWall>[];
          if (!refresh) {
            try {
              final Map<String, Object?>? saved = await _profileSnapshots.read(snapshotKey);
              if (saved != null) previous = PublicProfileSnapshotCodec.decodeWalls(saved);
            } catch (_) {}
            // Without the pages before it, a later page must not become the start of the saved list.
            if (previous.isEmpty || previous.length >= _maxSavedWalls) return;
            // When the page before this one was not saved, this page would leave a gap. Without a cursor this is the
            // first page, which must not go after the saved walls. Old copies can lack the ids.
            if (startAfterDocId == null ||
                (previous.last.documentId != null && !previous.any((wall) => wall.documentId == startAfterDocId))) {
              return;
            }
          }
          if (!isCurrent()) return;
          final Map<String, PublicProfileSnapshotWall> uniqueRows = <String, PublicProfileSnapshotWall>{
            for (final wall in previous) wall.doc.id: wall,
            for (final row in rows)
              (row.doc.id.isNotEmpty ? row.doc.id : row.docId): (doc: row.doc, documentId: row.docId),
          };
          await _profileSnapshots.write(
            snapshotKey,
            PublicProfileSnapshotCodec.encodeWalls(
              uniqueRows.entries
                  .take(_maxSavedWalls)
                  .map(
                    (entry) => entry.value.doc.id.isEmpty
                        ? (doc: entry.value.doc.copyWith(id: entry.key), documentId: entry.value.documentId)
                        : entry.value,
                  ),
              hasMore: rows.length == _wallPageSize || uniqueRows.length > _maxSavedWalls,
            ),
          );
        }).catchError((Object error, StackTrace stackTrace) {
          if (_loggedWallSnapshotWriteError) return;
          _loggedWallSnapshotWriteError = true;
          logger.w('Could not save profile walls snapshot.', error: error, stackTrace: stackTrace);
        }),
      );

      return Result.success((items: items, hasMore: rows.length == _wallPageSize));
    }

    if (isCurrent()) {
      // A refresh dropped the cursor. The next page must follow these walls, not load the first page again.
      void continueAfter(List<PublicProfileWallEntity> walls) {
        final String? lastDocId = walls.lastOrNull?.firestoreDocumentId;
        if (refresh && lastDocId != null) _wallCursorByUid[cursorKey] = lastDocId;
      }

      final _CachedWalls? memoryWalls = _getWallsCache(wallsCacheKey);
      if (memoryWalls != null) {
        continueAfter(memoryWalls.items);
        return Result.success((items: memoryWalls.items, hasMore: memoryWalls.hasMore));
      }
      final saved = await _readSavedWalls(owner, snapshotKey);
      if (saved != null && isCurrent()) {
        continueAfter(saved.items);
        return Result.success(saved);
      }
      if (blocked is UnknownBlockedCreators) {
        return Result.error(const ServerFailure('Unable to load blocked creators.'));
      }
    }
    return Result.error(ServerFailure('Unable to fetch profile walls: $queryError'));
  }

  ({String collection, String sourceTag}) _relationSource(String uid, UserRelationKind kind, String use) =>
      switch (kind) {
        UserRelationKind.followers => (
          collection: FirebaseCollections.profileFollowers(uid),
          sourceTag: 'public_profile.relation_$use.followers',
        ),
        UserRelationKind.following => (
          collection: FirebaseCollections.profileFollowing(uid),
          sourceTag: 'public_profile.relation_$use.following',
        ),
      };

  @override
  Future<Result<List<String>>> fetchRelationIds({required String profileUid, required UserRelationKind kind}) async {
    final String uid = profileUid.trim();
    if (uid.isEmpty) return Result.success(const <String>[]);
    final source = _relationSource(uid, kind, 'ids');
    try {
      final List<String> ids = await _firestoreClient.query<String>(
        FirestoreQuerySpec(
          collection: source.collection,
          sourceTag: source.sourceTag,
          orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
          limit: PublicProfileRepository.relationIdsLimit,
          cachePolicy: FirestoreCachePolicy.memoryFirst,
          dedupeWindowMs: _profileReadDedupeMs,
        ),
        (_, docId) => docId,
      );
      return Result.success(ids);
    } catch (_) {
      return Result.error(const ServerFailure('Unable to load relation list.'));
    }
  }

  /// A saved page has no user that was blocked when it was saved, so an unblock needs a new read.
  static bool _missesUnblocked(Set<String> savedBlockedUids, BlockedCreators blocked) =>
      blocked is KnownBlockedCreators && !blocked.uids.containsAll(savedBlockedUids);

  RelationPage _filterRelationPage(RelationPage page, BlockedCreators blocked) {
    if (blocked is! KnownBlockedCreators) return page;
    final List<UserSummaryEntity> filtered = page.users
        .where((user) => !blocked.blocks(user.id))
        .toList(growable: false);
    if (filtered.length == page.users.length) return page;
    return RelationPage(users: filtered, next: page.next);
  }

  Future<CachedRelationPageSnapshot?> _readSavedRelationPage(String owner, String key) async {
    try {
      final Map<String, Object?>? saved = await _readSnapshot(owner, key);
      if (saved == null) return null;
      return PublicProfileSnapshotCodec.decodeRelationPage(saved);
    } catch (_) {
      return null;
    }
  }

  Future<RelationPage> _fetchRelationPageRemote({
    required String uid,
    required UserRelationKind kind,
    required BlockedCreators blocked,
    RelationCursor? cursor,
  }) async {
    final source = _relationSource(uid, kind, 'page');
    // The document id breaks createdAt ties, so a page boundary never repeats or skips an edge.
    final List<RelationCursor> edges = await _firestoreClient.query<RelationCursor>(
      FirestoreQuerySpec(
        collection: source.collection,
        sourceTag: source.sourceTag,
        orderBy: const <FirestoreOrderBy>[
          FirestoreOrderBy(field: 'createdAt', descending: true),
          FirestoreOrderBy(field: firestoreDocumentIdField, descending: true),
        ],
        startAfterFieldValues: cursor == null ? null : <Object?>[cursor.createdAt, cursor.edgeId],
        limit: PublicProfileRepository.relationPageSize,
        // The first page is saved. Offline, any other policy can answer with a partial list from the SDK cache.
        cachePolicy: cursor == null ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.memoryFirst,
        dedupeWindowMs: cursor == null ? 0 : _profileReadDedupeMs,
      ),
      (data, docId) => RelationCursor(createdAt: data['createdAt'], edgeId: docId),
    );
    final List<String> ids = edges
        .map((edge) => edge.edgeId)
        .where((id) => !blocked.blocks(id))
        .toList(growable: false);
    return RelationPage(
      // The first page is saved, so its profiles and follow states must be complete too.
      users: await _summaries(
        ids,
        cachePolicy: cursor == null ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.memoryFirst,
      ),
      next: edges.length < PublicProfileRepository.relationPageSize ? null : edges.last,
    );
  }

  void _revalidateRelationPageInBackground({
    required String owner,
    required String uid,
    required UserRelationKind kind,
    required String memKey,
    required String diskKey,
  }) {
    if (!_relationPageRevalidating.add(memKey)) return;
    final int epoch = _followEpoch;
    final int read = ++_relationReadCount;
    unawaited(() async {
      try {
        final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
        if (blocked is! KnownBlockedCreators || _snapshotOwner != owner) return;
        final RelationPage fresh = await _fetchRelationPageRemote(uid: uid, kind: kind, blocked: blocked);
        if (_snapshotOwner != owner || epoch != _followEpoch || !_claimRelationSave(memKey, read)) return;
        _putRelationPageCache(memKey, fresh, blocked.uids);
        await _writeSnapshot(
          owner,
          diskKey,
          PublicProfileSnapshotCodec.encodeRelationPage(
            fresh,
            cachedAtMs: _clock().millisecondsSinceEpoch,
            blockedUids: blocked.uids,
          ),
        );
      } catch (_) {
        // Offline or transient failure: keep serving the cached snapshot.
      } finally {
        _relationPageRevalidating.remove(memKey);
      }
    }());
  }

  @override
  Future<Result<RelationPage>> fetchRelationPage({
    required String profileUid,
    required UserRelationKind kind,
    RelationCursor? cursor,
    bool refresh = false,
  }) async {
    final String uid = profileUid.trim();
    if (uid.isEmpty) return Result.success(const RelationPage(users: <UserSummaryEntity>[], next: null));
    final String owner = _snapshotOwner;
    final String memKey = '$owner::${kind.name}::$uid';
    final String diskKey = '${_relationPagePrefix(owner)}${kind.name}:$uid';
    final int epoch = _followEpoch;
    final int read = ++_relationReadCount;
    try {
      final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
      if (cursor == null && !refresh) {
        final _CachedRelationPage? memoryHit = _getRelationPageCache(memKey);
        if (memoryHit != null && !_missesUnblocked(memoryHit.blockedUids, blocked)) {
          return Result.success(_filterRelationPage(memoryHit.page, blocked));
        }
        final CachedRelationPageSnapshot? diskHit = await _readSavedRelationPage(owner, diskKey);
        if (diskHit != null && _snapshotOwner == owner && !_missesUnblocked(diskHit.blockedUids, blocked)) {
          final RelationPage filtered = _filterRelationPage(diskHit.page, blocked);
          final int ageMs = _clock().millisecondsSinceEpoch - diskHit.cachedAtMs;
          final bool fresh = ageMs >= 0 && ageMs < _relationPageCacheTtl.inMilliseconds;
          if (fresh && epoch == _followEpoch) {
            _putRelationPageCache(
              memKey,
              diskHit.page,
              diskHit.blockedUids,
              savedAt: DateTime.fromMillisecondsSinceEpoch(diskHit.cachedAtMs),
            );
          }
          if (!fresh && blocked is KnownBlockedCreators) {
            _revalidateRelationPageInBackground(owner: owner, uid: uid, kind: kind, memKey: memKey, diskKey: diskKey);
          }
          return Result.success(filtered);
        }
      }
      if (blocked is! KnownBlockedCreators) {
        return Result.error(const ServerFailure('Unable to load blocked creators.'));
      }
      final RelationPage page = await _fetchRelationPageRemote(uid: uid, kind: kind, blocked: blocked, cursor: cursor);
      if (cursor == null && _snapshotOwner == owner && epoch == _followEpoch && _claimRelationSave(memKey, read)) {
        _putRelationPageCache(memKey, page, blocked.uids);
        unawaited(
          _writeSnapshot(
            owner,
            diskKey,
            PublicProfileSnapshotCodec.encodeRelationPage(
              page,
              cachedAtMs: _clock().millisecondsSinceEpoch,
              blockedUids: blocked.uids,
            ),
          ).catchError((Object _) {}),
        );
      }
      return Result.success(page);
    } catch (_) {
      // A failed refresh must say so. The list on screen stays.
      if (cursor == null && !refresh && _snapshotOwner == owner) {
        final _CachedRelationPage? memoryHit = _relationPageCache[memKey];
        if (memoryHit != null) {
          return Result.success(_filterRelationPage(memoryHit.page, _userBlockRepository.blockedCreators));
        }
        final CachedRelationPageSnapshot? diskHit = await _readSavedRelationPage(owner, diskKey);
        if (diskHit != null && _snapshotOwner == owner) {
          return Result.success(_filterRelationPage(diskHit.page, _userBlockRepository.blockedCreators));
        }
      }
      return Result.error(const ServerFailure('Unable to load relation list.'));
    }
  }

  @override
  Future<Result<void>> follow({
    required String currentUserId,
    required String currentUserEmail,
    required String targetUserId,
    required String targetUserEmail,
  }) {
    return _setFollowing(
      follow: true,
      currentUserId: currentUserId,
      currentUserEmail: currentUserEmail,
      targetUserId: targetUserId,
      targetUserEmail: targetUserEmail,
    );
  }

  @override
  Future<Result<void>> unfollow({
    required String currentUserId,
    required String currentUserEmail,
    required String targetUserId,
    required String targetUserEmail,
  }) {
    return _setFollowing(
      follow: false,
      currentUserId: currentUserId,
      currentUserEmail: currentUserEmail,
      targetUserId: targetUserId,
      targetUserEmail: targetUserEmail,
    );
  }

  Future<Result<void>> _setFollowing({
    required bool follow,
    required String currentUserId,
    required String currentUserEmail,
    required String targetUserId,
    required String targetUserEmail,
  }) async {
    final String verb = follow ? 'follow' : 'unfollow';
    if (currentUserId.trim().isEmpty || targetUserId.trim().isEmpty || currentUserId == targetUserId) {
      return Result.error(ServerFailure('Unable to $verb user: invalid profile id.'));
    }
    if (!follow) unawaited(StarterFollows.noteUnfollow(targetUserId.trim()));
    try {
      final String target = targetUserId.trim();
      await _setFollow(target, follow);
      _forgetRelationPages(currentUserId.trim(), target);
      if (getIt.isRegistered<PersonalizedFeedRepository>()) {
        unawaited(getIt<PersonalizedFeedRepository>().invalidateFollowingCache(userId: currentUserId.trim()));
      }
      return Result.success<void>(null);
    } catch (error) {
      return Result.error(ServerFailure('Unable to $verb user: $error'));
    }
  }

  static String _relationPagePrefix(String owner) => 'v3::$owner::relation_page:';

  /// Any saved page can hold the follow button state of [target], so all pages of this viewer go.
  void _forgetRelationPages(String viewer, String target) {
    _followEpoch++;
    // Not the current owner: the account can change while the callable runs.
    final String owner = viewer;
    _relationPageCache.removeWhere((key, _) => key.startsWith('$owner::'));
    _relationSearchCache.removeWhere((key, _) => key.startsWith('$owner::'));
    // The follow callable writes on the server, so the client does not drop these reads by itself.
    _firestoreClient
      ..invalidateQueryCache(collection: FirebaseCollections.profileFollowing(viewer))
      ..invalidateQueryCache(collection: FirebaseCollections.profileFollowers(target));
    unawaited(
      _serializeSnapshotWrite(owner, () async {
        final Map<String, Map<String, Object?>> records = await _profileSnapshots.readAll();
        for (final String key in records.keys.where((key) => key.startsWith(_relationPagePrefix(owner)))) {
          await _profileSnapshots.delete(key);
        }
      }).catchError((Object _) {}),
    );
  }

  static Future<void> _callSetFollow(String targetUid, bool following) async {
    await appFunctions.httpsCallable('setFollow').call<Object?>(<String, Object?>{
      'targetUid': targetUid,
      'following': following,
    });
  }

  List<String> _uniqueUserIds(List<String> ids) =>
      ids.map((id) => id.trim()).where((id) => id.isNotEmpty && !id.contains('@')).toSet().toList();

  Future<Set<String>> _followingIds(
    List<String> ids, {
    FirestoreCachePolicy cachePolicy = FirestoreCachePolicy.memoryFirst,
  }) async {
    final String currentUserId = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
    if (currentUserId.isEmpty || ids.isEmpty) return <String>{};
    final List<String> found = <String>[];
    int next = 0;
    Future<void> loadNext() async {
      while (next < ids.length) {
        final int start = next;
        next += 30;
        final List<String> chunk = ids.sublist(start, math.min(start + 30, ids.length));
        found.addAll(
          await _firestoreClient.query<String>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.profileFollowing(currentUserId),
              sourceTag: 'public_profile.following_ids',
              filters: <FirestoreFilter>[
                FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.whereIn, value: chunk),
              ],
              limit: chunk.length,
              cachePolicy: cachePolicy,
              dedupeWindowMs: _profileReadDedupeMs,
            ),
            (_, docId) => docId,
          ),
        );
      }
    }

    await Future.wait(List.generate(math.min(4, (ids.length / 30).ceil()), (_) => loadNext()));
    return found.toSet();
  }

  UserSummaryEntity _toSummary(_UserRow row, Set<String> followingSet) => UserSummaryEntity(
    id: row.docId,
    name: row.doc.name,
    email: '',
    username: row.doc.username,
    profilePhoto: row.doc.profilePhoto,
    isFollowedByCurrentUser: followingSet.contains(row.docId),
  );

  /// Summaries for [ids] in the same order. Ids without a profile are left out.
  Future<List<UserSummaryEntity>> _summaries(
    List<String> ids, {
    FirestoreCachePolicy cachePolicy = FirestoreCachePolicy.memoryFirst,
  }) async {
    if (ids.isEmpty) return const <UserSummaryEntity>[];
    final followingFuture = _followingIds(ids, cachePolicy: cachePolicy);
    followingFuture.ignore();
    final chunkedResults = await Future.wait(<Future<List<_UserRow>>>[
      for (int i = 0; i < ids.length; i += 30)
        _firestoreClient.query<_UserRow>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.profiles,
            sourceTag: 'public_profile.fetch_user_summaries',
            filters: <FirestoreFilter>[
              FirestoreFilter(
                field: firestoreDocumentIdField,
                op: FirestoreFilterOp.whereIn,
                value: ids.sublist(i, math.min(i + 30, ids.length)),
              ),
            ],
            limit: math.min(30, ids.length - i),
            cachePolicy: cachePolicy,
            dedupeWindowMs: _profileReadDedupeMs,
          ),
          (data, docId) => _UserRow(docId: docId, doc: PublicUserDocDto.fromJson(data)),
        ),
    ]);

    final Set<String> followingSet = await followingFuture;
    final Map<String, _UserRow> byId = <String, _UserRow>{
      for (final row in chunkedResults.expand((rows) => rows)) row.docId: row,
    };
    // Preserve the original ordering of the input UID list.
    return ids
        .map((id) => byId[id])
        .whereType<_UserRow>()
        .map((row) => _toSummary(row, followingSet))
        .toList(growable: false);
  }

  @override
  Future<Result<({List<UserSummaryEntity> items, bool hasMore})>> fetchUserSummariesPage({
    required List<String> userIds,
    required int page,
  }) async {
    final String owner = _snapshotOwner;
    final List<String> unique = _uniqueUserIds(userIds);
    try {
      final start = page * PublicProfileRepository.summariesPageSize;
      if (start >= unique.length) {
        return Result.success((items: const <UserSummaryEntity>[], hasMore: false));
      }
      final end = math.min(start + PublicProfileRepository.summariesPageSize, unique.length);
      final pageUserIds = unique.sublist(start, end);
      final String pageIdentity = sha256.convert(utf8.encode(pageUserIds.join(','))).toString();
      final String cacheKey = 'v3::$owner::summaries:$page:$pageIdentity';

      final ordered = await _summaries(pageUserIds);
      if (_snapshotOwner == owner) {
        unawaited(
          _writeSnapshot(
            owner,
            cacheKey,
            PublicProfileSnapshotCodec.encodeSummaries(ordered, hasMore: end < unique.length),
          ).catchError((Object _) {}),
        );
      }
      return Result.success((items: ordered, hasMore: end < unique.length));
    } catch (error) {
      if (_snapshotOwner == owner) {
        try {
          final start = page * PublicProfileRepository.summariesPageSize;
          final end = math.min(start + PublicProfileRepository.summariesPageSize, unique.length);
          final pageIdentity = sha256.convert(utf8.encode(unique.sublist(start, end).join(','))).toString();
          final cacheKey = 'v3::$owner::summaries:$page:$pageIdentity';
          final cached = await _readSnapshot(owner, cacheKey);
          if (cached != null && _snapshotOwner == owner) {
            final List<UserSummaryEntity> items = PublicProfileSnapshotCodec.decodeSummaries(cached);
            return Result.success((items: items, hasMore: cached['hasMore'] as bool? ?? false));
          }
        } catch (_) {}
      }
      return Result.error(ServerFailure('Unable to fetch user summaries page: $error'));
    }
  }

  String get _snapshotOwner => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '__guest';

  @override
  Future<Result<List<UserSummaryEntity>>> searchUsersByUsername({
    required String query,
    required List<String> scopeUserIds,
  }) async {
    final String q = query.trim();
    if (q.isEmpty || scopeUserIds.isEmpty) {
      return Result.success(const <UserSummaryEntity>[]);
    }
    final String lowerQuery = q.toLowerCase();

    try {
      final blocked = await _userBlockRepository.loadBlockedCreators();
      if (blocked is UnknownBlockedCreators) {
        return Result.error(const ServerFailure('Unable to load blocked creators.'));
      }
      final List<String> ids = _uniqueUserIds(scopeUserIds).where((id) => !blocked.blocks(id)).toList();
      if (ids.isEmpty) return Result.success(const <UserSummaryEntity>[]);

      final String owner = _snapshotOwner;
      final int session = CoinsService.instance.economySession;
      final List<String> sortedIds = <String>[...ids]..sort();
      final String cacheKey = '$owner::$session::${sortedIds.join(',')}';
      final List<UserSummaryEntity>? cachedSummaries = _getRelationSearchCache(cacheKey);
      if (cachedSummaries != null) {
        return Result.success(
          cachedSummaries
              .where((user) => !blocked.blocks(user.id) && user.username.toLowerCase().startsWith(lowerQuery))
              .take(_searchLimit)
              .toList(growable: false),
        );
      }

      final followingFuture = _followingIds(ids);
      followingFuture.ignore();
      final List<List<_UserRow>> results = await Future.wait(<Future<List<_UserRow>>>[
        for (int i = 0; i < ids.length; i += _searchChunkSize)
          _firestoreClient.query<_UserRow>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.profiles,
              sourceTag: 'public_profile.search_by_username',
              filters: <FirestoreFilter>[
                FirestoreFilter(
                  field: firestoreDocumentIdField,
                  op: FirestoreFilterOp.whereIn,
                  value: ids.sublist(i, math.min(i + _searchChunkSize, ids.length)),
                ),
              ],
            ),
            (data, docId) => _UserRow(docId: docId, doc: PublicUserDocDto.fromJson(data)),
          ),
      ]);
      final Set<String> followingSet = await followingFuture;
      final Map<String, _UserRow> byId = <String, _UserRow>{
        for (final row in results.expand((rows) => rows)) row.docId: row,
      };
      final List<UserSummaryEntity> sortedSummaries =
          (byId.values.toList()..sort((a, b) => a.doc.username.toLowerCase().compareTo(b.doc.username.toLowerCase())))
              .map((row) => _toSummary(row, followingSet))
              .toList(growable: false);
      if (_snapshotOwner == owner && CoinsService.instance.economySession == session) {
        _putRelationSearchCache(cacheKey, sortedSummaries);
      }
      return Result.success(
        sortedSummaries
            .where((user) => user.username.toLowerCase().startsWith(lowerQuery))
            .take(_searchLimit)
            .toList(growable: false),
      );
    } catch (error) {
      return Result.error(ServerFailure('Unable to search users: $error'));
    }
  }
}

class _CachedProfile {
  const _CachedProfile({required this.profile, required this.isFollowed, required this.expiresAt});

  final PublicProfileEntity profile;
  final bool? isFollowed;
  final DateTime expiresAt;
}

class _CachedUid {
  const _CachedUid({required this.uid, required this.expiresAt});

  final String uid;
  final DateTime expiresAt;
}

class _CachedWalls {
  const _CachedWalls({required this.items, required this.hasMore, required this.expiresAt});

  final List<PublicProfileWallEntity> items;
  final bool hasMore;
  final DateTime expiresAt;
}

class _CachedRelationScope {
  const _CachedRelationScope({required this.summaries, required this.expiresAt});

  final List<UserSummaryEntity> summaries;
  final DateTime expiresAt;
}

class _CachedRelationPage {
  const _CachedRelationPage({required this.page, required this.blockedUids, required this.expiresAt});

  final RelationPage page;
  final Set<String> blockedUids;
  final DateTime expiresAt;
}

class _UserRow {
  const _UserRow({required this.docId, required this.doc});

  final String docId;
  final PublicUserDocDto doc;
}

class _WallRow {
  const _WallRow({required this.docId, required this.doc});

  final String docId;
  final WallDocDto doc;
}
