import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/badge_model.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/badges/domain/repositories/badge_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: BadgeRepository)
class BadgeRepositoryImpl implements BadgeRepository {
  BadgeRepositoryImpl() : _settings = null, _clock = DateTime.now;

  @visibleForTesting
  BadgeRepositoryImpl.forTest({SettingsLocalDataSource? settings, DateTime Function()? clock})
    : _settings = settings,
      _clock = clock ?? DateTime.now;

  static const Duration _callableTimeout = Duration(seconds: 20);
  static const Duration checkCooldown = Duration(hours: 6);
  static String lastCheckKey(String uid) => 'badges_last_check_ms.$uid';

  final SettingsLocalDataSource? _settings;
  final DateTime Function() _clock;
  final ValueNotifier<List<EarnedBadge>> _unseen = ValueNotifier<List<EarnedBadge>>(const <EarnedBadge>[]);
  final Map<String, Future<Result<List<Badge>>>> _inFlight = <String, Future<Result<List<Badge>>>>{};
  final Set<String> _handledNewBadgeIds = <String>{};
  final Map<String, int> _lastCheckMsByUser = <String, int>{};
  final Set<String> _dirtyUsers = <String>{};
  String _queueOwner = '';

  SettingsLocalDataSource? get _resolvedSettings =>
      _settings ?? (getIt.isRegistered<SettingsLocalDataSource>() ? getIt<SettingsLocalDataSource>() : null);

  /// Forces the next [check] for [uid] (or the active user) to bypass the persisted cooldown.
  void markDirty([String? uid]) {
    final String target = (uid ?? app_state.prismUser.id).trim();
    if (target.isNotEmpty) {
      _dirtyUsers.add(target);
    }
  }

  @override
  ValueListenable<List<EarnedBadge>> get unseen {
    _setQueueOwner(_currentQueueOwner);
    return _unseen;
  }

  @override
  Future<Result<List<Badge>>> check({bool force = false}) {
    final String uid = app_state.prismUser.id.trim();
    if (!app_state.prismUser.loggedIn || uid.isEmpty) {
      return Future<Result<List<Badge>>>.value(Result.error(const ServerFailure('Sign in to earn badges')));
    }
    if (!force && !_dirtyUsers.contains(uid) && _isWithinCooldown(uid)) {
      return Future<Result<List<Badge>>>.value(Result.success(List<Badge>.unmodifiable(app_state.prismUser.badges)));
    }
    final Future<Result<List<Badge>>>? running = _inFlight[uid];
    if (running != null) return running;
    late final Future<Result<List<Badge>>> started;
    started = _check(uid).whenComplete(() {
      if (identical(_inFlight[uid], started)) _inFlight.remove(uid);
    });
    _inFlight[uid] = started;
    return started;
  }

  bool _isWithinCooldown(String uid) {
    final int? lastMs = _readLastCheckMs(uid);
    if (lastMs == null) return false;
    final int elapsedMs = _clock().millisecondsSinceEpoch - lastMs;
    return elapsedMs >= 0 && elapsedMs < checkCooldown.inMilliseconds;
  }

  int? _readLastCheckMs(String uid) {
    final int? memory = _lastCheckMsByUser[uid];
    if (memory != null) return memory;
    final SettingsLocalDataSource? settings = _resolvedSettings;
    if (settings == null || !settings.isOpen) return null;
    try {
      final int? persisted = settings.get<int?>(lastCheckKey(uid));
      if (persisted != null) _lastCheckMsByUser[uid] = persisted;
      return persisted;
    } catch (_) {
      return null;
    }
  }

  Future<void> _recordCheckSucceeded(String uid) async {
    _dirtyUsers.remove(uid);
    final int nowMs = _clock().millisecondsSinceEpoch;
    _lastCheckMsByUser[uid] = nowMs;
    final SettingsLocalDataSource? settings = _resolvedSettings;
    if (settings == null || !settings.isOpen) return;
    try {
      await settings.set(lastCheckKey(uid), nowMs);
    } catch (_) {}
  }

  @override
  void markSeen(String id) {
    _setQueueOwner(_currentQueueOwner);
    _unseen.value = _unseen.value.where((EarnedBadge b) => b.id != id).toList(growable: false);
  }

