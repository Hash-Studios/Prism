import 'dart:async';

import 'package:Prism/core/firestore/converters/firestore_json_converters.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// Pure-Dart optimistic overlay and per-item serial write coordinator for admin moderation queues.
///
/// Updates local optimistic state (`hiddenIds` and field `patches`) synchronously before starting
/// any network I/O, serializes writes targeting the same document ID in FIFO order so rapid taps
/// never race in Firestore, and runs writes for distinct document IDs concurrently.
class OptimisticAdminQueue extends ChangeNotifier {
  static const DeepCollectionEquality _deepEquals = DeepCollectionEquality();
  static const FirestoreDateTimeConverter _dateTimeConverter = FirestoreDateTimeConverter();

  final Set<String> _hiddenIds = <String>{};
  final Map<String, Map<String, Object?>> _patches = <String, Map<String, Object?>>{};
  final Map<String, Future<void>> _tails = <String, Future<void>>{};
  final Map<String, int> _inFlightById = <String, int>{};
  final Map<String, int> _opTokenById = <String, int>{};
  final Map<String, bool> _confirmedHidden = <String, bool>{};
  final Map<String, Map<String, Object?>> _confirmedPatches = <String, Map<String, Object?>>{};
  final Map<String, Map<int, Map<String, Object?>>> _pendingPatches = {};
  final Map<String, FirestoreDocument?> _liveDuringWrite = {};
  final Set<String> _promotedToPatchIds = <String>{};
  int _inFlightCount = 0;
  bool _disposed = false;

  /// Document IDs optimistically removed/hidden from a queue stream.
  Set<String> get hiddenIds => Set<String>.unmodifiable(_hiddenIds);

  /// Active optimistic field patches keyed by document ID.
  Map<String, Map<String, Object?>> get patches =>
      Map<String, Map<String, Object?>>.unmodifiable(<String, Map<String, Object?>>{
        for (final MapEntry<String, Map<String, Object?>> entry in _patches.entries)
          entry.key: Map<String, Object?>.unmodifiable(entry.value),
      });

  /// Total number of background operations currently queued or executing across all IDs.
  int get inFlightCount => _inFlightCount;

  /// Whether [id] is currently hidden optimistically.
  bool isHidden(String id) => _hiddenIds.contains(id);

  /// Returns an unmodifiable copy of active field patches for [id], or null if none exist.
  Map<String, Object?>? patchFor(String id) {
    final Map<String, Object?>? patch = _patches[id];
    if (patch == null) return null;
    return Map<String, Object?>.unmodifiable(patch);
  }

  /// Filters out optimistically hidden walls and merges active field patches into new
  /// [FirestoreDocument] copies without mutating the originals.
  List<FirestoreDocument> applyToWalls(List<FirestoreDocument> docs) {
    if (_hiddenIds.isEmpty && _patches.isEmpty) return docs;
    final List<FirestoreDocument> result = <FirestoreDocument>[];
    for (final FirestoreDocument doc in docs) {
      if (_hiddenIds.contains(doc.id)) continue;
      final Map<String, Object?>? patch = _patches[doc.id];
      if (patch == null || patch.isEmpty) {
        result.add(doc);
      } else {
        final Map<String, dynamic> merged = Map<String, dynamic>.of(doc.payload);
        patch.forEach((String key, Object? value) {
          if (value == null) {
            merged.remove(key);
          } else {
            merged[key] = value;
          }
        });
        result.add(FirestoreDocument(doc.id, merged));
      }
    }
    return result;
  }

  /// Filters out any item whose ID from [idOf] is optimistically hidden.
  List<T> filterHidden<T>(List<T> items, String Function(T) idOf) {
    if (_hiddenIds.isEmpty) return items;
    return items.where((T item) => !_hiddenIds.contains(idOf(item))).toList(growable: false);
  }

