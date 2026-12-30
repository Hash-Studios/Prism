import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_sentinels.dart';
import 'package:Prism/core/firestore/firestore_server_read.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/features/followed_topics/domain/entities/followed_topic.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/notifications/notification_retention.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

enum TopicFollowResult { done, limit, failed }

/// The one owner of the signed-in user's followed topics.
///
/// The list lives in `usersv2/{uid}/private/session.followedTopics`, so every device of the account shares it. Writes
/// use array union and remove, so two devices never overwrite each other. `followedTopicsOffset` is the UTC offset
/// the daily push job queries; it exists only while the list is not empty. A guest follows nothing.
@lazySingleton
class FollowedTopicsStore extends ChangeNotifier {
  FollowedTopicsStore(
    this._settings,
    this._firestore, {
    @ignoreParam DateTime Function()? clock,
    @ignoreParam Duration? refreshCooldown,
  }) : _clock = clock ?? DateTime.now,
       _refreshCooldown = refreshCooldown ?? _defaultRefreshCooldown;

  static const String topicsField = 'followedTopics';
  static const String offsetField = 'followedTopicsOffset';
  static const String _seenPrefix = 'followed_topics.seen.';
  static const String _cacheTopicsPrefix = 'followed_topics.cache.topics.';
  static const String _cacheNewsPrefix = 'followed_topics.cache.news.';
  static const String _cacheSyncedAtPrefix = 'followed_topics.cache.synced_at.';
  static const Duration _defaultRefreshCooldown = Duration(minutes: 30);

  final SettingsLocalDataSource _settings;
  final FirestoreClient _firestore;
  final DateTime Function() _clock;
  final Duration _refreshCooldown;

  List<FollowedTopic> _topics = const <FollowedTopic>[];
  Map<String, int> _latestMs = const <String, int>{};
  String? _loadedFor;
  final Map<String, Future<void>> _loading = <String, Future<void>>{};
  final Map<String, int> _seenGenerations = <String, int>{};
  final Map<String, Future<void>> _mutationTails = <String, Future<void>>{};
  final Map<String, int> _seenCache = <String, int>{};
  final Map<String, int> _lastSyncedAtMs = <String, int>{};
  final Map<String, Map<FollowedTopic, int>> _intentIdByUser = <String, Map<FollowedTopic, int>>{};
  final Map<String, Map<FollowedTopic, bool>> _confirmedByUser = <String, Map<FollowedTopic, bool>>{};

  /// One entry per queued or running [refresh], because two can wait for the same user.
  final Set<({String uid, Object token})> _refreshes = <({String uid, Object token})>{};
  int _nextIntentId = 0;

  /// While a read is waiting or running, a change must queue behind it, or the answer would replace that change.
  bool _isReading(String uid) => _loading.containsKey(uid) || _refreshes.any((refresh) => refresh.uid == uid);

  /// Followed topics in follow order. Empty for a guest.
  List<FollowedTopic> get topics =>
      app_state.prismUser.loggedIn && _loadedFor == app_state.prismUser.id ? _topics : const <FollowedTopic>[];

  bool isFollowed(FollowedTopic topic) => topics.contains(topic);

  /// A Prism wall landed in [topic] after the user last opened its page on this device.
  bool hasNew(FollowedTopic topic) =>
      app_state.prismUser.loggedIn &&
      _loadedFor == app_state.prismUser.id &&
      (_latestMs[topic.key] ?? 0) > _seenMs(topic);

  String _sessionPath(String uid) => '${FirebaseCollections.usersV2}/$uid/private';

  static int get _deviceOffset => roundedTimezoneOffsetMinutes(DateTime.now().timeZoneOffset);

  /// Reads the account list once per signed-in user. Hydrates immediately from local disk cache so startup and offline
  /// opens paint instantaneously, and skips Firestore reads while the local cache is within the refresh cooldown.
  Future<void> ensureLoaded() => _ensureLoaded(inQueue: false);

  /// [inQueue] is true inside the mutation queue, where waiting for the queue again would never end.
  Future<void> _ensureLoaded({required bool inQueue}) {
    if (!app_state.prismUser.loggedIn) return Future<void>.value();
    final String uid = app_state.prismUser.id;
    if (_loadedFor == uid) return Future<void>.value();
    final bool hydrated = _hydrateFromLocalCache(uid);
    if (hydrated && _isWithinCooldown(uid)) {
      return Future<void>.value();
    }
    // The buttons already work on the hydrated list, so this read must wait its turn like [refresh].
    if (hydrated && !inQueue) return refresh(force: true);
    return _startLoad(uid);
  }

