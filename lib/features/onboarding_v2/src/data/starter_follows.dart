import 'dart:async';
import 'dart:convert';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:Prism/features/startup/data/repositories/startup_repository_impl.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

/// Follows the top creators of the starter pack for a new account, without a page, so its Following feed has walls.
///
/// The phone keeps `uid|followed ids|done|unfollowed ids` for each account, without the last part when it is empty.
/// An account that lost the connection continues on the next start, and a creator the person unfollowed in the meantime
/// is not followed again.
// ignore: avoid_classes_with_only_static_members
abstract final class StarterFollows {
  static const String _stateKey = 'onboarding_v2_starter_follows';
  static const String analyticsSource = 'new_account_auto';
  static const Duration _packTimeout = Duration(seconds: 15);

  /// Per-creator errors that `setFollow` refuses for good (deleted, blocked, or invalid target), so the next creator
  /// takes the place. Caller/infra errors (`unauthenticated`, `permission-denied`, `unavailable`, etc.) retry later.
  static const Set<String> _refused = <String>{'invalid-argument', 'not-found', 'failed-precondition'};

  @visibleForTesting
  static Future<void> Function(String creatorUid)? followOverride;

  /// Returns the raw pack from Remote Config, or null when it could not be read now.
  @visibleForTesting
  static Future<String?> Function()? packOverride;

  static final Map<String, Object> _activeRuns = <String, Object>{};
  static final Map<String, int> _generations = <String, int>{};

  /// The creators each account unfollowed in this session, for a run that is still going.
  static final Map<String, Set<String>> _unfollowed = <String, Set<String>>{};
  static Future<void>? _writeQueue;

  static SettingsLocalDataSource? get _settings =>
      getIt.isRegistered<SettingsLocalDataSource>() ? getIt<SettingsLocalDataSource>() : null;

  /// Each account has its own record, so another account on this phone does not end its follows.
  static String keyFor(String uid) => '$_stateKey.$uid';

  static bool _isCurrentUser(String uid) => app_state.prismUser.loggedIn && app_state.prismUser.id == uid;

  /// True when this phone followed creators for [uid], so those follows say nothing about the person's own setup.
  static bool ranFor(SettingsLocalDataSource settings, String uid) {
    if (uid.isEmpty) return false;
    return _read(settings, uid)?.followed.isNotEmpty ?? false;
  }

  /// Call it when the person unfollows or blocks [creatorUid]. The answer to an earlier follow can be lost, and the next
  /// start would then follow the creator again.
  static Future<void> noteUnfollow(String creatorUid) async {
    final SettingsLocalDataSource? settings = _settings;
    final String uid = app_state.prismUser.loggedIn ? app_state.prismUser.id : '';
    if (settings == null || uid.isEmpty || creatorUid.isEmpty) return;
    final state = _read(settings, uid);
    if (state == null || state.done) return;
    (_unfollowed[uid] ??= <String>{}).add(creatorUid);
    try {
      await _serializeWrite(() async {
        final now = _read(settings, uid);
        if (now == null || now.done) return;
        await settings.set(
          keyFor(uid),
          _encode(uid, now.followed, <String>{...now.unfollowed, creatorUid}, done: false),
        );
      });
    } catch (error, stackTrace) {
      logger.w('Could not store an unfollow.', tag: 'StarterFollows', error: error, stackTrace: stackTrace);
    }
  }

  /// Clears the stored state for a deleted [userId] and cancels any in-flight run for it without touching another
  /// account's record.
  static Future<void> clearForUser(SettingsLocalDataSource settings, String userId) async {
    final String owner = userId.trim();
    if (owner.isEmpty) return;
    _generations[owner] = (_generations[owner] ?? 0) + 1;
    _activeRuns.remove(owner);
    _unfollowed.remove(owner);
    await _serializeWrite(() async {
      if (!settings.isOpen) return;
      await settings.delete(keyFor(owner));
    });
  }

  /// Call it once, when the account was just created.
  static Future<void> startForNewAccount(String uid) => _run(uid, isNew: true);

  /// Continues what an earlier start could not finish. Does nothing for every other account.
  static Future<void> resume(String uid) => _run(uid, isNew: false);