  Future<Result<List<Badge>>> _check(String uid) async {
    if (!app_state.prismUser.loggedIn || uid.isEmpty) {
      return Result.error(const ServerFailure('Sign in to earn badges'));
    }
    final int startingBalance = app_state.prismUser.coins;
    final int session = CoinsService.instance.economySession;
    final ValueNotifier<int> balanceNotifier = CoinsService.instance.balanceNotifier;
    bool balanceChanged = false;
    void onBalanceChanged() => balanceChanged = true;
    balanceNotifier.addListener(onBalanceChanged);
    _setQueueOwner(uid);
    try {
      final List<String> knownBadgeIds = app_state.prismUser.badges
          .map((Badge b) => b.id)
          .where((String id) => id.isNotEmpty)
          .toList(growable: false);
      final cf.HttpsCallableResult<dynamic> response = await appFunctions
          .httpsCallable('checkBadges', options: cf.HttpsCallableOptions(timeout: _callableTimeout))
          .call(<String, dynamic>{if (knownBadgeIds.isNotEmpty) 'ifBadgeIds': knownBadgeIds});
      if (!app_state.prismUser.loggedIn ||
          uid != app_state.prismUser.id.trim() ||
          session != CoinsService.instance.economySession) {
        return Result.error(const ServerFailure('Session changed'));
      }
      final Map<Object?, Object?> data = response.data is Map ? response.data as Map<Object?, Object?> : const {};
      final bool unchanged = data['unchanged'] == true;
      if ((!unchanged && data['badges'] is! List) || data['newBadges'] is! List || data['currentBalance'] is! num) {
        return Result.error(const ServerFailure('Invalid badge response'));
      }
      CoinsService.instance.applyRoutineXpReply(
        data.map((Object? key, Object? value) => MapEntry<String, dynamic>(key.toString(), value)),
        userId: uid,
        session: session,
      );
      final int currentBalance = (data['currentBalance']! as num).toInt();
      if (balanceChanged || startingBalance != app_state.prismUser.coins) {
        try {
          await CoinsService.instance.refreshBalance();
        } catch (error, stackTrace) {
          CoinsService.instance.logCoinError(
            sourceTag: 'coins.badges.balance_refresh',
            error: error,
            stackTrace: stackTrace,
          );
        }
        if (!app_state.prismUser.loggedIn ||
            uid != app_state.prismUser.id.trim() ||
            session != CoinsService.instance.economySession) {
          return Result.error(const ServerFailure('Session changed'));
        }
      } else {
        CoinsService.instance.applyServerBalance(currentBalance);
      }
      final List<Badge> badges = unchanged && data['badges'] is! List
          ? List<Badge>.unmodifiable(app_state.prismUser.badges)
          : _parseBadges(data['badges']);
      if (!unchanged || data['badges'] is List) {
        app_state.prismUser.badges = badges;
        app_state.persistPrismUser();
      }
      _setQueueOwner(uid);
      final List<EarnedBadge> added = <EarnedBadge>[];
      for (final EarnedBadge badge in _parseNew(data['newBadges'])) {
        if (_handledNewBadgeIds.add(badge.id)) added.add(badge);
      }
      if (added.isNotEmpty) {
        _unseen.value = <EarnedBadge>[..._unseen.value, ...added];
      }
      for (final EarnedBadge b in added) {
        analytics.track(BadgeEarnedEvent(badgeId: b.id, coins: b.coins, totalBadgesEarned: badges.length));
      }
      await _recordCheckSucceeded(uid);
      return Result.success(badges);
    } on cf.FirebaseFunctionsException catch (e) {
      analytics.track(const BadgeActionEvent(action: 'check_failed'));
      return Result.error(ServerFailure('Failed to check badges: ${e.message ?? e.code}'));
    } catch (e) {
      analytics.track(const BadgeActionEvent(action: 'check_failed'));
      return Result.error(ServerFailure('Failed to check badges: $e'));
    } finally {
      balanceNotifier.removeListener(onBalanceChanged);
    }
  }

  String get _currentQueueOwner => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  void _setQueueOwner(String uid) {
    if (_queueOwner == uid) return;
    _queueOwner = uid;
    _unseen.value = const <EarnedBadge>[];
    _handledNewBadgeIds.clear();
  }

  static List<Badge> _parseBadges(Object? raw) {
    if (raw is! List) return const <Badge>[];
    final List<Badge> out = <Badge>[];
    for (final Object? row in raw) {
      if (row is! Map) continue;
      String text(String key) => row[key]?.toString() ?? '';
      final String id = text('id');
      if (id.isEmpty) continue;
      out.add(
        Badge(
          id: id,
          name: text('name'),
          description: text('description'),
          awardedAt: text('awardedAt'),
          imageUrl: text('imageUrl'),
          color: text('color'),
          url: text('url'),
        ),
      );
    }
    return out;
  }

  static List<EarnedBadge> _parseNew(Object? raw) {
    if (raw is! List) return const <EarnedBadge>[];
    return <EarnedBadge>[
      for (final Object? row in raw)
        if (row is Map && (row['id']?.toString() ?? '').isNotEmpty)
          EarnedBadge(id: row['id'].toString(), coins: row['coins'] is num ? (row['coins'] as num).toInt() : 0),
    ];
  }
}
