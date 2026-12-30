import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/core/wallpaper/prism_preview.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/prism_feed/data/dtos/prism_wall_doc_dto.dart';
import 'package:Prism/features/prism_feed/data/mappers/prism_wall_doc_mapper.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_of_the_day/data/wotd_entity_mapper.dart';
import 'package:Prism/features/wall_of_the_day/data/wotd_firestore_pointer.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wotd_past_pick.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: WallOfTheDayRepository)
class WallOfTheDayRepositoryImpl implements WallOfTheDayRepository {
  WallOfTheDayRepositoryImpl(
    this._firestoreClient,
    this._prismWallpaperRepository,
    this._userBlockRepository, {
    FeedCacheLocalDataSource? feedCacheLocal,
  }) : _feedCacheLocal = feedCacheLocal ?? FeedCacheLocalDataSource();

  final FirestoreClient _firestoreClient;
  final PrismWallpaperRepository _prismWallpaperRepository;
  final UserBlockRepository _userBlockRepository;
  final FeedCacheLocalDataSource _feedCacheLocal;

  static const String _pastPicksCollection = 'past_picks';
  static const int _whereInLimit = 30;

  _CachedPick? _cached;

  static bool _isSameCalendarDayUtc(DateTime a, DateTime b) {
    final au = a.toUtc();
    final bu = b.toUtc();
    return au.year == bu.year && au.month == bu.month && au.day == bu.day;
  }

  @override
  Future<Result<WallOfTheDayEntity?>> fetchToday({bool forceRefresh = false}) async {
    final DateTime todayUtc = DateTime.now().toUtc();
    final Future<BlockedCreators> blockedFuture = _userBlockRepository.loadBlockedCreators();
    if (!forceRefresh) {
      final _CachedPick? mem = _cached;
      if (mem != null && _isSameCalendarDayUtc(mem.featuredDayUtc, todayUtc)) {
        final BlockedCreators blocked = await blockedFuture;
        if (blocked is! KnownBlockedCreators) return Result.success(null);
        if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
        return Result.success(_visibleForCaller(mem.entity, mem.authorUid, blocked));
      }
      final _CachedPick? disk = await _readCachedTodayEntry(todayUtc);
      if (disk != null) {
        final BlockedCreators blocked = await blockedFuture;
        if (blocked is! KnownBlockedCreators) return Result.success(null);
        if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
        _cached = disk;
        return Result.success(_visibleForCaller(disk.entity, disk.authorUid, blocked));
      }
    }
    final Future<({WallOfTheDayFirestorePointer? pointer, Object? error})> pointerFuture = _readTodayPointer(
      todayUtc: todayUtc,
      forceRefresh: forceRefresh,
    );
    final BlockedCreators blocked = await blockedFuture;
    if (blocked is! KnownBlockedCreators) {
      unawaited(pointerFuture);
      return Result.success(null);
    }
    try {
      final ({WallOfTheDayFirestorePointer? pointer, Object? error}) pointerOutcome = await pointerFuture;
      if (pointerOutcome.error != null) throw pointerOutcome.error!;
      final WallOfTheDayFirestorePointer? pointer = pointerOutcome.pointer;

      if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
      if (pointer == null || pointer.wallDocumentId.isEmpty || pointer.featuredAt == null) {
        await _invalidateToday();
        return Result.success(null);
      }

      final DateTime featuredUtc = pointer.featuredAt!.toUtc();
      final cached = _cached;
      if (cached != null &&
          cached.wallDocumentId == pointer.wallDocumentId &&
          _isSameCalendarDayUtc(cached.featuredDayUtc, featuredUtc)) {
        // Re-check against the caller's blocked creators on every call (not just on
        // fetch) so a since-blocked creator's pick disappears instantly, without
        // waiting for the day-scoped cache to expire.
        return Result.success(_visibleForCaller(cached.entity, cached.authorUid, blocked));
      }

      final wallResult = await _prismWallpaperRepository.fetchByDocumentId(pointer.wallDocumentId);
      if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
      return await wallResult.fold<Future<Result<WallOfTheDayEntity?>>>(
        onSuccess: (wallpaper) async {
          if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
          if (wallpaper == null || !hasPrismPreview(wallpaper) || wallpaper.review != true) {
            await _invalidateToday();
            return Result.success(null);
          }
          final WallOfTheDayEntity entity = wallOfTheDayEntityFromPrismWallpaper(
            wallpaper,
            wallDocumentId: pointer.wallDocumentId,
            featuredAt: featuredUtc,
          );
          _cached = _CachedPick(
            entity: entity,
            wallDocumentId: pointer.wallDocumentId,
            featuredDayUtc: featuredUtc,
            authorUid: wallpaper.core.authorUid,
          );
          unawaited(_rememberToday(featuredUtc, pointer.wallDocumentId, wallpaper));
          if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
          return Result.success(_visibleForCaller(entity, wallpaper.core.authorUid, blocked));
        },
        onFailure: (failure) async {
          if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
          if (_isTransientFailure(failure)) {
            final WallOfTheDayEntity? local = await _readCachedToday(
              featuredUtc,
              blocked,
              wallDocumentId: pointer.wallDocumentId,
            );
            if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
            if (local != null) return Result.success(local);
          } else {
            await _invalidateToday();
          }
          return Result.error(failure);
        },
      );
    } catch (e) {
      if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
      final bool transient = _isTransientError(e);
      final WallOfTheDayEntity? local = transient ? await _readCachedToday(DateTime.now().toUtc(), blocked) : null;
      if (_userBlockRepository.blockedCreators != blocked) return Result.success(null);
      if (!transient) await _invalidateToday();
      return local == null
          ? Result.error(ServerFailure("Could not load today's wallpaper: $e", code: mapFirestoreError(e).code))
          : Result.success(local);
    }
  }