  static Future<void> _run(String uid, {required bool isNew}) async {
    final SettingsLocalDataSource? settings = _settings;
    if (uid.isEmpty || settings == null || !settings.isOpen || !_isCurrentUser(uid) || _activeRuns.containsKey(uid)) {
      return;
    }
    final int generation = _generations[uid] ?? 0;
    final Object token = Object();
    _activeRuns[uid] = token;
    bool isActive() => _isCurrentUser(uid) && (_generations[uid] ?? 0) == generation;
    try {
      if (isNew) {
        _unfollowed.remove(uid);
        final bool wrote = await _write(settings, uid, const <String>{}, done: false, shouldWrite: isActive);
        if (!wrote || !isActive()) return;
      }
      final state = _read(settings, uid);
      if (state == null || state.done || !isActive()) return;
      final String? pack = await (packOverride ?? _loadPack)();
      if (pack == null || !isActive()) return;
      final List<String> creators = _creators(pack);
      if (creators.isEmpty) return;
      final Set<String> followed = <String>{...state.followed};
      // A creator the person unfollowed is not replaced by the next one.
      int skipped = 0;
      bool isUnfollowed(String creator) =>
          state.unfollowed.contains(creator) || (_unfollowed[uid]?.contains(creator) ?? false);
      for (final String creator in creators) {
        if (followed.length + skipped >= OnboardingV2Config.minFollows) break;
        if (creator == uid || followed.contains(creator)) continue;
        if (isUnfollowed(creator)) {
          skipped++;
          continue;
        }
        if (!isActive()) return;
        // Persist before calling the server so a follow that lands can never be re-run if storage fails afterward.
        followed.add(creator);
        final bool recorded = await _write(
          settings,
          uid,
          followed,
          done: false,
          shouldWrite: () => isActive() && _read(settings, uid) != null,
        );
        if (!recorded) return;
        if (!isActive()) {
          // Nothing was sent, so the next start of this account tries this creator again.
          followed.remove(creator);
          await _rollbackCreator(settings, uid, followed, generation: generation);
          return;
        }
        if (isUnfollowed(creator)) {
          followed.remove(creator);
          await _rollbackCreator(settings, uid, followed, generation: generation);
          skipped++;
          continue;
        }
        try {
          await (followOverride ?? _callFollow)(creator);
        } on FirebaseFunctionsException catch (error) {
          followed.remove(creator);
          await _rollbackCreator(settings, uid, followed, generation: generation);
          if (!_refused.contains(error.code)) rethrow;
          logger.i(
            'Starter creator refused; trying the next one.',
            tag: 'StarterFollows',
            fields: {'code': error.code},
          );
          continue;
        } catch (_) {
          followed.remove(creator);
          await _rollbackCreator(settings, uid, followed, generation: generation);
          rethrow;
        } finally {
          // A follow whose reply was lost can have landed too.
          if (getIt.isRegistered<PersonalizedFeedRepository>()) {
            unawaited(getIt<PersonalizedFeedRepository>().invalidateFollowingCache(userId: uid));
          }
        }
        if (!isActive()) return;
        unawaited(
          analytics.track(
            FollowResultEvent(action: 'follow', result: 'success', creatorId: creator, source: analyticsSource),
          ),
        );
      }
      if (!isActive()) return;
      await _write(settings, uid, followed, done: true, shouldWrite: () => isActive() && _read(settings, uid) != null);
    } catch (error, stackTrace) {
      logger.w('Starter follows wait for the next start.', tag: 'StarterFollows', error: error, stackTrace: stackTrace);
    } finally {
      if (identical(_activeRuns[uid], token)) _activeRuns.remove(uid);
    }
  }

  /// Removes a creator whose follow call failed so the next start can try it again, unless the account was deleted or the
  /// person unfollowed the creator.
  static Future<void> _rollbackCreator(
    SettingsLocalDataSource settings,
    String uid,
    Set<String> followed, {
    required int generation,
  }) async {
    try {
      await _write(
        settings,
        uid,
        followed,
        done: false,
        shouldWrite: () => (_generations[uid] ?? 0) == generation && _read(settings, uid) != null,
      );
    } catch (_) {
      // Keep the pre-written creator on disk rather than risking a duplicate follow if storage failed here too.
    }
  }

