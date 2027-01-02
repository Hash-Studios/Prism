import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// The one owner of [LayoutPrefs]. It reads the device copy at once, so the first frame already has the user's
/// layout, and syncs the bar and grid with `usersv2/{uid}.layoutPrefs` the same way the theme syncs: the last change
/// wins. A guest keeps the device copy only.
@lazySingleton
class LayoutPrefsStore extends ValueNotifier<LayoutPrefs> {
  LayoutPrefsStore(this._settings, this._firestore, {@ignoreParam Duration pushDebounce = defaultPushDebounce})
    : _pushDebounce = pushDebounce,
      super(_read(_settings));

  static const Duration defaultPushDebounce = Duration(milliseconds: 350);
  static const String accountField = 'layoutPrefs';
  static const String _layoutKey = 'layout.prefs';
  static const String _feedTabKey = 'layout.feed_tab';
  static const String _changedAtKey = 'layout.changed_at';

  /// The account that the device copy was last saved for. A guest's change leaves it.
  static const String _accountKey = 'layout.account';

  final SettingsLocalDataSource _settings;
  final FirestoreClient _firestore;
  final Duration _pushDebounce;
  Future<void>? _localTail;
  Timer? _pushTimer;
  ({String userId, LayoutPrefs layout, int changedAt})? _pendingPush;
  Future<void>? _activePushLoop;

  Future<T> _serializeLocal<T>(Future<T> Function() operation) {
    final Future<void>? previous = _localTail;
    final Future<T> result = previous == null ? operation() : previous.then((_) => operation());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _localTail = tail;
    return result.whenComplete(() {
      if (identical(_localTail, tail)) _localTail = null;
    });
  }

  static LayoutPrefs _read(SettingsLocalDataSource settings) {
    try {
      final HomeFeedChip feedTab =
          HomeFeedChip.values.asNameMap()[settings.get<String?>(_feedTabKey)] ?? HomeFeedChip.forYou;
      final String? raw = settings.get<String?>(_layoutKey);
      final Object? decoded = raw == null ? null : jsonDecode(raw);
      return decoded is Map ? LayoutPrefs.fromMap(decoded, feedTab: feedTab) : LayoutPrefs(feedTab: feedTab);
    } catch (error, stackTrace) {
      logger.w('Layout settings did not load.', tag: 'Layout', error: error, stackTrace: stackTrace);
      return const LayoutPrefs();
    }
  }

  /// Saves a new bar or grid layout on this device and, for a signed-in user, on the account.
  Future<void> update(LayoutPrefs next) {
    final LayoutPrefs layout = next.copyWith(feedTab: value.feedTab);
    if (layout == value) return Future<void>.value();
    value = layout;
    final int changedAt = DateTime.now().millisecondsSinceEpoch;
    final String? userId = app_state.prismUser.loggedIn ? app_state.prismUser.id : null;
    if (userId != null) {
      _schedulePush(userId, layout, changedAt);
    }
    return _serializeLocal(() async {
      await _settings.set(_layoutKey, jsonEncode(layout.toDeviceMap()));
      await _settings.set(_changedAtKey, changedAt);
      if (userId != null) await _settings.set(_accountKey, userId);
    });
  }

