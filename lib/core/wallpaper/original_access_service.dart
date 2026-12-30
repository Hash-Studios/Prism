import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/firestore/firestore_server_read.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/creator_walls/data/creator_wall_unlocks.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

enum OriginalAccessAction { download, set, edit, live }

/// The user left or cancelled before the request was sent. Nothing was charged.
class OriginalAccessCancelled implements Exception {
  const OriginalAccessCancelled();
}

class OriginalAccessInsufficientBalance implements Exception {
  const OriginalAccessInsufficientBalance(this.requiredCoins, this.currentBalance);
  final int requiredCoins;
  final int currentBalance;
}

/// A priced creator wall the user has not unlocked. The unlock sheet opens instead of a download.
class OriginalAccessCreatorLocked implements Exception {
  const OriginalAccessCreatorLocked(this.price);
  final int price;
}

class OriginalAccessQuote {
  const OriginalAccessQuote(this.requiredCoins, this.currentBalance);
  final int requiredCoins;
  final int currentBalance;
}

class OriginalAccessService {
  OriginalAccessService({
    Future<Map<String, dynamic>> Function(Map<String, dynamic>)? call,
    String Function()? owner,
    DateTime Function()? now,
    CreatorWallUnlocks? creatorWallUnlocks,
    Future<int?> Function(String userId)? readCoins,
    String? Function()? projectId,
  }) : _call = call ?? _resolve,
       _owner = owner ?? (() => app_state.prismUser.id),
       _now = now ?? DateTime.now,
       _creatorWallUnlocks = creatorWallUnlocks ?? CreatorWallUnlocks.instance,
       _readCoins = readCoins ?? _fetchCoins,
       _projectId = projectId ?? (() => Firebase.apps.isEmpty ? null : Firebase.app().options.projectId);

