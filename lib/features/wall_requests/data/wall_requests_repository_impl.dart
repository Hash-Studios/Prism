import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/domain/repositories/wall_requests_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Who the rows are for. The server leaves out the requests of people this viewer blocked.
typedef WallRequestsScope = ({String viewer, BlockedCreators blocked});

@LazySingleton(as: WallRequestsRepository)
class WallRequestsRepositoryImpl implements WallRequestsRepository {
  WallRequestsRepositoryImpl({@ignoreParam DurableJsonStore? store})
    : _call = _callable,
      _clock = DateTime.now,
      _store = store ?? DurableJsonStore('wall_requests_snapshots');

  @visibleForTesting
  WallRequestsRepositoryImpl.withCaller(this._call, {DateTime Function()? clock, DurableJsonStore? store})
    : _clock = clock ?? DateTime.now,
      _store = store;

  static const Duration cacheTtl = Duration(minutes: 2);

  final Future<Object?> Function(String name, Map<String, Object?> data) _call;
  final DateTime Function() _clock;
  final DurableJsonStore? _store;
  final Map<String, _CachedWallRequests> _cache = <String, _CachedWallRequests>{};
  final Map<String, ({WallRequestsScope scope, Future<List<WallRequest>> rows})> _inFlight =
      <String, ({WallRequestsScope scope, Future<List<WallRequest>> rows})>{};

  String get _viewerUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  UserBlockRepository? get _blocks => getIt.isRegistered<UserBlockRepository>() ? getIt<UserBlockRepository>() : null;

  static final KnownBlockedCreators _guestBlocks = KnownBlockedCreators(const <String>[]);
  WallRequestsScope get cacheScope {
    final String viewer = _viewerUid;
    return (
      viewer: viewer,
      blocked: viewer.isEmpty ? _guestBlocks : _blocks?.blockedCreators ?? const UnknownBlockedCreators(),
    );
  }

  Stream<BlockedCreators>? watchBlockedCreators() => _blocks?.watchBlockedCreators();

  // Request rows intentionally omit requester UIDs. They cannot be safely filtered against local blocks.
  static bool _canUseCachedRows(BlockedCreators blocked) => blocked is KnownBlockedCreators && blocked.uids.isEmpty;

  final Map<String, int> _generations = <String, int>{};
  final Map<String, Future<void>> _cacheWrites = <String, Future<void>>{};

  int _hideGeneration = 0;
  Future<void>? _hideWrite;

  (int, int) _generation(String viewer) => (_generations[viewer] ?? 0, _hideGeneration);

  Future<void>? _pendingWrite(String viewer) => _cacheWrites[viewer] ?? _hideWrite;

  Future<void> _mutateCache(String viewer, Future<void> Function() update) {
    // Older reads may finish for their callers but cannot write over this mutation.
    _generations[viewer] = (_generations[viewer] ?? 0) + 1;
    for (final WallRequestTab tab in WallRequestTab.values) {
      _inFlight.remove('$viewer|${tab.wire}');
    }
    late final Future<void> write;
    write = (_pendingWrite(viewer) ?? Future<void>.value()).then((_) => update()).whenComplete(() {
      if (identical(_cacheWrites[viewer], write)) _cacheWrites.remove(viewer);
    });
    _cacheWrites[viewer] = write;
    return write;
  }

  Future<void> _invalidateAll(String viewer) => _mutateCache(viewer, () async {
    final List<String> keys = [for (final WallRequestTab tab in WallRequestTab.values) '$viewer|${tab.wire}'];
    for (final String key in keys) {
      _cache.remove(key);
    }
    try {
      await _store?.deleteBatch(keys.map((key) => 'tab:$key'));
    } on Object {
      // The server mutation succeeded even if local storage is unavailable.
    }
  });