  /// The Home feed tab persisted on this device, or null on a fresh install before the user picks one.
  /// An unreadable value counts as none.
  HomeFeedChip? get savedFeedTab {
    try {
      return HomeFeedChip.values.asNameMap()[_settings.get<String?>(_feedTabKey)];
    } catch (error, stackTrace) {
      logger.w('The saved feed tab did not load.', tag: 'Layout', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// True once a Home feed tab has actually been persisted on this device.
  bool get hasSavedFeedTab => savedFeedTab != null;

  /// Remembers the Home feed tab on this device. A push or link calls it too, so it wins over the remembered tab.
  Future<void> setFeedTab(HomeFeedChip chip) {
    if (chip == value.feedTab) return Future<void>.value();
    value = value.copyWith(feedTab: chip);
    return _serializeLocal(() => _settings.set(_feedTabKey, chip.name));
  }

  /// Applies the account copy when it is newer than the last change on this device, else uploads the device copy.
  Future<void> syncWithAccount(String userId) async {
    final LayoutPrefs before = value;
    final Object? raw = await _firestore.getById<Object?>(
      FirebaseCollections.usersV2,
      userId,
      (data, _) => data[accountField],
      sourceTag: 'layout_prefs.read_account_layout',
    );
    final int? accountChangedAt = raw is Map ? _asInt(raw['changedAt']) : null;
    final ({LayoutPrefs layout, int changedAt})? upload = await _serializeLocal(() async {
      final int? localChangedAt = _settings.get<int?>(_changedAtKey);
      // A change made while the account copy loaded is newer than it, and its own push uploads it.
      if (value.copyWith(feedTab: before.feedTab) != before) return null;
      // The account copy is this device's own upload, which leaves out a tab that is switched off now.
      if (accountChangedAt != null && accountChangedAt == localChangedAt) return null;
      if (raw is Map && accountChangedAt != null && (localChangedAt == null || accountChangedAt > localChangedAt)) {
        final LayoutPrefs copy = LayoutPrefs.fromMap(raw, feedTab: value.feedTab);
        // Another account's Setups choice must not reach this one.
        final String? savedFor = _settings.get<String?>(_accountKey);
        final LayoutPrefs account = savedFor == null || savedFor == userId ? copy.withSetupsOf(value) : copy;
        value = account;
        await _settings.set(_layoutKey, jsonEncode(account.toDeviceMap()));
        await _settings.set(_changedAtKey, accountChangedAt);
        await _settings.set(_accountKey, userId);
        return null;
      }
      if (localChangedAt != null) {
        await _settings.set(_accountKey, userId);
        return (layout: value, changedAt: localChangedAt);
      }
      return null;
    });
    if (upload != null) {
      await _pushImmediately(userId, upload.layout, upload.changedAt);
    }
  }

  void _schedulePush(String userId, LayoutPrefs layout, int changedAt) {
    _pendingPush = (userId: userId, layout: layout, changedAt: changedAt);
    _pushTimer?.cancel();
    if (_pushDebounce <= Duration.zero) {
      _pushTimer = null;
      unawaited(_drainPush());
      return;
    }
    _pushTimer = Timer(_pushDebounce, () {
      _pushTimer = null;
      unawaited(_drainPush());
    });
  }

  /// Flushes any debounced account push immediately and waits for the single-flight upload loop to finish.
  @visibleForTesting
  Future<void> flushPendingPush() {
    _pushTimer?.cancel();
    _pushTimer = null;
    return _drainPush();
  }

  Future<void> _pushImmediately(String userId, LayoutPrefs layout, int changedAt) {
    _pendingPush = (userId: userId, layout: layout, changedAt: changedAt);
    _pushTimer?.cancel();
    _pushTimer = null;
    return _drainPush();
  }

  Future<void> _drainPush() {
    final Future<void>? active = _activePushLoop;
    if (active != null) return active;
    if (_pendingPush == null) return Future<void>.value();
    late final Future<void> loop;
    loop = _runPushLoop().whenComplete(() {
      if (identical(_activePushLoop, loop)) _activePushLoop = null;
    });
    _activePushLoop = loop;
    return loop;
  }

  Future<void> _runPushLoop() async {
    while (_pendingPush != null) {
      final ({String userId, LayoutPrefs layout, int changedAt}) next = _pendingPush!;
      _pendingPush = null;
      await _push(next.userId, next.layout, next.changedAt);
    }
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    _pushTimer = null;
    super.dispose();
  }

  Future<void> _push(String userId, LayoutPrefs layout, int changedAt) async {
    try {
      await _firestore.updateDoc(FirebaseCollections.usersV2, userId, {
        accountField: <String, Object>{...layout.toLayoutMap(), 'changedAt': changedAt},
      }, sourceTag: 'layout_prefs.push_account_layout');
    } catch (error, stackTrace) {
      logger.w('Layout did not upload to the account.', tag: 'Layout', error: error, stackTrace: stackTrace);
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num && value.isFinite && value == value.truncateToDouble()) return value.toInt();
    return null;
  }
}
