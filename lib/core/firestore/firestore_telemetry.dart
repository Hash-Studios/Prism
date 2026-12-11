import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const String firestoreTelemetryFileName = 'firestore_telemetry.ndjson';

enum FirestoreOperation {
  queryGet,
  docGet,
  streamSubscribe,
  set,
  update,
  delete,
  add,
  transaction;

  bool get isRead => this == queryGet || this == docGet || this == streamSubscribe;
  bool get isWrite => !isRead;
}

class FirestoreTelemetryEvent {
  const FirestoreTelemetryEvent({
    required this.timestamp,
    required this.sourceTag,
    required this.operation,
    required this.collection,
    required this.filtersHash,
    required this.durationMs,
    required this.success,
    this.orderBy,
    this.limit,
    this.resultCount,
    this.docId,
    this.errorCode,
  });

  final DateTime timestamp;
  final String sourceTag;
  final FirestoreOperation operation;
  final String collection;
  final String filtersHash;
  final List<String>? orderBy;
  final int? limit;
  final int durationMs;
  final int? resultCount;
  final String? docId;
  final bool success;
  final String? errorCode;

  Map<String, Object?> toJson() => <String, Object?>{
    'timestamp': timestamp.toUtc().toIso8601String(),
    'sourceTag': sourceTag,
    'operation': operation.name,
    'collection': collection,
    'filtersHash': filtersHash,
    'orderBy': orderBy,
    'limit': limit,
    'durationMs': durationMs,
    'resultCount': resultCount,
    'docId': docId,
    'success': success,
    'errorCode': errorCode,
  };
}

abstract class FirestoreTelemetrySink {
  Future<void> emit(FirestoreTelemetryEvent event);
}

class NoopFirestoreTelemetrySink implements FirestoreTelemetrySink {
  const NoopFirestoreTelemetrySink();

  static final Future<void> _completed = Future<void>.value();

  bool get isNoop => true;

  @override
  Future<void> emit(FirestoreTelemetryEvent event) => _completed;
}

extension FirestoreTelemetrySinkX on FirestoreTelemetrySink {
  bool get isNoop => switch (this) {
    NoopFirestoreTelemetrySink() => true,
    CompositeFirestoreTelemetrySink(:final bool isNoop) => isNoop,
    _ => false,
  };
}

FirestoreTelemetrySink buildFirestoreTelemetrySink({bool releaseMode = kReleaseMode}) {
  if (releaseMode) {
    return const NoopFirestoreTelemetrySink();
  }
  return CompositeFirestoreTelemetrySink(<FirestoreTelemetrySink>[
    const FirestoreConsoleTelemetrySink(),
    FirestoreFileTelemetrySink(),
  ]);
}

class FirestoreConsoleTelemetrySink implements FirestoreTelemetrySink {
  const FirestoreConsoleTelemetrySink();

  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {
    logger.i('[Firestore]', tag: 'Firestore', fields: event.toJson());
    PerformanceProbe.emit(
      kind: 'firestore',
      name: '${event.operation.name}.${event.sourceTag}',
      durationMs: event.durationMs,
      success: event.success,
      extra: event.toJson(),
    );
  }
}

/// Drops the older half of the NDJSON lines once the file passes [maxBytes].
Future<void> trimTelemetryFile(File file, {int maxBytes = 1024 * 1024}) async {
  if (await file.length() <= maxBytes) {
    return;
  }
  final List<String> lines = await file.readAsLines();
  await file.writeAsString('${lines.skip(lines.length ~/ 2).join('\n')}\n');
}

class FirestoreFileTelemetrySink implements FirestoreTelemetrySink {
  FirestoreFileTelemetrySink({
    this.fileName = firestoreTelemetryFileName,
    this.flushInterval = const Duration(milliseconds: 50),
    this.maxBatchSize = 32,
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider ?? getApplicationDocumentsDirectory;

  final String fileName;
  final Duration flushInterval;
  final int maxBatchSize;
  final Future<Directory> Function() _directoryProvider;

  File? _file;
  final List<String> _pendingLines = <String>[];
  Completer<void>? _pendingBatchCompleter;
  Timer? _flushTimer;
  bool _microtaskScheduled = false;

  /// Serializes appends so concurrent flush() calls cannot interleave and corrupt NDJSON.
  Future<void> _writeTail = Future<void>.value();

  Future<File> _resolveFile() async {
    final File? existing = _file;
    if (existing != null) {
      return existing;
    }
    final Directory dir = await _directoryProvider();
    final File file = File('${dir.path}/$fileName');
    if (await file.exists()) {
      await trimTelemetryFile(file);
    } else {
      await file.create(recursive: true);
    }
    _file = file;
    return file;
  }

  @override
  Future<void> emit(FirestoreTelemetryEvent event) {
    // Only write valid event JSON from toJson(); never raw or partial data.
    _pendingLines.add('${jsonEncode(event.toJson())}\n');
    final Completer<void> completer = _pendingBatchCompleter ??= Completer<void>();
    if (_pendingLines.length >= maxBatchSize) {
      _flushPending();
    } else if (_flushTimer == null && !_microtaskScheduled) {
      if (flushInterval == Duration.zero) {
        _microtaskScheduled = true;
        scheduleMicrotask(_flushPending);
      } else {
        _flushTimer = Timer(flushInterval, _flushPending);
      }
    }
    return completer.future;
  }

  /// Flushes any buffered events immediately and waits for queued writes to finish.
  Future<void> flush() {
    _flushPending();
    return _writeTail;
  }

  void _flushPending() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _microtaskScheduled = false;
    if (_pendingLines.isEmpty) {
      return;
    }
    final String payload = _pendingLines.join();
    _pendingLines.clear();
    final Completer<void>? completer = _pendingBatchCompleter;
    _pendingBatchCompleter = null;

    final Future<void> writeFuture = _writeTail.then((_) async {
      final File file = await _resolveFile();
      await file.writeAsString(payload, mode: FileMode.append);
    });
    // Recover _writeTail on error so a single I/O failure never breaks subsequent writes.
    _writeTail = writeFuture.catchError((Object _) {});

    if (completer != null) {
      writeFuture.then(
        (_) {
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      );
    }
  }
}

class CompositeFirestoreTelemetrySink implements FirestoreTelemetrySink {
  CompositeFirestoreTelemetrySink(this._sinks);

  final List<FirestoreTelemetrySink> _sinks;

  bool get isNoop => _sinks.every((FirestoreTelemetrySink sink) => sink.isNoop);

  @override
  Future<void> emit(FirestoreTelemetryEvent event) async {
    for (final FirestoreTelemetrySink sink in _sinks) {
      await sink.emit(event);
    }
  }
}
