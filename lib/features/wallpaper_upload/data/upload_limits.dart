import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';

/// How often one rejected wall may be sent again. Mirrors submitWallResubmission in functions/src/wallResubmissions.ts.
const int maxResubmissions = 3;

/// The upload limits as the server counts them. The server still checks each one when the upload is sent.
class UploadLimits {
  const UploadLimits({
    required this.uid,
    required this.readAt,
    this.weeklyUsed = 0,
    this.resubmissionsUsed,
    this.canSell,
  });

  /// Session TTL for cached `getUploadLimits` responses.
  static const Duration cacheTtl = Duration(minutes: 10);

  final String uid;
  final DateTime readAt;
  final int weeklyUsed;

  /// Null when it was not asked for, or the wall is not this account's.
  final int? resubmissionsUsed;

  /// Null when it was not asked for.
  final bool? canSell;

  /// The weekly count while it still applies: null for another account, and after the server starts a new week. The
  /// server week starts on Monday, UTC.
  int? weeklyUsedBy(String account, {DateTime? now}) =>
      account == uid && _serverWeek(now ?? DateTime.now()) == _serverWeek(readAt) ? weeklyUsed : null;

  static DateTime _serverWeek(DateTime time) {
    final DateTime utc = time.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day - (utc.weekday - DateTime.monday));
  }

  static Future<Object?> Function(Map<String, Object?> input)? _callForTesting;
  static DateTime Function() _clock = DateTime.now;
  static final Map<String, UploadLimits> _cache = <String, UploadLimits>{};
  static final Map<String, Future<UploadLimits?>> _inFlight = <String, Future<UploadLimits?>>{};

  /// Goes up on each [invalidate], so an answer that was asked for before it is not cached after it.
  static int _generation = 0;

  @visibleForTesting
  static Future<Object?> Function(Map<String, Object?> input)? get callForTesting => _callForTesting;

  @visibleForTesting
  static set callForTesting(Future<Object?> Function(Map<String, Object?> input)? fn) {
    _callForTesting = fn;
    clearCache();
  }

  @visibleForTesting
  static set clockForTesting(DateTime Function()? clock) => _clock = clock ?? DateTime.now;

  static void clearCache() {
    _cache.clear();
    _inFlight.clear();
  }

  /// Drops cached upload limits after a mutation (such as submitting or withdrawing a wall) so the next read re-fetches.
  static void invalidate({String? uid}) {
    _generation++;
    if (uid == null || uid.isEmpty) {
      clearCache();
      return;
    }
    final String prefix = '$uid\x00';
    _cache.removeWhere((String key, UploadLimits _) => key.startsWith(prefix));
    _inFlight.removeWhere((String key, Future<UploadLimits?> _) => key.startsWith(prefix));
  }

  static String _cacheKey(String uid, String? rejectedDocId, bool seller) =>
      '$uid\x00${rejectedDocId ?? ''}\x00${seller ? 1 : 0}';

  static UploadLimits? _freshCached(String uid, String? rejectedDocId, bool seller, DateTime now) {
    final String exactKey = _cacheKey(uid, rejectedDocId, seller);
    UploadLimits? candidate = _cache[exactKey];
    // A cached response that includes `canSell` (seller: true) also satisfies a plain weekly-limit read.
    if (candidate == null && !seller && rejectedDocId == null) {
      candidate = _cache[_cacheKey(uid, null, true)];
    }
    if (candidate == null) return null;
    if (now.difference(candidate.readAt) > cacheTtl || _serverWeek(now) != _serverWeek(candidate.readAt)) {
      _cache.remove(exactKey);
      return null;
    }
    return candidate;
  }

  /// Null when the limits are unknown: signed out, offline, or a server without this callable. Callers then show the
  /// written rule and let the server decide, as before.
  static Future<UploadLimits?> load({String? rejectedDocId, bool seller = false, bool forceRefresh = false}) {
    final String uid = app_state.prismUser.id;
    if (!app_state.prismUser.loggedIn || uid.isEmpty) return Future<UploadLimits?>.value();

    final DateTime now = _clock();
    if (!forceRefresh) {
      final UploadLimits? cached = _freshCached(uid, rejectedDocId, seller, now);
      if (cached != null) return Future<UploadLimits?>.value(cached);
    }

    final String key = _cacheKey(uid, rejectedDocId, seller);
    final Future<UploadLimits?>? existing = _inFlight[key];
    if (existing != null) return existing;

    late final Future<UploadLimits?> request;
    request = _fetchRemote(uid: uid, rejectedDocId: rejectedDocId, seller: seller, cacheKey: key).whenComplete(() {
      if (identical(_inFlight[key], request)) {
        _inFlight.remove(key);
      }
    });
    _inFlight[key] = request;
    return request;
  }

  static Future<UploadLimits?> _fetchRemote({
    required String uid,
    required String? rejectedDocId,
    required bool seller,
    required String cacheKey,
  }) async {
    final Map<String, Object?> input = <String, Object?>{
      if (rejectedDocId != null) 'rejectedDocId': rejectedDocId,
      if (seller) 'seller': true,
    };
    final DateTime readAt = _clock();
    final int generation = _generation;
    final Future<Object?> Function(Map<String, Object?> input)? testCaller = _callForTesting;
    try {
      final Object? reply =
          await (testCaller?.call(input) ??
                  appFunctions.httpsCallable('getUploadLimits').call<Object?>(input).then((result) => result.data))
              .timeout(const Duration(seconds: 10));
      if (reply is! Map || app_state.prismUser.id != uid || !app_state.prismUser.loggedIn) return null;
      final Object? weekly = reply['weeklyUsed'];
      final Object? resubmissions = reply['resubmissionsUsed'];
      final Object? canSell = reply['canSell'];
      final UploadLimits limits = UploadLimits(
        uid: uid,
        readAt: readAt,
        weeklyUsed: weekly is num ? weekly.toInt() : 0,
        resubmissionsUsed: resubmissions is num ? resubmissions.toInt() : null,
        canSell: canSell is bool ? canSell : null,
      );
      if (generation == _generation && identical(_callForTesting, testCaller)) {
        _cache[cacheKey] = limits;
      }
      return limits;
    } catch (error) {
      logger.w('Upload limits are unavailable: $error', tag: 'Upload');
      return null;
    }
  }
}