  Future<void> _patchVoteInCache(String viewer, String requestId, {required bool vote, required int voteCount}) =>
      _mutateCache(
        viewer,
        () => Future.wait<void>(
          WallRequestTab.values.map((tab) async {
            final String key = '$viewer|${tab.wire}';
            final _CachedWallRequests? mem = _cache[key];
            final List<WallRequest>? rows = mem?.requests ?? (await _readDiskTab(key))?.requests;
            if (rows == null || !rows.any((request) => request.id == requestId)) return;
            final List<WallRequest> patched = [
              for (final WallRequest row in rows)
                if (row.id == requestId) row.copyWith(voted: vote, voteCount: voteCount) else row,
            ];
            if (tab == WallRequestTab.top) {
              patched.sort((a, b) => b.voteCount.compareTo(a.voteCount));
            }
            // Clear the hash so the next refresh revalidates the server's ordering.
            _cache[key] = _CachedWallRequests(requests: patched, cachedAt: mem?.cachedAt);
            await _writeDiskTab(key, patched);
          }),
        ),
      );

  Future<List<WallRequest>?> readCached(WallRequestTab tab) async {
    final scope = cacheScope;
    if (!_canUseCachedRows(scope.blocked)) return null;
    final String viewer = scope.viewer;
    final Future<void>? pendingWrite = _pendingWrite(viewer);
    if (pendingWrite != null) await pendingWrite;
    if (cacheScope != scope || _pendingWrite(viewer) != null) return null;
    final String key = '$viewer|${tab.wire}';
    final generation = _generation(viewer);
    final List<WallRequest>? rows = _cache[key]?.requests ?? (await _readDiskTab(key))?.requests;
    return cacheScope == scope && _generation(viewer) == generation ? rows : null;
  }