  Future<({WallOfTheDayFirestorePointer? pointer, Object? error})> _readTodayPointer({
    required DateTime todayUtc,
    required bool forceRefresh,
  }) async {
    WallOfTheDayFirestorePointer? cachedPointer;
    if (!forceRefresh) {
      try {
        cachedPointer = await _firestoreClient.getById<WallOfTheDayFirestorePointer>(
          FirebaseCollections.wallOfTheDay,
          'current',
          (data, _) => WallOfTheDayFirestorePointer.fromMap(data),
          sourceTag: 'wotd.fetchToday.pointer',
          preferCacheFirst: true,
          cacheWindow: const Duration(minutes: 15),
        );
        if (cachedPointer != null &&
            cachedPointer.wallDocumentId.isNotEmpty &&
            cachedPointer.featuredAt != null &&
            _isSameCalendarDayUtc(cachedPointer.featuredAt!, todayUtc)) {
          return (pointer: cachedPointer, error: null);
        }
      } catch (_) {
        // Cache read failed; fall through to network fetch below.
      }
    }
    try {
      final WallOfTheDayFirestorePointer? fresh = await _firestoreClient.getById<WallOfTheDayFirestorePointer>(
        FirebaseCollections.wallOfTheDay,
        'current',
        (data, _) => WallOfTheDayFirestorePointer.fromMap(data),
        sourceTag: 'wotd.fetchToday.pointer',
      );
      return (pointer: fresh, error: null);
    } catch (error) {
      if (cachedPointer != null && _isTransientError(error)) {
        return (pointer: cachedPointer, error: null);
      }
      return (pointer: null, error: error);
    }
  }

  @override
  Future<WallOfTheDayEntity?> readCachedToday() => _readCachedToday(DateTime.now().toUtc(), null);

  @override
  Future<List<WotdPastPick>?> readCachedRecent() async {
    final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
    if (blocked is! KnownBlockedCreators) return null;
    final List<WotdPastPick>? cached = await _readArchive();
    if (cached == null || _userBlockRepository.blockedCreators != blocked) return null;
    return _visiblePicks(cached);
  }

  static const Duration _recentQueryTimeout = Duration(seconds: 6);