  static final OriginalAccessService instance = OriginalAccessService();
  static const Duration _warmUpInterval = Duration(minutes: 10);
  static const Duration _warmUpTimeout = Duration(seconds: 10);
  static const Duration _resolveTimeout = Duration(seconds: 15);
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) _call;
  final String Function() _owner;
  final DateTime Function() _now;
  final CreatorWallUnlocks _creatorWallUnlocks;
  final Future<int?> Function(String userId) _readCoins;
  final String? Function() _projectId;
  String get ownerId => _owner();
  final Map<String, String> _pending = {};
  final Map<String, int> _pendingUntil = {};
  DateTime? _warmedAt;

  SettingsLocalDataSource? get _settings =>
      getIt.isRegistered<SettingsLocalDataSource>() ? getIt<SettingsLocalDataSource>() : null;

  /// Account-scoped [OfflineAssetStore] key for a retained Prism original so paid walls never leak across accounts.
  static String scopedAssetKey({required String ownerId, required String wallpaperId}) =>
      '${WallpaperSource.prism.wireValue}:$ownerId:$wallpaperId';

  String _key(String owner, String id, OriginalAccessAction action) => 'originalAccess.$owner.$id.${action.name}';

  Future<String?> _acquiredLocal(String id) async {
    final String owner = _owner();
    if (getIt.isRegistered<DownloadedWallIndex>()) {
      final File? file = await getIt<DownloadedWallIndex>().localFileForIdentity(id: id, source: WallpaperSource.prism);
      if (_owner() != owner) throw StateError('Original access unavailable');
      if (file != null) return file.path;
    }
    if (owner.isNotEmpty) {
      File? retained;
      try {
        retained = await OfflineAssetStore.instance.lookupRetained(scopedAssetKey(ownerId: owner, wallpaperId: id));
      } catch (_) {}
      if (_owner() != owner) throw StateError('Original access unavailable');
      if (retained != null) return retained.path;
    }
    return null;
  }

  Future<Map<String, dynamic>> _callForOperation(
    Map<String, dynamic> input,
    String owner,
    String id,
    OriginalAccessAction action,
  ) async {
    if (isKnownOfflineSync()) {
      throw const SocketException('Offline: cannot reach original access service');
    }
    try {
      final Map<String, dynamic> result = await _call(input).timeout(_resolveTimeout);
      reportPassiveNetworkOnline();
      return result;
    } on FirebaseFunctionsException catch (error) {
      if (const {
        'invalid-argument',
        'unauthenticated',
        'permission-denied',
        'not-found',
        'failed-precondition',
      }.contains(error.code)) {
        await complete(owner: owner, wallpaperId: id, action: action);
      }
      rethrow;
    }
  }

  Future<String> _requestId(
    String owner,
    String id,
    OriginalAccessAction action,
    String? preferred, {
    bool acquire = true,
    bool renewExpired = false,
  }) async {
    final key = _key(owner, id, action);
    final settings = _settings;
    final stored = settings?.get<String?>(key, hasDefault: true);
    final until = _pendingUntil[key] ?? settings?.get<int?>('$key.until', hasDefault: true);
    if (until != null && until <= _now().millisecondsSinceEpoch) {
      await complete(owner: owner, wallpaperId: id, action: action);
      // A request capped at 0 coins cannot charge, so it takes a new id, as a quote before it did.
      if (acquire && !renewExpired) throw StateError('Previous original access attempt expired. Please try again.');
      return _requestId(owner, id, action, null, acquire: acquire);
    }
    final value = _pending[key] ?? stored ?? preferred ?? AnalyticsCorrelation.newId();
    final deadline = until ?? (acquire ? _now().add(const Duration(minutes: 5)).millisecondsSinceEpoch : null);
    _pending[key] = value;
    if (deadline != null) _pendingUntil[key] = deadline;
    if (settings != null) {
      await settings.set(key, value);
      if (deadline != null) await settings.set('$key.until', deadline);
    }
    return value;
  }

  /// True when an earlier attempt of this request started its retry deadline, so that attempt can have charged.
  bool _hasDeadline(String owner, String id, OriginalAccessAction action) {
    final key = _key(owner, id, action);
    return (_pendingUntil[key] ?? _settings?.get<int?>('$key.until', hasDefault: true)) != null;
  }

  /// Nothing was sent, so a deadline that only this attempt started does not run on for the next one. The request id
  /// stays in every case.
  Future<Never> _cancel(String owner, String id, OriginalAccessAction action, {required bool hadDeadline}) async {
    if (!hadDeadline) {
      final key = _key(owner, id, action);
      _pendingUntil.remove(key);
      await _settings?.delete('$key.until');
    }
    throw const OriginalAccessCancelled();
  }

  Future<void> complete({String? owner, required String wallpaperId, required OriginalAccessAction action}) async {
    final key = _key(owner ?? _owner(), wallpaperId, action);
    _pending.remove(key);
    _pendingUntil.remove(key);
    await _settings?.delete(key);
    await _settings?.delete('$key.until');
  }

  /// Request ids of the desktop companion are kept apart from the phone original's.
  static String grantKey(String wallpaperId, {bool desktop = false, String? desktopVersion}) =>
      desktop ? '$wallpaperId~desktop${desktopVersion == null ? '' : '~$desktopVersion'}' : wallpaperId;

  Future<OriginalAccessQuote> quote({
    required String wallpaperId,
    required OriginalAccessAction action,
    bool desktop = false,
    String? desktopVersion,
  }) async {
    final owner = _owner();
    final key = grantKey(wallpaperId, desktop: desktop, desktopVersion: desktopVersion);
    if (!desktop && await _acquiredLocal(wallpaperId) != null) return OriginalAccessQuote(0, app_state.prismUser.coins);
    final requestId = await _requestId(owner, key, action, null, acquire: false);
    if (_owner() != owner) throw StateError('Original access unavailable');
    final reply = await _callForOperation(
      {
        'assetId': wallpaperId,
        'action': action.name,
        'requestId': requestId,
        'mode': 'quote',
        if (desktop) 'variant': 'desktop',
      },
      owner,
      key,
      action,
    );
    if (_owner() != owner) throw StateError('Original access unavailable');
    _clearStaleCreatorUnlock(reply, owner: owner, requestedIds: <String>[wallpaperId]);
    _throwIfCreatorLocked(reply);
    if (reply['status'] != 'quoted' || reply['requiredCoins'] is! num || reply['currentBalance'] is! num) {
      throw StateError('Original access unavailable');
    }
    return OriginalAccessQuote(
      (reply['requiredCoins'] as num).toInt(),
      await _confirmedBalance(reply['currentBalance'] as num, owner),
    );
  }

  /// The server reports a balance below zero as 0. When the app remembers a debt, this reads the account's real
  /// balance, so the price sheet asks for enough coins and a paid debt does not stay.
  Future<int> _confirmedBalance(num reported, String owner) async {
    if (_owner() != owner) throw StateError('Original access unavailable');
    final int debt = CoinsService.instance.balanceNotifier.value;
    if (reported != 0 || debt >= 0) return reported.toInt();
    int? coins;
    try {
      coins = await _readCoins(owner);
    } catch (error, stackTrace) {
      logger.w('Could not confirm the coin balance', error: error, stackTrace: stackTrace);
    }
    if (_owner() != owner) throw StateError('Original access unavailable');
    // An award or refund that finished during the read is newer than the read.
    final int latest = CoinsService.instance.balanceNotifier.value;
    return latest != debt ? latest : coins ?? 0;
  }

  static Future<int?> _fetchCoins(String userId) => firestoreClient.getFromServer<int?>(
    FirebaseCollections.usersV2,
    userId,
    (data, _) => (data['coins'] as num?)?.toInt(),
    sourceTag: 'original_access.debt',
  );

  static void _throwIfCreatorLocked(Map<String, dynamic> reply) {
    final Object? price = reply['requiredCoins'];
    if (reply['status'] == 'creator_locked') throw OriginalAccessCreatorLocked(price is num ? price.toInt() : 0);
  }

  void _clearStaleCreatorUnlock(
    Map<String, dynamic> reply, {
    required String owner,
    required List<String> requestedIds,
  }) {
    if (reply['status'] != 'creator_locked' || _owner() != owner) return;
    final Object? assetId = reply['assetId'];
    final Object? wallDocId = reply['wallId'];
    if (assetId is! String || !requestedIds.contains(assetId) || wallDocId is! String) return;
    _creatorWallUnlocks.serverDenied(ownerUid: owner, wallDocId: wallDocId, wallId: assetId);
  }

  String _pairId(List<String> ids) => 'pair:${ids.join(',')}';

  Future<OriginalAccessQuote> quotePair(List<String> assetIds) async {
    final owner = _owner();
    final remoteIds = <String>[];
    for (final id in assetIds) {
      if (await _acquiredLocal(id) == null) remoteIds.add(id);
      if (_owner() != owner) throw StateError('Original access unavailable');
    }
    assetIds = remoteIds;
    if (assetIds.isEmpty) return OriginalAccessQuote(0, app_state.prismUser.coins);
    if (assetIds.length == 1) return quote(wallpaperId: assetIds.single, action: OriginalAccessAction.set);
    final requestId = await _requestId(owner, _pairId(assetIds), OriginalAccessAction.set, null, acquire: false);
    if (owner != _owner()) throw StateError('Original access unavailable');
    final reply = await _callForOperation(
      {
        'assets': [
          for (final id in assetIds) {'assetId': id, 'action': 'set'},
        ],
        'mode': 'quote',
        'requestId': requestId,
      },
      owner,
      _pairId(assetIds),
      OriginalAccessAction.set,
    );
    if (owner != _owner()) throw StateError('Original access unavailable');
    _clearStaleCreatorUnlock(reply, owner: owner, requestedIds: assetIds);
    _throwIfCreatorLocked(reply);
    if (reply['status'] != 'quoted' || reply['requiredCoins'] is! num || reply['currentBalance'] is! num) {
      throw StateError('Original access unavailable');
    }
    return OriginalAccessQuote(
      (reply['requiredCoins'] as num).toInt(),
      await _confirmedBalance(reply['currentBalance'] as num, owner),
    );
  }

  /// [isActive] is read last, right before the request that can charge. False throws and sends nothing.
  Future<Map<String, String>> resolvePair(
    List<String> assetIds, {
    required int maxCoins,
    bool Function()? isActive,
  }) async {
    final owner = _owner();
    final local = <String, String>{};
    final remoteIds = <String>[];
    for (final id in assetIds) {
      final path = await _acquiredLocal(id);
      if (_owner() != owner) throw StateError('Original access unavailable');
      if (path == null) {
        remoteIds.add(id);
      } else {
        local[id] = path;
      }
    }
    assetIds = remoteIds;
    if (assetIds.isEmpty) return local;
    if (assetIds.length == 1) {
      return {
        ...local,
        assetIds.single: await resolve(
          url: '',
          wallpaperId: assetIds.single,
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.set,
          maxCoins: maxCoins,
          isActive: isActive,
        ),
      };
    }
    final bool hadDeadline = _hasDeadline(owner, _pairId(assetIds), OriginalAccessAction.set);
    final requestId = await _requestId(owner, _pairId(assetIds), OriginalAccessAction.set, null);
    if (owner != _owner()) throw StateError('Original access unavailable');
    if (!(isActive?.call() ?? true)) {
      await _cancel(owner, _pairId(assetIds), OriginalAccessAction.set, hadDeadline: hadDeadline);
    }
    final reply = await _callForOperation(
      {
        'assets': [
          for (final id in assetIds) {'assetId': id, 'action': 'set'},
        ],
        'requestId': requestId,
        'maxCoins': maxCoins,
      },
      owner,
      _pairId(assetIds),
      OriginalAccessAction.set,
    );
    if (owner != _owner()) throw StateError('Original access unavailable');
    if (reply['status'] == 'creator_locked') {
      _clearStaleCreatorUnlock(reply, owner: owner, requestedIds: assetIds);
      await completePair(assetIds, owner: owner);
      if (owner != _owner()) throw StateError('Original access unavailable');
    }
    _throwIfCreatorLocked(reply);
    if (reply['status'] == 'insufficient_balance' || reply['status'] == 'price_changed') {
      await completePair(assetIds, owner: owner);
      if (reply['status'] == 'price_changed') _refreshEconomy();
      throw OriginalAccessInsufficientBalance(
        (reply['requiredCoins'] as num).toInt(),
        await _confirmedBalance(reply['currentBalance'] as num, owner),
      );
    }
    final grants = reply['grants'];
    final int granted = _grantBalance(reply);
    if (reply['status'] != 'granted' || grants is! List || grants.length != assetIds.length) {
      throw StateError('Original access unavailable');
    }
    final result = <String, String>{};
    for (final grant in grants) {
      if (grant is! Map ||
          !assetIds.contains(grant['assetId']) ||
          grant['url'] is! String ||
          grant['expiresAt'] is! num ||
          (grant['expiresAt'] as num) <= _now().millisecondsSinceEpoch) {
        throw StateError('Original access unavailable');
      }
      final uri = Uri.tryParse(grant['url'] as String);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) throw StateError('Original access unavailable');
      result[grant['assetId'] as String] = grant['url'] as String;
    }
    if (result.length != assetIds.length) throw StateError('Original access unavailable');
    final int balance = reply['chargedCoins'] == 0 ? await _confirmedBalance(granted, owner) : granted;
    CoinsService.instance.applyServerBalance(balance, ownerId: owner);
    _refreshFreeSaves(reply);
    return {...local, ...result};
  }

  /// Reads the free-save count again after a grant that used one. The reply can be a replay, so it is never counted here.
  void _refreshFreeSaves(Map<String, dynamic> reply) {
    if (!const <Object?>{'grace', 'daily', 'mixed'}.contains(reply['basis'])) return;
    _refreshEconomy();
  }

  void _refreshEconomy() {
    unawaited(
      CoinsService.instance.refreshBalance().catchError((Object error, StackTrace stackTrace) {
        logger.w('Could not refresh the free saves', error: error, stackTrace: stackTrace);
        return app_state.prismUser.coins;
      }),
    );
  }

  int _grantBalance(Map<String, dynamic> reply) {
    final balance = reply['currentBalance'];
    if (balance is! num || !balance.isFinite || balance < 0 || balance != balance.truncate()) {
      throw StateError('Original access unavailable');
    }
    return balance.toInt();
  }

  Future<void> completePair(List<String> assetIds, {String? owner}) async {
    for (final id in {...assetIds, if (assetIds.length > 1) _pairId(assetIds)}) {
      await complete(owner: owner, wallpaperId: id, action: OriginalAccessAction.set);
    }
  }

  static Future<Map<String, dynamic>> _resolve(Map<String, dynamic> input) async {
    final result = await appFunctions
        .httpsCallable('resolveOriginalAccess', options: HttpsCallableOptions(timeout: _resolveTimeout))
        .call<Map<String, dynamic>>(input);
    return result.data;
  }

  /// Wakes `resolveOriginalAccess` before an action tap. OPTIONS starts the server but never runs the handler.
  /// Sends no account or wall data and never throws. One request at a time; a failed one may run again on the next wall.
  /// Skipped when offline or on a constrained (e.g. 3G) connection so warm-up never competes with image transfers.
  Future<void> warmUp({
    required String url,
    required String? wallpaperId,
    required WallpaperSource? wallpaperSource,
  }) async {
    if (!app_state.prismUser.loggedIn || !requiresGrant(url, wallpaperId, wallpaperSource)) return;
    if (isKnownOfflineSync() || NetworkQualityMonitor.instance.current != NetworkQuality.normal) return;
    final DateTime now = _now();
    final DateTime? last = _warmedAt;
    if (last != null && now.difference(last) < _warmUpInterval) return;
    try {
      final String? project = _projectId();
      // Both emulator setups refuse any other project, so a QA run never reaches production.
      if (project == null || project == 'demo-prism') return;
      _warmedAt = now;
      final http.StreamedResponse response = await PrismHttpClient.client.send(
        http.AbortableRequest(
          'OPTIONS',
          Uri.https('$appFunctionsRegion-$project.cloudfunctions.net', '/resolveOriginalAccess'),
          abortTrigger: Future<void>.delayed(_warmUpTimeout),
        ),
      );
      await response.stream.drain<void>();
      if (response.statusCode ~/ 100 == 2) return;
    } catch (_) {}
    _warmedAt = null;
  }

  /// True when [url] is the full url `unlockDrop` gave this account for Prism Drop wall [id]. That wall stays
  /// unreviewed and unprotected until its Drop is released, so neither the canonical lookup nor a grant can serve it.
  static bool isUnlockedDropUrl(String url, String? id, WallpaperSource? source) =>
      source == WallpaperSource.prism &&
      id != null &&
      url.isNotEmpty &&
      CoinsService.instance.currentDropUnlocks[id]?.url == url;

  /// Prism Place wall ids. The wall is a public server render, not a walls doc, so it has no grant or catalog entry.
  static const String placeWallIdPrefix = 'placewall:';

  static bool isPlaceWall(String? id, WallpaperSource? source) =>
      source == WallpaperSource.prism && (id?.startsWith(placeWallIdPrefix) ?? false);

  /// True for walls whose full url is served without a grant: an unlocked Drop wall or a Prism Place wall.
  static bool isGrantFree(String url, String? id, WallpaperSource? source) =>
      isUnlockedDropUrl(url, id, source) || isPlaceWall(id, source);

  static bool requiresGrant(String url, String? id, WallpaperSource? source, {bool desktop = false}) =>
      source == WallpaperSource.prism &&
      (desktop || (!(id != null && BundledWallpapers.isStarterIdentity(id, source!)) && !isGrantFree(url, id, source)));

  /// [isActive] is read last, right before the request that can charge. False throws and sends nothing.
  Future<String> resolve({
    required String url,
    required String? wallpaperId,
    required WallpaperSource? wallpaperSource,
    required OriginalAccessAction action,
    String? requestId,
    int? maxCoins,
    bool desktop = false,
    String? desktopVersion,
    bool Function()? isActive,
  }) async {
    final scheme = Uri.tryParse(url.trim())?.scheme.toLowerCase();
    if ((wallpaperSource == null ||
            wallpaperSource == WallpaperSource.unknown ||
            wallpaperSource == WallpaperSource.downloaded) &&
        (scheme == 'https' || scheme == 'http')) {
      throw StateError('Wallpaper source unavailable');
    }
    if (!requiresGrant(url, wallpaperId, wallpaperSource, desktop: desktop)) return url;
    final owner = _owner();
    if (owner.isEmpty || wallpaperId == null || wallpaperId.trim().isEmpty) {
      throw StateError('Original access unavailable');
    }
    final key = grantKey(wallpaperId, desktop: desktop, desktopVersion: desktopVersion);
    if (!desktop) {
      final local = await _acquiredLocal(wallpaperId);
      if (local != null) return local;
    }
    final bool hadDeadline = _hasDeadline(owner, key, action);
    final stableRequestId = await _requestId(owner, key, action, requestId, renewExpired: maxCoins == 0);
    if (_owner() != owner) throw StateError('Original access unavailable');
    if (!(isActive?.call() ?? true)) await _cancel(owner, key, action, hadDeadline: hadDeadline);
    final reply = await _callForOperation(
      {
        'assetId': wallpaperId,
        'action': action.name,
        'requestId': stableRequestId,
        if (maxCoins != null) 'maxCoins': maxCoins,
        if (desktop) 'variant': 'desktop',
      },
      owner,
      key,
      action,
    );
    if (_owner() != owner) throw StateError('Original access unavailable');
    if (reply['status'] == 'creator_locked') {
      _clearStaleCreatorUnlock(reply, owner: owner, requestedIds: <String>[wallpaperId]);
      await complete(owner: owner, wallpaperId: key, action: action);
      if (_owner() != owner) throw StateError('Original access unavailable');
    }
    _throwIfCreatorLocked(reply);
    if (reply['status'] == 'insufficient_balance' || reply['status'] == 'price_changed') {
      await complete(owner: owner, wallpaperId: key, action: action);
      if (reply['status'] == 'price_changed' && (isActive?.call() ?? true)) _refreshEconomy();
      throw OriginalAccessInsufficientBalance(
        (reply['requiredCoins'] as num).toInt(),
        await _confirmedBalance(reply['currentBalance'] as num, owner),
      );
    }
    final grantedUrl = reply['url'];
    final int granted = _grantBalance(reply);
    final expiresAt = reply['expiresAt'];
    final uri = grantedUrl is String ? Uri.tryParse(grantedUrl) : null;
    if (_owner() != owner ||
        reply['status'] != 'granted' ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        expiresAt is! num ||
        expiresAt <= _now().millisecondsSinceEpoch) {
      throw StateError('Original access unavailable');
    }
    final int balance = reply['chargedCoins'] == 0 ? await _confirmedBalance(granted, owner) : granted;
    CoinsService.instance.applyServerBalance(balance, ownerId: owner);
    _refreshFreeSaves(reply);
    return grantedUrl as String;
  }
}