  /// Prunes stale optimistic hides and patches once [liveDocs] reflects the committed state
  /// and no write is still in-flight for that document ID.
  ///
  /// Does not notify listeners because every pruned entry already matches [liveDocs],
  /// keeping reconciliation safe during stream builds with zero flicker.
  void reconcileWalls(List<FirestoreDocument> liveDocs) {
    if (_hiddenIds.isEmpty && _patches.isEmpty) return;
    final Map<String, FirestoreDocument> liveById = <String, FirestoreDocument>{
      for (final FirestoreDocument doc in liveDocs) doc.id: doc,
    };
    _hiddenIds.removeWhere((String id) => !_hasInFlight(id) && !liveById.containsKey(id));
    final List<String> emptyPatchIds = <String>[];
    final List<String> rebuildIds = <String>[];
    _patches.forEach((String id, Map<String, Object?> patch) {
      final FirestoreDocument? liveDoc = liveById[id];
      if (_hasInFlight(id)) {
        // A later observation may have a different value. Retire acknowledged fields now,
        // so a failed pending intent exposes the live value rather than reviving this overlay.
        final confirmed = _confirmedPatches[id];
        if (liveDoc != null && confirmed != null && confirmed.isNotEmpty) {
          final int before = confirmed.length;
          confirmed.removeWhere((key, value) => _valueMatchesPatch(liveDoc.payload[key], value));
          if (confirmed.length != before) rebuildIds.add(id);
        }
        _liveDuringWrite[id] = liveDoc;
        return;
      }
      if (liveDoc == null) {
        emptyPatchIds.add(id);
        return;
      }
      patch.removeWhere((String key, Object? value) => _valueMatchesPatch(liveDoc.payload[key], value));
      if (patch.isEmpty) {
        emptyPatchIds.add(id);
      }
    });
    for (final String id in rebuildIds) {
      _rebuildPatch(id);
    }
    for (final String id in emptyPatchIds) {
      _patches.remove(id);
    }
  }

  /// Prunes stale optimistic entries for IDs that have left [liveIds] and have no in-flight writes.
  void reconcileIds(Set<String> liveIds) {
    if (_hiddenIds.isEmpty && _patches.isEmpty) return;
    _hiddenIds.removeWhere((String id) => !_hasInFlight(id) && !liveIds.contains(id));
    _patches.removeWhere((String id, Map<String, Object?> _) => !_hasInFlight(id) && !liveIds.contains(id));
  }