  @override
  Future<Result<List<WotdPastPick>>> fetchRecent({int limit = 30, bool forceRefresh = false}) async {
    bool blockSnapshotReady = false;
    try {
      final BlockedCreators blocked = await _userBlockRepository.loadBlockedCreators();
      if (blocked is! KnownBlockedCreators) return Result.success(const <WotdPastPick>[]);
      blockSnapshotReady = true;
      if (!forceRefresh) {
        final cachedArchive = await _readArchiveWithFreshness();
        if (_userBlockRepository.blockedCreators != blocked) return Result.success(const <WotdPastPick>[]);
        if (cachedArchive != null && cachedArchive.isFresh && limit > 0) {
          // A smaller limit can reuse the prefix only if no queried rows were skipped.
          final int? queryLimit = cachedArchive.queryLimit;
          if (queryLimit == limit || (queryLimit != null && queryLimit > limit && cachedArchive.canReusePrefix)) {
            return Result.success(_visiblePicks(cachedArchive.picks.take(limit)));
          }
        }
      }
      final List<({String docId, Map<String, dynamic> data})> rows = await _firestoreClient
          .query<({String docId, Map<String, dynamic> data})>(
            FirestoreQuerySpec(
              collection: _pastPicksCollection,
              sourceTag: 'wotd.past_picks',
              orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'date', descending: true)],
              limit: limit,
              // The answer is saved as the archive for 24 hours, so an incomplete SDK disk cache must not give it.
              cachePolicy: FirestoreCachePolicy.serverOnly,
            ),
            (data, docId) => (docId: docId, data: data),
          )
          .timeout(_recentQueryTimeout);
      if (_userBlockRepository.blockedCreators != blocked) return Result.success(const <WotdPastPick>[]);
      final List<Result<WotdPastPick?>> resolved = await _resolvePicks(rows);
      if (_userBlockRepository.blockedCreators != blocked) return Result.success(const <WotdPastPick>[]);
      final Failure? firstFailure = resolved.map((result) => result.failure).nonNulls.firstOrNull;
      if (firstFailure != null) {
        final List<Failure> failures = resolved.map((result) => result.failure).nonNulls.toList(growable: false);
        final List<WotdPastPick>? cached = await _readArchive();
        final List<WotdPastPick>? reconciled = cached == null ? null : _reconcileArchiveRows(rows, resolved, cached);
        if (reconciled != null && _userBlockRepository.blockedCreators == blocked) {
          // Some walls did not load, so the next open asks again.
          await _writeArchive(reconciled, ttlHours: 0);
        }
        if (failures.every(_isTransientFailure)) {
          if (reconciled != null) {
            if (reconciled.isNotEmpty || resolved.any((result) => result.isSuccess && result.data != null)) {
              return Result.success(_visiblePicks(reconciled));
            }
          }
        } else if (reconciled != null &&
            reconciled.isNotEmpty &&
            !resolved.any((result) => result.isSuccess && result.data != null)) {
          return Result.success(_visiblePicks(reconciled));
        }
        if (resolved.every((result) => result.isFailure || result.data == null) &&
            resolved.any((result) => result.isFailure)) {
          return Result.error(firstFailure);
        }
      }
      final List<WotdPastPick> picks = resolved.map((result) => result.data).nonNulls.toList(growable: false);
      if (firstFailure == null && _userBlockRepository.blockedCreators == blocked) {
        await _writeArchive(picks, queryLimit: limit, canReusePrefix: picks.length == rows.length);
      }
      return Result.success(_visiblePicks(picks));
    } catch (error, stackTrace) {
      logger.e('[WallOfTheDayRepository] fetchRecent failed', error: error, stackTrace: stackTrace);
      final List<WotdPastPick>? cached = blockSnapshotReady && _isTransientError(error) ? await _readArchive() : null;
      if (cached != null && limit > 0) return Result.success(_visiblePicks(cached.take(limit)));
      return Result.error(const ServerFailure("Couldn't load past picks. Check your connection and try again."));
    }
  }

  bool _isTransientFailure(Failure failure) =>
      failure is NetworkFailure ||
      const <String>{'unavailable', 'deadline-exceeded', 'network-request-failed', 'no-app'}.contains(failure.code);

  List<WotdPastPick> _visiblePicks(Iterable<WotdPastPick> picks) {
    final BlockedCreators blocked = _userBlockRepository.blockedCreators;
    return picks
        .where((pick) => !BlockedCreatorsFilter.hidesCreatorUid(pick.wallpaper.core.authorUid, blocked))
        .toList(growable: false);
  }

  bool _isTransientError(Object error) =>
      error is TimeoutException ||
      const <String>{
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
        'no-app',
      }.contains(mapFirestoreError(error).code);

  Future<void> _rememberToday(DateTime featuredUtc, String documentId, PrismWallpaper wallpaper) async {
    try {
      await _feedCacheLocal.write(
        source: 'wotd',
        scope: 'today',
        ttlHours: 24,
        payload: <String, Object?>{
          'featuredAtUtc': featuredUtc.toIso8601String(),
          'documentId': documentId,
          'item': encodeFeedItem(PrismFeedItem(id: wallpaper.id, wallpaper: wallpaper)),
        },
      );
    } catch (error) {
      logger.w('[WallOfTheDayRepository] today snapshot write failed: $error');
    }
  }

  Future<void> _invalidateToday() async {
    _cached = null;
    try {
      await _feedCacheLocal.write(source: 'wotd', scope: 'today', ttlHours: 24, payload: <String, Object?>{});
    } catch (error) {
      logger.w('[WallOfTheDayRepository] today snapshot invalidation failed: $error');
    }
  }

  Future<_CachedPick?> _readCachedTodayEntry(DateTime todayUtc, {String? wallDocumentId}) async {
    try {
      final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: 'wotd', scope: 'today');
      final Map<String, dynamic> payload = toJsonMap(snapshot?.payload);
      final DateTime? featuredAt = DateTime.tryParse(payload['featuredAtUtc']?.toString() ?? '')?.toUtc();
      if (featuredAt == null || !_isSameCalendarDayUtc(featuredAt, todayUtc)) return null;
      if (wallDocumentId != null && payload['documentId'] != wallDocumentId) return null;
      final FeedItemEntity? item = decodeFeedItem(toJsonMap(payload['item']));
      if (item is! PrismFeedItem || !hasPrismPreview(item.wallpaper) || item.wallpaper.review != true) return null;
      final String documentId = payload['documentId']?.toString() ?? '';
      if (documentId.isEmpty) return null;
      final WallOfTheDayEntity entity = wallOfTheDayEntityFromPrismWallpaper(
        item.wallpaper,
        wallDocumentId: documentId,
        featuredAt: featuredAt,
      );
      return _CachedPick(
        entity: entity,
        wallDocumentId: documentId,
        featuredDayUtc: featuredAt,
        authorUid: item.wallpaper.core.authorUid,
      );
    } catch (error) {
      logger.w('[WallOfTheDayRepository] today snapshot read failed: $error');
      return null;
    }
  }

  Future<WallOfTheDayEntity?> _readCachedToday(
    DateTime todayUtc,
    BlockedCreators? blocked, {
    String? wallDocumentId,
  }) async {
    final _CachedPick? entry = await _readCachedTodayEntry(todayUtc, wallDocumentId: wallDocumentId);
    if (entry == null) return null;
    return _visibleForCaller(
      entry.entity,
      entry.authorUid,
      blocked ?? await _userBlockRepository.loadBlockedCreators(),
    );
  }

  List<WotdPastPick> _reconcileArchiveRows(
    List<({String docId, Map<String, dynamic> data})> rows,
    List<Result<WotdPastPick?>> resolved,
    List<WotdPastPick> cached,
  ) {
    final Map<String, WotdPastPick> cachedByDocumentId = <String, WotdPastPick>{
      for (final WotdPastPick pick in cached)
        if (pick.wallpaper.firestoreDocumentId != null) pick.wallpaper.firestoreDocumentId!: pick,
    };
    final List<WotdPastPick> available = <WotdPastPick>[];
    for (int index = 0; index < rows.length; index++) {
      final Result<WotdPastPick?> result = resolved[index];
      if (result.isSuccess && result.data != null) {
        available.add(result.data!);
      } else if (result.isFailure && _isTransientFailure(result.failure!)) {
        final String documentId = rows[index].data['wallId']?.toString() ?? '';
        final WotdPastPick? archived = cachedByDocumentId[documentId];
        if (archived != null) available.add(archived);
      }
    }
    return available;
  }

  // Reserve room for the longest timestamp and query-coverage fields in the snapshot envelope.
  static final int _archiveEnvelopeBytes = utf8
      .encode(
        jsonEncode(<String, Object?>{
          'cachedAtUtc': '9999-12-31T23:59:59.999999Z',
          'ttlHours': 24,
          'payload': <String, Object?>{
            'picks': const <Object?>[],
            'queryLimit': '00000000000000000000',
            'canReusePrefix': false,
          },
        }),
      )
      .length;

  /// Encodes up to 100 archive picks in a single O(N) pass, keeping each pick whose UTF-8 JSON representation fits
  /// within [maxBytes] (including envelope overhead and JSON comma separators).
  @visibleForTesting
  static List<Map<String, Object?>> selectArchiveEntriesWithinBudget(
    List<WotdPastPick> picks, {
    int maxBytes = FeedCacheLocalDataSource.maxSnapshotBytes,
  }) {
    final List<Map<String, Object?>> cachedPicks = <Map<String, Object?>>[];
    int usedBytes = _archiveEnvelopeBytes;
    for (final WotdPastPick pick in picks.take(100)) {
      final Map<String, Object?> entry = <String, Object?>{
        'dateUtc': pick.date.toUtc().toIso8601String(),
        'item': encodeFeedItem(PrismFeedItem(id: pick.wallpaper.id, wallpaper: pick.wallpaper)),
      };
      final int entryBytes = utf8.encode(jsonEncode(entry)).length;
      final int separatorBytes = cachedPicks.isEmpty ? 0 : 1;
      if (usedBytes + separatorBytes + entryBytes <= maxBytes) {
        cachedPicks.add(entry);
        usedBytes += separatorBytes + entryBytes;
      }
    }
    return cachedPicks;
  }

  Future<void> _writeArchive(
    List<WotdPastPick> picks, {
    int ttlHours = 24,
    int? queryLimit,
    bool canReusePrefix = false,
  }) async {
    try {
      final List<Map<String, Object?>> cachedPicks = selectArchiveEntriesWithinBudget(picks);
      await _feedCacheLocal.write(
        source: 'wotd',
        scope: 'archive',
        ttlHours: ttlHours,
        payload: <String, Object?>{
          'picks': cachedPicks,
          if (queryLimit != null && cachedPicks.length == picks.length) ...<String, Object?>{
            'queryLimit': queryLimit,
            'canReusePrefix': canReusePrefix,
          },
        },
      );
    } catch (error) {
      logger.w('[WallOfTheDayRepository] archive snapshot write failed: $error');
    }
  }

  Future<List<WotdPastPick>?> _readArchive() async => (await _readArchiveWithFreshness())?.picks;

  Future<({List<WotdPastPick> picks, bool isFresh, int? queryLimit, bool canReusePrefix})?>
  _readArchiveWithFreshness() async {
    try {
      final FeedSnapshot? snapshot = await _feedCacheLocal.read(source: 'wotd', scope: 'archive');
      if (snapshot == null) return null;
      final Map<String, Object?> payload = toJsonMap(snapshot.payload);
      final Object? rawPicks = payload['picks'];
      final Object? queryLimit = payload['queryLimit'];
      if (rawPicks is! List) return null;
      final List<WotdPastPick> picks = rawPicks
          .map((raw) {
            final Map<String, dynamic> entry = toJsonMap(raw);
            final DateTime? date = DateTime.tryParse(entry['dateUtc']?.toString() ?? '');
            final FeedItemEntity? item = decodeFeedItem(toJsonMap(entry['item']));
            if (date == null || item is! PrismFeedItem || item.wallpaper.review == false) return null;
            return WotdPastPick(date: date, wallpaper: item.wallpaper);
          })
          .nonNulls
          .toList(growable: false);
      return (
        picks: picks,
        isFresh: !snapshot.isStale,
        queryLimit: picks.length == rawPicks.length && queryLimit is int ? queryLimit : null,
        canReusePrefix: payload['canReusePrefix'] == true,
      );
    } catch (error) {
      logger.w('[WallOfTheDayRepository] archive snapshot read failed: $error');
      return null;
    }
  }

  /// Resolves past picks in batches of up to 30 using a single `whereIn` query on `FieldPath.documentId`.
  /// Null data means the wall is gone, hidden, not reviewed, or its pointer is malformed.
  Future<List<Result<WotdPastPick?>>> _resolvePicks(List<({String docId, Map<String, dynamic> data})> rows) async {
    final List<({String wallDocumentId, DateTime date})?> parsed = rows
        .map((row) {
          final String wallDocumentId = row.data['wallId']?.toString() ?? '';
          final DateTime? date = parseDateTime(row.data['date']) ?? DateTime.tryParse(row.docId);
          if (wallDocumentId.isEmpty || date == null) return null;
          return (wallDocumentId: wallDocumentId, date: date);
        })
        .toList(growable: false);
    final List<String> uniqueDocIds = parsed.nonNulls
        .map((entry) => entry.wallDocumentId)
        .toSet()
        .toList(growable: false);
    if (uniqueDocIds.isEmpty) {
      return List<Result<WotdPastPick?>>.filled(rows.length, Result.success(null));
    }

    final Map<String, PrismWallpaper> wallsByDocId = <String, PrismWallpaper>{};
    final Map<String, Failure> failuresByDocId = <String, Failure>{};
    await Future.wait(
      uniqueDocIds.slices(_whereInLimit).map((batch) async {
        try {
          final List<PrismWallpaper> walls = await _firestoreClient.query<PrismWallpaper>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.walls,
              sourceTag: 'wotd.past_picks.walls',
              filters: <FirestoreFilter>[
                const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: true),
                FirestoreFilter(field: firestoreDocumentIdField, op: FirestoreFilterOp.whereIn, value: batch),
              ],
              limit: batch.length,
              // A wall that is not in the answer leaves the archive, so an incomplete SDK disk cache must not give it.
              cachePolicy: FirestoreCachePolicy.serverOnly,
            ),
            (data, docId) => PrismWallDocDto.fromJson(data).toDomain(docId: docId),
          );
          for (final PrismWallpaper wall in walls) {
            final String? docId = wall.firestoreDocumentId;
            if (docId != null && wall.review == true && hasPrismPreview(wall)) {
              wallsByDocId[docId] = wall;
            }
          }
        } catch (error) {
          final FirestoreError mapped = mapFirestoreError(error);
          final Failure failure = _isTransientError(error)
              ? NetworkFailure(mapped.message, code: mapped.code)
              : ServerFailure(mapped.message, code: mapped.code);
          for (final String docId in batch) {
            failuresByDocId[docId] = failure;
          }
        }
      }),
    );

    return parsed
        .map<Result<WotdPastPick?>>((entry) {
          if (entry == null) return Result.success(null);
          final Failure? failure = failuresByDocId[entry.wallDocumentId];
          if (failure != null) return Result.error(failure);
          final PrismWallpaper? wallpaper = wallsByDocId[entry.wallDocumentId];
          if (wallpaper == null) return Result.success(null);
          return Result.success(WotdPastPick(date: entry.date, wallpaper: wallpaper));
        })
        .toList(growable: false);
  }

  /// Hides the pick if its creator is on the caller's blocked list.
  WallOfTheDayEntity? _visibleForCaller(WallOfTheDayEntity? entity, String? authorUid, BlockedCreators blocked) {
    if (entity == null) {
      return null;
    }
    return BlockedCreatorsFilter.hidesCreatorUid(authorUid, blocked) ? null : entity;
  }
}

class _CachedPick {
  const _CachedPick({
    required this.entity,
    required this.wallDocumentId,
    required this.featuredDayUtc,
    required this.authorUid,
  });

  final WallOfTheDayEntity entity;
  final String wallDocumentId;
  final DateTime featuredDayUtc;
  final String? authorUid;
}