  /// Reads the account list and the topic news again, for example when the app comes back to the front. It waits
  /// for a follow or unfollow in flight, so it never replaces that change with an older copy. Skips redundant reads
  /// while within the refresh cooldown unless [force] is true.
  Future<void> refresh({bool force = false}) {
    if (!app_state.prismUser.loggedIn) return Future<void>.value();
    final String uid = app_state.prismUser.id;
    if (!force && _loadedFor != uid) return ensureLoaded();
    if (!force && _isWithinCooldown(uid)) return Future<void>.value();
    final int generation = _seenGenerations[uid] ?? 0;
    final ({String uid, Object token}) refresh = (uid: uid, token: Object());
    _refreshes.add(refresh);
    return _enqueueMutation<void>(uid, () async {
      try {
        if (!app_state.prismUser.loggedIn ||
            app_state.prismUser.id != uid ||
            generation != (_seenGenerations[uid] ?? 0)) {
          return;
        }
        await _startLoad(uid);
      } finally {
        _refreshes.remove(refresh);
      }
    });
  }

  Future<void> _startLoad(String uid) {
    final Future<void>? pending = _loading[uid];
    if (pending != null) return pending;
    late final Future<void> loading;
    loading = _load(uid).whenComplete(() {
      if (identical(_loading[uid], loading)) _loading.remove(uid);
    });
    _loading[uid] = loading;
    return loading;
  }

