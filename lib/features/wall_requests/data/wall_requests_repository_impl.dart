import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/wall_requests/domain/entities/wall_request.dart';
import 'package:Prism/features/wall_requests/domain/repositories/wall_requests_repository.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: WallRequestsRepository)
class WallRequestsRepositoryImpl implements WallRequestsRepository {
  WallRequestsRepositoryImpl() : _call = _callable, _now = DateTime.now;

  @visibleForTesting
  WallRequestsRepositoryImpl.withCaller(this._call, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const Duration cacheTtl = Duration(seconds: 60);

  final Future<Object?> Function(String name, Map<String, Object?> data) _call;
  final DateTime Function() _now;
  final Map<WallRequestTab, ({List<WallRequest> items, DateTime fetchedAt})> _listCache =
      <WallRequestTab, ({List<WallRequest> items, DateTime fetchedAt})>{};
  String _cacheOwner = '';

  static Future<Object?> _callable(String name, Map<String, Object?> data) async {
    final cf.HttpsCallableResult<Object?> result = await appFunctions
        .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 15)))
        .call<Object?>(data);
    return result.data;
  }

  String _currentOwner() => app_state.prismUser.loggedIn ? app_state.prismUser.id : '';

  void _syncCacheOwner() {
    final String owner = _currentOwner();
    if (owner != _cacheOwner) {
      _listCache.clear();
      _cacheOwner = owner;
    }
  }

  void _patchCachedRequest(String requestId, WallRequest Function(WallRequest) update) {
    _syncCacheOwner();
    for (final WallRequestTab tab in _listCache.keys.toList(growable: false)) {
      final ({List<WallRequest> items, DateTime fetchedAt})? entry = _listCache[tab];
      if (entry == null) continue;
      final int index = entry.items.indexWhere((WallRequest r) => r.id == requestId);
      if (index == -1) continue;
      final List<WallRequest> next = List<WallRequest>.of(entry.items);
      next[index] = update(next[index]);
      _listCache[tab] = (items: List<WallRequest>.unmodifiable(next), fetchedAt: entry.fetchedAt);
    }
  }

  void _insertCreatedIntoCache(WallRequest request) {
    _syncCacheOwner();
    final ({List<WallRequest> items, DateTime fetchedAt})? newest = _listCache[WallRequestTab.newest];
    if (newest != null) {
      final List<WallRequest> without = newest.items.where((WallRequest r) => r.id != request.id).toList();
      _listCache[WallRequestTab.newest] = (
        items: List<WallRequest>.unmodifiable(<WallRequest>[request, ...without]),
        fetchedAt: newest.fetchedAt,
      );
    }
    final ({List<WallRequest> items, DateTime fetchedAt})? top = _listCache[WallRequestTab.top];
    if (top != null) {
      final List<WallRequest> next = top.items.where((WallRequest r) => r.id != request.id).toList();
      if (request.status == WallRequestStatus.open && !request.hidden) {
        final int insertAt = next.indexWhere((WallRequest r) => r.voteCount <= request.voteCount);
        if (insertAt == -1) {
          next.add(request);
        } else {
          next.insert(insertAt, request);
        }
      }
      _listCache[WallRequestTab.top] = (items: List<WallRequest>.unmodifiable(next), fetchedAt: top.fetchedAt);
    }
  }

  @override
  Future<List<WallRequest>> list(WallRequestTab tab, {bool forceRefresh = false}) async {
    _syncCacheOwner();
    final DateTime now = _now();
    if (!forceRefresh) {
      final ({List<WallRequest> items, DateTime fetchedAt})? cached = _listCache[tab];
      if (cached != null && now.difference(cached.fetchedAt) < cacheTtl) {
        return cached.items;
      }
    }
    final String ownerAtStart = _cacheOwner;
    final Map<String, Object?> body = _asMap(await _invoke('listWallRequests', <String, Object?>{'tab': tab.wire}));
    final Object? requests = body['requests'];
    if (requests is! List<Object?>) throw const WallRequestException(WallRequestError.unknown);
    final List<WallRequest> parsed = List<WallRequest>.unmodifiable(
      requests.map((Object? item) => WallRequest.fromMap(_asMap(item))),
    );
    if (_currentOwner() == ownerAtStart) {
      _cacheOwner = ownerAtStart;
      _listCache[tab] = (items: parsed, fetchedAt: _now());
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
      _insertCreatedIntoCache(request);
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
    _patchCachedRequest(requestId, (WallRequest r) => r.copyWith(voted: vote, voteCount: nextCount));
    return nextCount;
  }

  @override
  Future<void> setHidden(String requestId, {required bool hidden}) async {
    await _invoke('setWallRequestHidden', <String, Object?>{'requestId': requestId, 'hidden': hidden});
    _patchCachedRequest(requestId, (WallRequest r) => r.copyWith(hidden: hidden));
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