  /// Optimistically hides [id] synchronously, notifies listeners, and enqueues [commit] in FIFO order.
  ///
  /// Short-circuits if [id] is already hidden so rapid double-taps never queue duplicate writes.
  /// On error (if no newer optimistic operation for [id] superseded this one), restores the confirmed
  /// baseline state for [id], notifies listeners, and invokes [onError].
  Future<void> runOptimisticHide({
    required String id,
    required Future<void> Function() commit,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    if (_hiddenIds.contains(id)) {
      return _tails[id] ?? Future<void>.value();
    }
    _ensureConfirmedBaseline(id);
    final int token = _nextToken(id);

    _hiddenIds.add(id);
    _safeNotifyListeners();

    return enqueue(id, () async {
      _promotedToPatchIds.remove(id);
      try {
        await commit();
        if (!_promotedToPatchIds.remove(id)) {
          _confirmedHidden[id] = true;
        }
      } catch (error, stackTrace) {
        _promotedToPatchIds.remove(id);
        if (_isLatestToken(id, token)) {
          _restoreConfirmedState(id);
          _safeNotifyListeners();
          onError?.call(error, stackTrace);
        }
      }
    });
  }

  /// Atomically unhides [id] and applies [patch] (for example when a wall approved via hide turns out
  /// to be a scheduled release on the server), updating the confirmed baseline while in-flight.
  void promoteHiddenToPatch(String id, Map<String, Object?> patch) {
    _hiddenIds.remove(id);
    if (_hasInFlight(id)) {
      _confirmedHidden[id] = false;
      _confirmedPatches.putIfAbsent(id, () => <String, Object?>{}).addAll(patch);
      _promotedToPatchIds.add(id);
      _rebuildPatch(id);
    } else {
      _patches.putIfAbsent(id, () => <String, Object?>{}).addAll(patch);
    }
    _safeNotifyListeners();
  }

  /// Optimistically unhides [id] synchronously (for undo actions), notifies listeners, and enqueues
  /// [commit] in FIFO order behind any in-flight operations for [id].
  ///
  /// On error (if no newer optimistic operation for [id] superseded this one), restores the confirmed
  /// baseline state for [id], notifies listeners, and invokes [onError].
  Future<void> runOptimisticUnhide({
    required String id,
    required Future<void> Function() commit,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    _ensureConfirmedBaseline(id);
    final int token = _nextToken(id);

    if (_hiddenIds.remove(id)) {
      _safeNotifyListeners();
    }

    return enqueue(id, () async {
      try {
        await commit();
        _confirmedHidden[id] = false;
      } catch (error, stackTrace) {
        if (_isLatestToken(id, token)) {
          _restoreConfirmedState(id);
          _safeNotifyListeners();
          onError?.call(error, stackTrace);
        }
      }
    });
  }

  /// Optimistically merges [patch] for [id] synchronously, notifies listeners, and enqueues [commit]
  /// in FIFO order.
  ///
  /// A failed patch is removed without discarding newer intents. Only the latest intent reports errors.
  Future<void> runOptimisticPatch({
    required String id,
    required Map<String, Object?> patch,
    required Future<void> Function() commit,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    _ensureConfirmedBaseline(id);
    final int token = _nextToken(id);
    final operationPatch = Map<String, Object?>.of(patch);
    _pendingPatches.putIfAbsent(id, () => {})[token] = operationPatch;
    _rebuildPatch(id);
    _safeNotifyListeners();

    return enqueue(id, () async {
      try {
        await commit();
        _confirmedPatches[id]!.addAll(operationPatch);
        _pendingPatches[id]!.remove(token);
      } catch (error, stackTrace) {
        _pendingPatches[id]!.remove(token);
        if (_isLatestToken(id, token)) {
          _restoreConfirmedState(id);
          _safeNotifyListeners();
          onError?.call(error, stackTrace);
        } else {
          final before = _patches[id];
          _rebuildPatch(id);
          if (!_deepEquals.equals(before, _patches[id])) _safeNotifyListeners();
        }
      }
    });
  }

  /// Chains [task] strictly in FIFO order behind any in-flight tasks for [id].
  /// Tasks for distinct IDs execute concurrently.
  Future<void> enqueue(String id, Future<void> Function() task) {
    _inFlightCount++;
    _inFlightById[id] = (_inFlightById[id] ?? 0) + 1;

    final Future<void> previous = _tails[id] ?? Future<void>.value();
    final Completer<void> done = Completer<void>();

    final Future<void> next = previous.catchError((Object _) {}).then((_) => task()).whenComplete(() {
      _inFlightCount--;
      final int remaining = (_inFlightById[id] ?? 1) - 1;
      if (remaining <= 0) {
        _inFlightById.remove(id);
        _pendingPatches.remove(id);
        _confirmedHidden.remove(id);
        _confirmedPatches.remove(id);
        _promotedToPatchIds.remove(id);
        if (_liveDuringWrite.containsKey(id)) {
          final FirestoreDocument? live = _liveDuringWrite.remove(id);
          if (live == null) {
            _patches.remove(id);
          } else {
            final patch = _patches[id];
            patch?.removeWhere((key, value) => _valueMatchesPatch(live.payload[key], value));
            if (patch?.isEmpty ?? false) _patches.remove(id);
          }
        }
      } else {
        _inFlightById[id] = remaining;
      }
    });

    final Future<void> tail = next.then(
      (_) {
        if (!done.isCompleted) done.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!done.isCompleted) done.completeError(error, stackTrace);
      },
    );

    _tails[id] = tail;
    tail.whenComplete(() {
      if (identical(_tails[id], tail)) {
        _tails.remove(id);
      }
    });

    return done.future;
  }

  /// Waits until all queued and in-flight operations across all IDs have settled.
  Future<void> drainForTest() async {
    while (_tails.isNotEmpty) {
      await Future.wait<void>(_tails.values.toList(growable: false));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool _hasInFlight(String id) => (_inFlightById[id] ?? 0) > 0;

  void _ensureConfirmedBaseline(String id) {
    if (!_confirmedHidden.containsKey(id)) {
      _confirmedHidden[id] = _hiddenIds.contains(id);
    }
    if (!_confirmedPatches.containsKey(id)) {
      final Map<String, Object?>? existing = _patches[id];
      _confirmedPatches[id] = existing == null ? <String, Object?>{} : Map<String, Object?>.of(existing);
    }
  }

  void _restoreConfirmedState(String id) {
    if (_confirmedHidden[id] ?? false) {
      _hiddenIds.add(id);
    } else {
      _hiddenIds.remove(id);
    }
    _rebuildPatch(id);
  }

  void _rebuildPatch(String id) {
    final Map<String, Object?> merged = {
      ...?_confirmedPatches[id],
      for (final patch in _pendingPatches[id]?.values ?? const <Map<String, Object?>>[]) ...patch,
    };
    if (merged.isEmpty) {
      _patches.remove(id);
    } else {
      _patches[id] = merged;
    }
  }

  int _nextToken(String id) {
    final int next = (_opTokenById[id] ?? 0) + 1;
    _opTokenById[id] = next;
    return next;
  }

  bool _isLatestToken(String id, int token) => _opTokenById[id] == token;

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static bool _valueMatchesPatch(Object? liveValue, Object? patchValue) {
    if (patchValue == null) {
      return liveValue == null;
    }
    if (_deepEquals.equals(liveValue, patchValue)) {
      return true;
    }
    if (patchValue is DateTime && liveValue != null) {
      return _dateTimeConverter.fromJson(liveValue) != null;
    }
    return false;
  }
}