  /// Not cache-first: the answer counts as synced, and the SDK disk cache can hold a list from long ago.
  Future<void> _load(String uid) async {
    final int generation = _seenGenerations[uid] ?? 0;
    try {
      (List<FollowedTopic>, Object?) parse(Map<String, dynamic> data, String _) =>
          (_parseTopics(data[topicsField]), data[offsetField]);
      (List<FollowedTopic>, Object?)? session;
      bool confirmed = true;
      try {
        session = await _firestore.getFromServer(
          _sessionPath(uid),
          'session',
          parse,
          sourceTag: 'followed_topics.load',
        );
      } catch (_) {
        // The list on screen is at least as good as the SDK cache.
        if (_loadedFor == uid) rethrow;
        confirmed = false;
        session = await _firestore.getById(_sessionPath(uid), 'session', parse, sourceTag: 'followed_topics.load');
      }
      final Map<String, int>? news = await _readNews();
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != uid ||
          generation != (_seenGenerations[uid] ?? 0)) {
        return;
      }
      // Without a server answer for both reads there is no sync time, so the next refresh tries again.
      final Map<String, int> latest = news ?? (_loadedFor == uid ? _latestMs : const <String, int>{});
      final int syncedAtMs = news == null || !confirmed ? 0 : _clock().millisecondsSinceEpoch;
      _topics = session?.$1 ?? const <FollowedTopic>[];
      _latestMs = latest;
      _loadedFor = uid;
      _lastSyncedAtMs[uid] = syncedAtMs;
      _confirmedByUser[uid] = <FollowedTopic, bool>{for (final FollowedTopic t in _topics) t: true};
      for (final FollowedTopic topic in _topics) {
        if (news != null && _settings.get<int?>(_seenKey(uid, topic)) == null) {
          await _markSeenAt(uid, topic, latest[topic.key] ?? 0, generation: generation);
        }
      }
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != uid ||
          generation != (_seenGenerations[uid] ?? 0)) {
        return;
      }
      await _persistLocalCache(uid, _confirmedTopics(uid), _latestMs, syncedAtMs: syncedAtMs, generation: generation);
      notifyListeners();
      // The user changed time zone since the last write: move the daily push to the new 16:00.
      final Object? offset = session?.$2;
      if (confirmed && ((_topics.isNotEmpty && offset != _deviceOffset) || (_topics.isEmpty && offset != null))) {
        await _syncOffset(uid, generation);
      }
    } catch (error, stackTrace) {
      logger.w('Followed topics did not load.', tag: 'Topics', error: error, stackTrace: stackTrace);
    }
  }

  /// Null when the read failed. It reads the server only: offline, a normal read answers from the SDK cache, and the
  /// old list and news would count as synced.
  Future<Map<String, int>?> _readNews() async {
    try {
      return await _firestore.getFromServer('topicNews', 'current', (data, _) {
            final Object? latest = data['latest'];
            return <String, int>{
              if (latest is Map)
                for (final MapEntry<Object?, Object?> entry in latest.entries)
                  if (entry.key is String && entry.value is num) entry.key! as String: (entry.value! as num).toInt(),
            };
          }, sourceTag: 'followed_topics.news') ??
          const <String, int>{};
    } catch (error, stackTrace) {
      logger.w('Topic news did not load.', tag: 'Topics', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  bool _isWithinCooldown(String uid) {
    if (_refreshCooldown <= Duration.zero) return false;
    final int? syncedAt = _lastSyncedAtMs[uid] ?? _settings.get<int?>('$_cacheSyncedAtPrefix$uid');
    if (syncedAt == null) return false;
    final int ageMs = _clock().millisecondsSinceEpoch - syncedAt;
    return ageMs >= 0 && ageMs < _refreshCooldown.inMilliseconds;
  }

  bool _hydrateFromLocalCache(String uid) {
    try {
      final int? syncedAt = _settings.get<int?>('$_cacheSyncedAtPrefix$uid');
      if (syncedAt == null) return false;
      final String? rawTopics = _settings.get<String?>('$_cacheTopicsPrefix$uid');
      final String? rawNews = _settings.get<String?>('$_cacheNewsPrefix$uid');
      final List<FollowedTopic> topics = rawTopics == null
          ? const <FollowedTopic>[]
          : _parseTopics(jsonDecode(rawTopics));
      final Map<String, int> news = <String, int>{};
      if (rawNews != null && rawNews.isNotEmpty) {
        final Object? decodedNews = jsonDecode(rawNews);
        if (decodedNews is Map) {
          for (final MapEntry<Object?, Object?> entry in decodedNews.entries) {
            if (entry.key is String && entry.value is num) {
              news[entry.key! as String] = (entry.value! as num).toInt();
            }
          }
        }
      }
      _topics = List<FollowedTopic>.unmodifiable(topics);
      _latestMs = Map<String, int>.unmodifiable(news);
      _loadedFor = uid;
      _lastSyncedAtMs[uid] = syncedAt;
      _confirmedByUser[uid] = <FollowedTopic, bool>{for (final FollowedTopic t in _topics) t: true};
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The topics the server has, in its order. [_topics] can also hold changes the server has not saved yet, and those
  /// must not survive a restart.
  List<FollowedTopic> _confirmedTopics(String uid) => <FollowedTopic>[
    for (final MapEntry<FollowedTopic, bool> entry in _confirmedByUser[uid]!.entries)
      if (entry.value) entry.key,
  ];

  Future<void> _persistLocalCache(
    String uid,
    List<FollowedTopic> topics,
    Map<String, int> latestMs, {
    required int syncedAtMs,
    required int generation,
  }) async {
    if (generation != (_seenGenerations[uid] ?? 0)) return;
    try {
      await _settings.set(
        '$_cacheTopicsPrefix$uid',
        jsonEncode(topics.map((FollowedTopic t) => t.key).toList(growable: false)),
      );
      await _settings.set('$_cacheNewsPrefix$uid', jsonEncode(latestMs));
      await _settings.set('$_cacheSyncedAtPrefix$uid', syncedAtMs);
      if (generation != (_seenGenerations[uid] ?? 0)) {
        await _clearLocalCacheKeys(uid);
      }
    } catch (_) {
      // Best-effort local cache; never fail live topic loading on local storage errors.
    }
  }

  Future<void> _clearLocalCacheKeys(String uid) async {
    for (final String key in <String>[
      '$_cacheTopicsPrefix$uid',
      '$_cacheNewsPrefix$uid',
      '$_cacheSyncedAtPrefix$uid',
    ]) {
      try {
        await _settings.delete(key);
      } catch (_) {}
    }
  }

  static List<FollowedTopic> _parseTopics(Object? raw) => raw is List
      ? raw.map(FollowedTopic.parse).whereType<FollowedTopic>().toSet().toList(growable: false)
      : const <FollowedTopic>[];

  /// Follows [topic] for the signed-in user. The list stays at most [FollowedTopic.maxFollowed] long.
  Future<TopicFollowResult> follow(FollowedTopic topic) {
    if (!app_state.prismUser.loggedIn) return Future<TopicFollowResult>.value(TopicFollowResult.failed);
    final String uid = app_state.prismUser.id;
    final int generation = _seenGenerations[uid] ?? 0;
    if (_loadedFor == uid && !_isReading(uid)) {
      if (isFollowed(topic)) return Future<TopicFollowResult>.value(TopicFollowResult.done);
      if (topics.length >= FollowedTopic.maxFollowed) return Future<TopicFollowResult>.value(TopicFollowResult.limit);
      final int intentId = _applyOptimisticFollow(uid, topic, generation: generation);
      return _enqueueMutation<TopicFollowResult>(
        uid,
        () => _syncTopicIntent(uid, topic, generation: generation, follow: true, intentId: intentId),
      );
    }
    return _enqueueMutation<TopicFollowResult>(uid, () async {
      if (generation != (_seenGenerations[uid] ?? 0)) return TopicFollowResult.failed;
      await _ensureLoaded(inQueue: true);
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != uid ||
          _loadedFor != uid ||
          generation != (_seenGenerations[uid] ?? 0)) {
        return TopicFollowResult.failed;
      }
      if (isFollowed(topic)) return TopicFollowResult.done;
      if (topics.length >= FollowedTopic.maxFollowed) return TopicFollowResult.limit;
      final int intentId = _applyOptimisticFollow(uid, topic, generation: generation);
      return _syncTopicIntent(uid, topic, generation: generation, follow: true, intentId: intentId);
    });
  }

  /// Stops following [topic]. Returns false when the account did not save the change.
  Future<bool> unfollow(FollowedTopic topic) {
    if (!app_state.prismUser.loggedIn) return Future<bool>.value(true);
    final String uid = app_state.prismUser.id;
    final int generation = _seenGenerations[uid] ?? 0;
    if (_loadedFor == uid && !_isReading(uid)) {
      if (!isFollowed(topic)) return Future<bool>.value(true);
      final int intentId = _applyOptimisticUnfollow(uid, topic);
      return _enqueueMutation<bool>(
        uid,
        () async =>
            (await _syncTopicIntent(uid, topic, generation: generation, follow: false, intentId: intentId)) ==
            TopicFollowResult.done,
      );
    }
    return _enqueueMutation<bool>(uid, () async {
      if (!app_state.prismUser.loggedIn ||
          app_state.prismUser.id != uid ||
          _loadedFor != uid ||
          generation != (_seenGenerations[uid] ?? 0)) {
        return false;
      }
      if (!isFollowed(topic)) return true;
      final int intentId = _applyOptimisticUnfollow(uid, topic);
      return (await _syncTopicIntent(uid, topic, generation: generation, follow: false, intentId: intentId)) ==
          TopicFollowResult.done;
    });
  }

  int _applyOptimisticFollow(String uid, FollowedTopic topic, {required int generation}) {
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final Map<FollowedTopic, bool> confirmed = _confirmedByUser.putIfAbsent(uid, () => <FollowedTopic, bool>{});
    confirmed.putIfAbsent(topic, () => _topics.contains(topic));
    final int intentId = ++_nextIntentId;
    _intentIdByUser.putIfAbsent(uid, () => <FollowedTopic, int>{})[topic] = intentId;
    _topics = List<FollowedTopic>.unmodifiable(<FollowedTopic>[..._topics, topic]);
    _seenCache[_seenKey(uid, topic)] = nowMs;
    notifyListeners();
    unawaited(_markSeenAt(uid, topic, nowMs, generation: generation));
    return intentId;
  }

  int _applyOptimisticUnfollow(String uid, FollowedTopic topic) {
    final Map<FollowedTopic, bool> confirmed = _confirmedByUser.putIfAbsent(uid, () => <FollowedTopic, bool>{});
    confirmed.putIfAbsent(topic, () => _topics.contains(topic));
    final int intentId = ++_nextIntentId;
    _intentIdByUser.putIfAbsent(uid, () => <FollowedTopic, int>{})[topic] = intentId;
    _topics = List<FollowedTopic>.unmodifiable(_topics.where((t) => t != topic));
    notifyListeners();
    return intentId;
  }

  Future<TopicFollowResult> _syncTopicIntent(
    String uid,
    FollowedTopic topic, {
    required int generation,
    required bool follow,
    required int intentId,
  }) async {
    if (!app_state.prismUser.loggedIn || app_state.prismUser.id != uid || generation != (_seenGenerations[uid] ?? 0)) {
      return TopicFollowResult.failed;
    }
    if (_intentIdByUser[uid]?[topic] != intentId) {
      // A newer intent for this topic already superseded this mutation before its RPC started.
      return TopicFollowResult.done;
    }
    final bool confirmedBefore = _confirmedByUser[uid]?[topic] ?? !follow;
    if (confirmedBefore == follow) {
      // Rapid flip returned to the already-confirmed server state; no RPC needed.
      _intentIdByUser[uid]?.remove(topic);
      return TopicFollowResult.done;
    }
    final TopicFollowResult result = await _changeTopic(uid, topic, generation: generation, follow: follow);
    if (result == TopicFollowResult.done) {
      // The server adds a followed topic at the end, so the key must move there too.
      _confirmedByUser.putIfAbsent(uid, () => <FollowedTopic, bool>{})
        ..remove(topic)
        ..[topic] = follow;
      if (_loadedFor == uid && generation == (_seenGenerations[uid] ?? 0)) {
        final int syncedAtMs = _lastSyncedAtMs[uid] ?? _clock().millisecondsSinceEpoch;
        _lastSyncedAtMs[uid] = syncedAtMs;
        unawaited(
          _persistLocalCache(uid, _confirmedTopics(uid), _latestMs, syncedAtMs: syncedAtMs, generation: generation),
        );
      }
    }
    if (_intentIdByUser[uid]?[topic] != intentId) {
      // A newer flip arrived while this transaction was in flight; let that intent reconcile.
      return result;
    }
    _intentIdByUser[uid]?.remove(topic);
    if (result == TopicFollowResult.done) return result;
    if (app_state.prismUser.loggedIn &&
        app_state.prismUser.id == uid &&
        _loadedFor == uid &&
        generation == (_seenGenerations[uid] ?? 0)) {
      final bool rollbackTo = _confirmedByUser[uid]?[topic] ?? !follow;
      if (!rollbackTo) {
        if (_topics.contains(topic)) {
          _topics = List<FollowedTopic>.unmodifiable(_topics.where((t) => t != topic));
          notifyListeners();
        }
      } else {
        if (!_topics.contains(topic)) {
          _topics = List<FollowedTopic>.unmodifiable(<FollowedTopic>[..._topics, topic]);
          notifyListeners();
        }
      }
    }
    return result;
  }

  /// The user opened the page of [topic]: its dot goes away until a newer wall lands.
  Future<void> markSeen(FollowedTopic topic) async {
    if (!app_state.prismUser.loggedIn || _loadedFor != app_state.prismUser.id) return;
    if (!hasNew(topic)) return;
    final String uid = app_state.prismUser.id;
    final int generation = _seenGenerations[uid] ?? 0;
    final int latestMs = _latestMs[topic.key] ?? 0;
    _seenCache[_seenKey(uid, topic)] = latestMs;
    notifyListeners();
    await _markSeenAt(uid, topic, latestMs, generation: generation);
  }

  /// Removes this account's local new-wall markers when it signs out or is deleted.
  Future<void> clearLocalSeenForUser(String uid) async {
    _seenGenerations[uid] = (_seenGenerations[uid] ?? 0) + 1;
    _loading.remove(uid);
    _lastSyncedAtMs.remove(uid);
    _intentIdByUser.remove(uid);
    _confirmedByUser.remove(uid);
    _refreshes.removeWhere((refresh) => refresh.uid == uid);
    await _clearLocalCacheKeys(uid);
    for (final String key in <String>[
      for (final String category in prismClassifierCategories) ...<String>[
        '$_seenPrefix$uid.category:$category',
        '${_seenPrefix}category:$category',
      ],
      for (final WallMood mood in WallMood.values) ...<String>[
        '$_seenPrefix$uid.mood:${mood.id}',
        '${_seenPrefix}mood:${mood.id}',
      ],
    ]) {
      _seenCache.remove(key);
      try {
        await _settings.delete(key);
      } catch (error, stackTrace) {
        logger.w('Followed topic state did not clear.', tag: 'Topics', error: error, stackTrace: stackTrace);
      }
    }
    if (_loadedFor == uid) {
      _topics = const <FollowedTopic>[];
      _latestMs = const <String, int>{};
      _loadedFor = null;
      notifyListeners();
    }
  }

  String _seenKey(String uid, FollowedTopic topic) => '$_seenPrefix$uid.${topic.key}';

  int _seenMs(FollowedTopic topic) {
    if (!app_state.prismUser.loggedIn) return 0;
    final String key = _seenKey(app_state.prismUser.id, topic);
    return _seenCache[key] ?? (_seenCache[key] = _settings.get<int?>(key) ?? 0);
  }

  Future<void> _markSeenAt(String uid, FollowedTopic topic, int ms, {required int generation}) async {
    if (generation != (_seenGenerations[uid] ?? 0)) return;
    final String key = _seenKey(uid, topic);
    _seenCache[key] = ms;
    try {
      await _settings.set(key, ms);
      if (generation != (_seenGenerations[uid] ?? 0)) {
        _seenCache.remove(key);
        await _settings.delete(key);
      }
    } catch (error, stackTrace) {
      logger.w('Followed topic state did not save.', tag: 'Topics', error: error, stackTrace: stackTrace);
    }
  }

  Future<T> _enqueueMutation<T>(String uid, Future<T> Function() operation) {
    final Future<void> previous = _mutationTails[uid] ?? Future<void>.value();
    final Future<T> result = previous.then((_) => operation());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _mutationTails[uid] = tail;
    return result.whenComplete(() {
      if (identical(_mutationTails[uid], tail)) _mutationTails.remove(uid);
    });
  }

  Future<void> _syncOffset(String uid, int generation) async {
    try {
      await _firestore.runTransaction<void>(
        (FirestoreTransaction transaction) async {
          final Map<String, dynamic>? session = await transaction.getDoc(_sessionPath(uid), 'session');
          if (!app_state.prismUser.loggedIn ||
              app_state.prismUser.id != uid ||
              generation != (_seenGenerations[uid] ?? 0)) {
            return;
          }
          final Object? rawTopics = session?[topicsField];
          final bool hasTopics = rawTopics is List && rawTopics.isNotEmpty;
          if (hasTopics) {
            if (session?[offsetField] != _deviceOffset) {
              transaction.updateDoc(_sessionPath(uid), 'session', <String, dynamic>{offsetField: _deviceOffset});
            }
          } else if (session?.containsKey(offsetField) == true) {
            transaction.updateDoc(_sessionPath(uid), 'session', <String, dynamic>{
              offsetField: FirestoreSentinels.delete(),
            });
          }
        },
        sourceTag: 'followed_topics.sync_offset',
        collection: _sessionPath(uid),
        docId: 'session',
      );
    } catch (error, stackTrace) {
      logger.w('Followed topics offset did not sync.', tag: 'Topics', error: error, stackTrace: stackTrace);
    }
  }

  Future<TopicFollowResult> _changeTopic(
    String uid,
    FollowedTopic topic, {
    required int generation,
    required bool follow,
  }) async {
    try {
      return await _firestore.runTransaction<TopicFollowResult>(
        (FirestoreTransaction transaction) async {
          final Map<String, dynamic>? session = await transaction.getDoc(_sessionPath(uid), 'session');
          if (!app_state.prismUser.loggedIn ||
              app_state.prismUser.id != uid ||
              generation != (_seenGenerations[uid] ?? 0)) {
            return TopicFollowResult.failed;
          }
          final Object? rawTopics = session?[topicsField];
          final List<Object?> keys = rawTopics is List ? List<Object?>.of(rawTopics) : <Object?>[];
          final bool alreadyFollowed = keys.contains(topic.key);
          if (follow && alreadyFollowed) return TopicFollowResult.done;
          if (!follow && !alreadyFollowed && keys.isNotEmpty) return TopicFollowResult.done;
          if (!follow && !alreadyFollowed && session?.containsKey(offsetField) != true) return TopicFollowResult.done;
          if (follow && keys.toSet().length >= FollowedTopic.maxFollowed) return TopicFollowResult.limit;

          final List<Object?> remaining = follow
              ? <Object?>[...keys, topic.key]
              : keys.where((Object? key) => key != topic.key).toList(growable: false);
          transaction.setDoc(_sessionPath(uid), 'session', <String, dynamic>{
            topicsField: follow
                ? FirestoreSentinels.arrayUnion(<Object?>[topic.key])
                : FirestoreSentinels.arrayRemove(<Object?>[topic.key]),
            if (follow) offsetField: _deviceOffset,
            if (!follow && remaining.isEmpty) offsetField: FirestoreSentinels.delete(),
          }, merge: true);
          return TopicFollowResult.done;
        },
        sourceTag: follow ? 'followed_topics.follow' : 'followed_topics.unfollow',
        collection: _sessionPath(uid),
        docId: 'session',
      );
    } catch (error, stackTrace) {
      logger.w('Followed topics did not save.', tag: 'Topics', error: error, stackTrace: stackTrace);
      return TopicFollowResult.failed;
    }
  }
}