  static ({Set<String> followed, bool done, Set<String> unfollowed})? _read(
    SettingsLocalDataSource settings,
    String uid,
  ) {
    if (!settings.isOpen) return null;
    try {
      final List<String> parts = settings.get<String>(keyFor(uid), defaultValue: '').split('|');
      if (parts.length < 3 || parts.length > 4 || parts[0] != uid) return null;
      Set<String> ids(String part) => part.split(',').where((String id) => id.isNotEmpty).toSet();
      return (
        followed: ids(parts[1]),
        done: parts[2] == 'done',
        unfollowed: parts.length == 4 ? ids(parts[3]) : const <String>{},
      );
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _write(
    SettingsLocalDataSource settings,
    String uid,
    Set<String> followed, {
    required bool done,
    required bool Function() shouldWrite,
  }) => _serializeWrite(() async {
    if (!settings.isOpen || !shouldWrite()) return false;
    final Set<String> unfollowed = <String>{...?_read(settings, uid)?.unfollowed, ...?_unfollowed[uid]};
    await settings.set(keyFor(uid), _encode(uid, followed, unfollowed, done: done));
    return true;
  });

  static String _encode(String uid, Set<String> followed, Set<String> unfollowed, {required bool done}) =>
      '$uid|${followed.join(',')}|${done ? 'done' : ''}${unfollowed.isEmpty ? '' : '|${unfollowed.join(',')}'}';

  static Future<T> _serializeWrite<T>(Future<T> Function() operation) {
    final Future<void>? pending = _writeQueue;
    final Future<T> next = pending == null
        ? operation()
        : pending.then((_) => operation(), onError: (Object _, StackTrace _) => operation());
    final Future<void> tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writeQueue = tail;
    tail.whenComplete(() {
      if (identical(_writeQueue, tail)) _writeQueue = null;
    });
    return next;
  }

  /// The creator ids by rank. Returns empty on missing or malformed packs so a later start can retry.
  static List<String> _creators(String pack) {
    if (pack.trim().isEmpty) return const <String>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(pack);
    } on FormatException {
      return const <String>[];
    }
    if (decoded is! List) return const <String>[];
    final List<({String uid, num rank})> entries = <({String uid, num rank})>[];
    for (final Map<String, dynamic> entry in decoded.whereType<Map<String, dynamic>>()) {
      final String uid = _creatorUid(entry);
      if (uid.isEmpty) continue;
      entries.add((uid: uid, rank: _creatorRank(entry['rank'])));
    }
    entries.sort((a, b) => a.rank.compareTo(b.rank));
    return <String>{for (final entry in entries) entry.uid}.toList(growable: false);
  }

  static String _creatorUid(Map<String, dynamic> entry) {
    for (final String key in const <String>['uid', 'userId']) {
      final Object? raw = entry[key];
      if (raw is String) {
        final String trimmed = raw.trim();
        if (trimmed.isNotEmpty && !trimmed.contains('|') && !trimmed.contains(',')) return trimmed;
      }
    }
    return '';
  }

  static num _creatorRank(Object? raw) {
    if (raw is num) return raw;
    if (raw is String) return num.tryParse(raw.trim()) ?? 0;
    return 0;
  }

  /// A new install can sign in before Remote Config arrives (with the in-app default `[]`), so a pack with no creators
  /// is fetched once more.
  static Future<String?> _loadPack() async {
    final Future<bool>? ready = FirebaseInit.maybeReadyFuture;
    if (ready == null || !await ready) return null;
    final remoteConfig = FirebaseInit.remoteConfigIfInitialized;
    if (remoteConfig == null) return null;
    return loadPackFromRemoteConfig(remoteConfig);
  }

  @visibleForTesting
  static Future<String?> loadPackFromRemoteConfig(FirebaseRemoteConfig remoteConfig) async {
    final Future<void>? pending = StartupRepositoryImpl.bootstrapping;
    if (pending != null) await pending;
    final String cached = remoteConfig.getString(OnboardingV2Config.remoteConfigStarterPackKey);
    if (_creators(cached).isNotEmpty) return cached;
    await remoteConfig.fetchAndActivate().timeout(_packTimeout);
    return remoteConfig.getString(OnboardingV2Config.remoteConfigStarterPackKey);
  }

  static Future<void> _callFollow(String creatorUid) async {
    await appFunctions.httpsCallable('setFollow').call<Object?>(<String, Object?>{
      'targetUid': creatorUid,
      'following': true,
    });
  }
}
