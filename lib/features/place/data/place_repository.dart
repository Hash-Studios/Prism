import 'dart:async';

import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

typedef PlaceCaller = Future<Object?> Function(String name, Map<String, Object?> data);

/// Reads Prism Place from Firestore. Every write goes through the Place callables.
@lazySingleton
class PlaceRepository {
  PlaceRepository(this._client, {@ignoreParam DurableJsonStore? snapshots, @ignoreParam DateTime Function()? clock})
    : _call = _callable,
      _snapshots = snapshots ?? DurableJsonStore('place_canvas_snapshots'),
      _clock = clock ?? DateTime.now;

  @visibleForTesting
  PlaceRepository.withCaller(this._client, this._call, {DurableJsonStore? snapshots, DateTime Function()? clock})
    : _snapshots = snapshots ?? DurableJsonStore('place_canvas_snapshots'),
      _clock = clock ?? DateTime.now;

  static const int _latestCacheWindowMs = 5 * 60 * 1000;
  static const String _latestSnapshotKey = 'v1::latest';
  static const String _latestFrozenSnapshotKey = 'v1::latest_frozen';

  final FirestoreClient _client;
  final PlaceCaller _call;
  final DurableJsonStore _snapshots;
  final DateTime Function() _clock;

  static Future<Object?> _callable(String name, Map<String, Object?> data) async =>
      (await appFunctions
              .httpsCallable(name, options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 20)))
              .call<Object?>(data))
          .data;

  /// The newest canvas, open or frozen, or null when there has never been one.
  Future<PlaceCanvas?> latest() async {
    try {
      PlaceCanvas? canvas = await _queryLatest(
        cachePolicy: FirestoreCachePolicy.diskFirst,
        dedupeWindowMs: _latestCacheWindowMs,
      );
      if (canvas == null) {
        // Offline, or before the first canvas was cached, an empty answer does not mean that there is no canvas.
        canvas = await _queryLatest(cachePolicy: FirestoreCachePolicy.serverOnly, dedupeWindowMs: 0);
      } else if (!_clock().isBefore(canvas.endsAt)) {
        // After its end time a saved canvas can hide the final wall or the next open week, so ask the server.
        try {
          canvas = await _queryLatest(cachePolicy: FirestoreCachePolicy.serverOnly, dedupeWindowMs: 0);
        } catch (_) {
          // Keep the last known canvas when offline past endsAt.
        }
      }
      await _persistCanvasSnapshot(_latestSnapshotKey, canvas);
      return canvas;
    } catch (_) {
      final PlaceCanvas? cached = await _readCanvasSnapshot(_latestSnapshotKey);
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<PlaceCanvas?> _queryLatest({required FirestoreCachePolicy cachePolicy, required int dedupeWindowMs}) async {
    final List<PlaceCanvas?> rows = await _client.query<PlaceCanvas?>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.placeCanvases,
        sourceTag: 'place.latest',
        orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'endsAt', descending: true)],
        limit: 1,
        cachePolicy: cachePolicy,
        dedupeWindowMs: dedupeWindowMs,
      ),
      PlaceCanvas.fromMap,
    );
    return rows.nonNulls.firstOrNull;
  }

  /// The newest canvas as the server has it now. It throws when the server cannot be read.
  Future<PlaceCanvas?> latestFromServer() async {
    final PlaceCanvas? canvas = await _queryLatest(cachePolicy: FirestoreCachePolicy.serverOnly, dedupeWindowMs: 0);
    await _persistCanvasSnapshot(_latestSnapshotKey, canvas);
    return canvas;
  }

  /// One week's canvas, or null when it does not exist.
  Future<PlaceCanvas?> canvasForWeek(String weekKey) => _client.getById<PlaceCanvas?>(
    FirebaseCollections.placeCanvases,
    weekKey,
    PlaceCanvas.fromMap,
    // Not cache-first: a saved copy can still say open after the freeze, or miss a takedown.
    sourceTag: 'place.canvas',
  );

  /// The newest frozen canvas, even when the next week is already open. Its screens read it once and have no later
  /// re-check, so it comes from the server, and from disk only when that fails.
  Future<PlaceCanvas?> latestFrozen() async {
    try {
      final List<PlaceCanvas?> rows = await _client.query<PlaceCanvas?>(
        const FirestoreQuerySpec(
          collection: FirebaseCollections.placeCanvases,
          sourceTag: 'place.latest_frozen',
          filters: <FirestoreFilter>[
            FirestoreFilter(field: 'status', op: FirestoreFilterOp.isEqualTo, value: 'frozen'),
          ],
          orderBy: <FirestoreOrderBy>[FirestoreOrderBy(field: 'endsAt', descending: true)],
          limit: 1,
          cachePolicy: FirestoreCachePolicy.serverOnly,
        ),
        PlaceCanvas.fromMap,
      );
      final PlaceCanvas? canvas = rows.nonNulls.firstOrNull;
      await _persistCanvasSnapshot(_latestFrozenSnapshotKey, canvas);
      return canvas;
    } catch (_) {
      final PlaceCanvas? cached = await _readCanvasSnapshot(_latestFrozenSnapshotKey);
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Waits only for a removal, so the next read cannot restore a canvas that was taken down.
  Future<void> _persistCanvasSnapshot(String key, PlaceCanvas? canvas) async {
    if (canvas == null) {
      unawaited(_snapshots.delete(key).catchError((Object _) {}));
      return;
    }
    if (canvas.status == PlaceStatus.removed) {
      // An earlier read can still have it as open in memory.
      _client.invalidateQueryCache(collection: FirebaseCollections.placeCanvases);
      await _forgetRemovedCanvas(canvas.weekKey);
      return;
    }
    unawaited(
      _snapshots
          .write(key, <String, Object?>{
            'weekKey': canvas.weekKey,
            'status': canvas.status.name,
            'startsAt': canvas.startsAt.millisecondsSinceEpoch,
            'endsAt': canvas.endsAt.millisecondsSinceEpoch,
            if (canvas.finalPixels != null) 'final': canvas.finalPixels,
            'wallUrl': canvas.wallUrl,
            'thumbUrl': canvas.thumbUrl,
            'contributors': canvas.contributors,
            'placements': canvas.placements,
          })
          .catchError((Object _) {}),
    );
  }

  /// A canvas that was taken down must not come back from the other saved copy.
  Future<void> _forgetRemovedCanvas(String weekKey) async {
    try {
      for (final String key in const <String>[_latestSnapshotKey, _latestFrozenSnapshotKey]) {
        if ((await _snapshots.read(key))?['weekKey'] == weekKey) await _snapshots.delete(key);
      }
    } catch (_) {
      // Best-effort, like the snapshots themselves.
    }
  }

  Future<PlaceCanvas?> _readCanvasSnapshot(String key) async {
    try {
      final Map<String, Object?>? saved = await _snapshots.read(key);
      if (saved == null) return null;
      final Object? weekKey = saved['weekKey'];
      if (weekKey is! String || weekKey.isEmpty) return null;
      return PlaceCanvas.fromMap(Map<String, dynamic>.from(saved), weekKey);
    } catch (_) {
      return null;
    }
  }

  /// The 15 chunks of an open canvas, live: chunk index -> palette indices. One query listener.
  Stream<Map<int, Uint8List>> watchChunks(String weekKey) => _client
      .watchQuery<(int, Uint8List)?>(
        FirestoreQuerySpec(
          collection: FirebaseCollections.placeChunks(weekKey),
          sourceTag: 'place.chunks',
          isStream: true,
        ),
        (Map<String, dynamic> data, String id) {
          final int? index = int.tryParse(id);
          if (index == null || index < 0 || index >= placeChunkCount) return null;
          return (index, decodePlaceChunk(data['base'], data['d']));
        },
      )
      .map(
        (List<(int, Uint8List)?> rows) => <int, Uint8List>{
          for (final (int, Uint8List) row in rows.nonNulls) row.$1: row.$2,
        },
      );

  /// When [uid] may place next on [weekKey], or null with no placement yet.
  Future<DateTime?> nextAt(String weekKey, String uid) async {
    final int? ms = await _client.getById<int?>(
      FirebaseCollections.placeUsers,
      '${weekKey}_$uid',
      (Map<String, dynamic> data, String _) => data['nextAtMs'] is num ? (data['nextAtMs'] as num).toInt() : null,
      sourceTag: 'place.me',
    );
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Function error codes that mean the call may not have reached the server, or not finished there.
  static const Set<String> _noAnswerCodes = <String>{
    'unavailable',
    'deadline-exceeded',
    'internal',
    'unknown',
    'cancelled',
    'aborted',
    'data-loss',
  };

  /// [weekKey] is the canvas the user saw when they tapped. The server refuses the pixel when that week has ended.
  Future<PlaceResult> place({
    required int x,
    required int y,
    required int colour,
    required String requestId,
    required String weekKey,
  }) async {
    final Object? raw;
    try {
      raw = await _call('placePixel', <String, Object?>{
        'x': x,
        'y': y,
        'colour': colour,
        'requestId': requestId,
        'weekKey': weekKey,
      });
    } on cf.FirebaseFunctionsException catch (e) {
      return PlaceRefused(
        e.code == 'unauthenticated'
            ? PlaceRefusal.guest
            : _noAnswerCodes.contains(e.code)
            ? PlaceRefusal.unconfirmed
            : PlaceRefusal.failed,
      );
    } catch (_) {
      return const PlaceRefused(PlaceRefusal.unconfirmed);
    }
    if (raw is! Map) return const PlaceRefused(PlaceRefusal.unconfirmed);
    final Object? next = raw['nextAtMs'];
    final DateTime? nextAt = next is num ? DateTime.fromMillisecondsSinceEpoch(next.toInt()) : null;
    if (raw['ok'] == true && nextAt != null) {
      final Object? cooldown = raw['cooldownMs'];
      return PlacePlaced(nextAt, Duration(milliseconds: cooldown is num ? cooldown.toInt() : 180000));
    }
    return PlaceRefused(PlaceRefusal.fromWire(raw['reason']), nextAt: nextAt);
  }

  /// The caller's pixel indices (y * 90 + x) in a frozen canvas.
  Future<List<int>> findMyPixels(String weekKey) async {
    final Object? raw = await _call('findMyPlacePixels', <String, Object?>{'weekKey': weekKey});
    final Object? pixels = raw is Map ? raw['pixels'] : null;
    return pixels is List ? pixels.whereType<num>().map((num n) => n.toInt()).toList() : const <int>[];
  }

  /// Admin only. Returns how many pixels changed.
  Future<int> rollback({
    required String weekKey,
    required int x0,
    required int y0,
    required int x1,
    required int y1,
    required int hoursAgo,
  }) async {
    final Object? raw = await _call('rollbackPlaceArea', <String, Object?>{
      'weekKey': weekKey,
      'x0': x0,
      'y0': y0,
      'x1': x1,
      'y1': y1,
      'hoursAgo': hoursAgo,
    });
    final Object? changed = raw is Map ? raw['changed'] : null;
    return changed is num ? changed.toInt() : 0;
  }
}