  static Future<Object?> _callable(String name, Map<String, Object?> data) async {
    final cf.HttpsCallableResult<Object?> result = await appFunctions
        .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 15)))
        .call<Object?>(data);
    return result.data;
  }

  @override
  Future<List<WallRequest>> list(WallRequestTab tab, {bool forceRefresh = false}) {
    final scope = cacheScope;
    final String viewer = scope.viewer;
    final Future<void>? pendingWrite = _pendingWrite(viewer);
    if (pendingWrite != null) {
      return pendingWrite.then((_) {
        if (_viewerUid != viewer) throw const WallRequestException(WallRequestError.signedOut);
        return list(tab, forceRefresh: forceRefresh);
      });
    }
    final String key = '$viewer|${tab.wire}';
    final DateTime now = _clock();
    if (!forceRefresh && _canUseCachedRows(scope.blocked)) {
      final _CachedWallRequests? cached = _cache[key];
      if (cached != null && cached.cachedAt != null && now.difference(cached.cachedAt!) <= cacheTtl) {
        return Future<List<WallRequest>>.value(cached.requests);
      }
    }
    // A call for an older block list always fails, so it cannot answer this one.
    final existing = _inFlight[key];
    if (existing != null && existing.scope == scope) return existing.rows;

    late final Future<List<WallRequest>> request;
    request = _listRemote(tab: tab, scope: scope, key: key, generation: _generation(viewer)).whenComplete(() {
      if (identical(_inFlight[key]?.rows, request)) {
        _inFlight.remove(key);
      }
    });
    _inFlight[key] = (scope: scope, rows: request);
    return request;
  }

  Future<List<WallRequest>> _listRemote({
    required WallRequestTab tab,
    required WallRequestsScope scope,
    required String key,
    required (int, int) generation,
  }) async {
    final String viewer = scope.viewer;
    final bool canUseCache = _canUseCachedRows(scope.blocked);
    final _CachedWallRequests? priorMem = canUseCache ? _cache[key] : null;
    final _DiskWallRequests? priorDisk = canUseCache && priorMem == null ? await _readDiskTab(key) : null;
    if (cacheScope != scope) throw const WallRequestException(WallRequestError.unknown);
    final List<WallRequest>? priorRequests = priorMem?.requests ?? priorDisk?.requests;
    final String? priorHash = priorMem?.hash ?? priorDisk?.hash;

    final Map<String, Object?> body;
    try {
      body = _asMap(
        await _call('listWallRequests', <String, Object?>{
          'tab': tab.wire,
          if (priorHash != null && priorRequests != null) 'ifHash': priorHash,
        }),
      );
    } on cf.FirebaseFunctionsException catch (e) {
      if (_isTransientFunctionsCode(e.code) && priorRequests != null && cacheScope == scope) {
        return priorRequests;
      }
      throw WallRequestException(_errorFor(e));
    } on TimeoutException {
      if (priorRequests != null && cacheScope == scope) return priorRequests;
      throw const WallRequestException(WallRequestError.unknown);
    } on SocketException {
      if (priorRequests != null && cacheScope == scope) return priorRequests;
      throw const WallRequestException(WallRequestError.unknown);
    } on WallRequestException {
      rethrow;
    } catch (_) {
      throw const WallRequestException(WallRequestError.unknown);
    }

    if (cacheScope != scope) throw const WallRequestException(WallRequestError.unknown);
    final String? responseHash = body['hash'] as String?;
    if (body['notModified'] == true && priorRequests != null) {
      if (canUseCache && _generation(viewer) == generation) {
        _cache[key] = _CachedWallRequests(requests: priorRequests, cachedAt: _clock(), hash: responseHash ?? priorHash);
      }
      return priorRequests;
    }

    final Object? requests = body['requests'];
    if (requests is! List<Object?>) throw const WallRequestException(WallRequestError.unknown);
    final List<WallRequest> parsed = requests
        .map((Object? item) => WallRequest.fromMap(_asMap(item)))
        .toList(growable: false);
    if (canUseCache && _generation(viewer) == generation) {
      _cache[key] = _CachedWallRequests(requests: parsed, cachedAt: _clock(), hash: responseHash);
      unawaited(_writeDiskTab(key, parsed, hash: responseHash));
    }
    return parsed;
  }

  @override
  Future<CreateWallRequestResult> create({required String text, required List<String> tags, bool force = false}) async {
    final String viewer = _viewerUid;
    final Map<String, Object?> body = _asMap(
      await _invoke('createWallRequest', <String, Object?>{'text': text, 'tags': tags, 'force': force}),
    );
    final WallRequest request = WallRequest.fromMap(_asMap(body['request']));
    final CreateWallRequestResult result = switch (body['status']) {
      'created' => WallRequestCreated(request),
      'duplicate' => WallRequestDuplicate(request, exact: body['exact'] == true),
      _ => throw const WallRequestException(WallRequestError.unknown),
    };
    if (result is WallRequestCreated) {
      await _invalidateAll(viewer);
    }
    return result;
  }

  @override
  Future<int> setVote(String requestId, {required bool vote}) async {
    final String viewer = _viewerUid;
    final Map<String, Object?> body = _asMap(
      await _invoke('setWallRequestVote', <String, Object?>{'requestId': requestId, 'vote': vote}),
    );
    final Object? count = body['voteCount'];
    if (count is! num) throw const WallRequestException(WallRequestError.unknown);
    final int nextCount = count.toInt();
    await _patchVoteInCache(viewer, requestId, vote: vote, voteCount: nextCount);
    return nextCount;
  }

  @override
  Future<void> setHidden(String requestId, {required bool hidden}) async {
    final String viewer = _viewerUid;
    await _invoke('setWallRequestHidden', <String, Object?>{'requestId': requestId, 'hidden': hidden});
    if (hidden) {
      await _invalidateEveryViewer();
    } else {
      await _invalidateAll(viewer);
    }
  }

  Future<void> _invalidateEveryViewer() {
    _hideGeneration++;
    _inFlight.clear();
    final pending = [?_hideWrite, ..._cacheWrites.values];
    _cacheWrites.clear();
    late final Future<void> write;
    write = Future.wait(pending)
        .then((_) async {
          _cache.clear();
          try {
            await _store?.clear();
          } on Object {
            // The server mutation succeeded even if local storage is unavailable.
          }
        })
        .whenComplete(() {
          if (identical(_hideWrite, write)) _hideWrite = null;
        });
    _hideWrite = write;
    return write;
  }

  Future<Object?> _invoke(String name, Map<String, Object?> data) async {
    try {
      return await _call(name, data);
    } on cf.FirebaseFunctionsException catch (e) {
      throw WallRequestException(_errorFor(e));
    } on WallRequestException {
      rethrow;
    } catch (_) {
      throw const WallRequestException(WallRequestError.unknown);
    }
  }

  static bool _isTransientFunctionsCode(String code) => const <String>{
    'unavailable',
    'deadline-exceeded',
    'network-request-failed',
    'internal',
    'resource-exhausted',
  }.contains(code);

  WallRequestError _errorFor(cf.FirebaseFunctionsException e) => switch (e.code) {
    'unauthenticated' => WallRequestError.signedOut,
    'invalid-argument' => WallRequestError.textRejected,
    'resource-exhausted' => WallRequestError.dailyLimit,
    'failed-precondition' when e.message == 'own-request' => WallRequestError.ownRequest,
    'failed-precondition' when e.message == 'request-closed' => WallRequestError.closed,
    'failed-precondition' when e.message == 'account-too-new' => WallRequestError.accountTooNew,
    'not-found' => WallRequestError.missing,
    _ => WallRequestError.unknown,
  };

  Future<void> _writeDiskTab(String key, List<WallRequest> requests, {String? hash}) async {
    final DurableJsonStore? store = _store;
    if (store == null) return;
    try {
      await store.write('tab:$key', <String, Object?>{
        if (hash != null) 'hash': hash,
        'requests': requests.map(_encodeRequest).toList(growable: false),
      });
    } on Object {}
  }

  Future<_DiskWallRequests?> _readDiskTab(String key) async {
    final DurableJsonStore? store = _store;
    if (store == null) return null;
    try {
      final Map<String, Object?>? saved = await store.read('tab:$key');
      final Object? raw = saved?['requests'];
      if (raw is! List) return null;
      final List<WallRequest> parsed = <WallRequest>[
        for (final Object? item in raw)
          if (item is Map) WallRequest.fromMap(Map<String, Object?>.from(item)),
      ];
      return _DiskWallRequests(requests: parsed, hash: saved?['hash'] as String?);
    } on Object {
      return null;
    }
  }

  static Map<String, Object?> _encodeRequest(WallRequest r) => <String, Object?>{
    'id': r.id,
    'text': r.text,
    'tags': r.tags,
    'voteCount': r.voteCount,
    'status': r.status == WallRequestStatus.filled ? 'filled' : 'open',
    'createdAtMs': r.createdAt.millisecondsSinceEpoch,
    'requesterName': r.requesterName,
    'requesterPhoto': r.requesterPhoto,
    'mine': r.mine,
    'voted': r.voted,
    'hidden': r.hidden,
    'filledWallId': r.filledWallId,
    'filledWallThumb': r.filledWallThumb,
    'filledBy': switch (r.filledBy) {
      WallRequestFiller.creator => 'creator',
      WallRequestFiller.studio => 'studio',
      null => '',
    },
    'filledAtMs': r.filledAt?.millisecondsSinceEpoch ?? 0,
  };

  /// A response that is not a map is a malformed reply, so it maps to unknown. Nested maps and lists are converted too.
  Map<String, Object?> _asMap(Object? value) {
    if (value is! Map<Object?, Object?>) throw const WallRequestException(WallRequestError.unknown);
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key case final String key) key: _plain(entry.value),
    };
  }

  Object? _plain(Object? value) => switch (value) {
    Map<Object?, Object?>() => _asMap(value),
    List<Object?>() => value.map(_plain).toList(growable: false),
    _ => value,
  };
}

class _CachedWallRequests {
  const _CachedWallRequests({required this.requests, required this.cachedAt, this.hash});

  final List<WallRequest> requests;
  final DateTime? cachedAt;
  final String? hash;
}

class _DiskWallRequests {
  const _DiskWallRequests({required this.requests, this.hash});

  final List<WallRequest> requests;
  final String? hash;
}
