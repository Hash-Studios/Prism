import 'dart:async';
import 'dart:io';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/domain/repositories/wall_requests_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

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
  final Map<String, Future<List<WallRequest>>> _inFlight = <String, Future<List<WallRequest>>>{};

  String get _viewerUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  int _generation = 0;

  /// A list read that started before a write must neither fill the cache nor be joined by a later read.
  void _invalidateAll() {
    _generation++;
    _cache.clear();
    _inFlight.clear();
    final DurableJsonStore? store = _store;
    if (store != null) {
      final String viewer = _viewerUid;
      for (final WallRequestTab tab in WallRequestTab.values) {
        unawaited(store.delete('tab:$viewer|${tab.wire}').catchError((Object _) {}));
      }
    }
  }

  /// Patches a single voted request across all cached tabs (memory + disk) without wiping every tab cache.
  void _patchVoteInCache(String requestId, {required bool vote, required int voteCount}) {
    _generation++;
    _inFlight.clear();
    final String viewer = _viewerUid;
    final String prefix = '$viewer|';
    final List<String> keys = _cache.keys.where((String k) => k.startsWith(prefix)).toList(growable: false);
    for (final String key in keys) {
      final _CachedWallRequests? existing = _cache[key];
      if (existing == null) continue;
      bool changed = false;
      final List<WallRequest> patched = existing.requests
          .map((WallRequest r) {
            if (r.id != requestId) return r;
            changed = true;
            return r.copyWith(voted: vote, voteCount: voteCount);
          })
          .toList(growable: false);
      if (!changed) continue;
      final List<WallRequest> ordered = key.endsWith('|${WallRequestTab.top.wire}')
          ? (List<WallRequest>.of(patched)..sort((WallRequest a, WallRequest b) => b.voteCount.compareTo(a.voteCount)))
          : patched;
      // Clear hash so the next TTL expiry revalidates cleanly against server ordering.
      _cache[key] = _CachedWallRequests(requests: ordered, cachedAt: existing.cachedAt);
      unawaited(_writeDiskTab(key, ordered, hash: null));
    }
  }

  Future<List<WallRequest>?> readCached(WallRequestTab tab) async {
    final String key = '$_viewerUid|${tab.wire}';
    final _CachedWallRequests? mem = _cache[key];
    if (mem != null) return mem.requests;
    return (await _readDiskTab(key))?.requests;
  }

  static Future<Object?> _callable(String name, Map<String, Object?> data) async {
    final cf.HttpsCallableResult<Object?> result = await appFunctions
        .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 15)))
        .call<Object?>(data);
    return result.data;
  }

  @override
  Future<List<WallRequest>> list(WallRequestTab tab, {bool forceRefresh = false}) {
    final String viewer = _viewerUid;
    final String key = '$viewer|${tab.wire}';
    final DateTime now = _clock();
    if (!forceRefresh) {
      final _CachedWallRequests? cached = _cache[key];
      if (cached != null && now.difference(cached.cachedAt) <= cacheTtl) {
        return Future<List<WallRequest>>.value(cached.requests);
      }
    }
    final Future<List<WallRequest>>? existing = _inFlight[key];
    if (existing != null) return existing;

    late final Future<List<WallRequest>> request;
    request = _listRemote(tab: tab, viewer: viewer, key: key, generation: _generation).whenComplete(() {
      if (identical(_inFlight[key], request)) {
        _inFlight.remove(key);
      }
    });
    _inFlight[key] = request;
    return request;
  }

  Future<List<WallRequest>> _listRemote({
    required WallRequestTab tab,
    required String viewer,
    required String key,
    required int generation,
  }) async {
    final _CachedWallRequests? priorMem = _cache[key];
    final _DiskWallRequests? priorDisk = priorMem == null ? await _readDiskTab(key) : null;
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
      if (_isTransientFunctionsCode(e.code) && priorRequests != null) {
        return priorRequests;
      }
      throw WallRequestException(_errorFor(e));
    } on TimeoutException {
      if (priorRequests != null) return priorRequests;
      throw const WallRequestException(WallRequestError.unknown);
    } on SocketException {
      if (priorRequests != null) return priorRequests;
      throw const WallRequestException(WallRequestError.unknown);
    } on WallRequestException {
      rethrow;
    } catch (_) {
      throw const WallRequestException(WallRequestError.unknown);
    }

    final String? responseHash = body['hash'] as String?;
    if (body['notModified'] == true && priorRequests != null) {
      if (_viewerUid == viewer && _generation == generation) {
        _cache[key] = _CachedWallRequests(requests: priorRequests, cachedAt: _clock(), hash: responseHash ?? priorHash);
      }
      return priorRequests;
    }

    final Object? requests = body['requests'];
    if (requests is! List<Object?>) throw const WallRequestException(WallRequestError.unknown);
    final List<WallRequest> parsed = requests
        .map((Object? item) => WallRequest.fromMap(_asMap(item)))
        .toList(growable: false);
    if (_viewerUid == viewer && _generation == generation) {
      _cache[key] = _CachedWallRequests(requests: parsed, cachedAt: _clock(), hash: responseHash);
      unawaited(_writeDiskTab(key, parsed, hash: responseHash));
    }
    return parsed;
  }

  @override
  Future<CreateWallRequestResult> create({required String text, required List<String> tags, bool force = false}) async {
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
      _invalidateAll();
    }
    return result;
  }

  @override
  Future<int> setVote(String requestId, {required bool vote}) async {
    final Map<String, Object?> body = _asMap(
      await _invoke('setWallRequestVote', <String, Object?>{'requestId': requestId, 'vote': vote}),
    );
    final Object? count = body['voteCount'];
    if (count is! num) throw const WallRequestException(WallRequestError.unknown);
    final int nextCount = count.toInt();
    _patchVoteInCache(requestId, vote: vote, voteCount: nextCount);
    return nextCount;
  }

  @override
  Future<void> setHidden(String requestId, {required bool hidden}) async {
    await _invoke('setWallRequestHidden', <String, Object?>{'requestId': requestId, 'hidden': hidden});
    _invalidateAll();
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
  final DateTime cachedAt;
  final String? hash;
}

class _DiskWallRequests {
  const _DiskWallRequests({required this.requests, this.hash});

  final List<WallRequest> requests;
  final String? hash;
}
