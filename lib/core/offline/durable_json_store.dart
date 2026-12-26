import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class DurableJsonRecord {
  const DurableJsonRecord({required this.value, required this.fileBytes, required this.valueBytes});

  final Map<String, Object?> value;
  final int fileBytes;
  final int valueBytes;
}

class DurableJsonStore {
  DurableJsonStore(
    String name, {
    Directory? directory,
    @visibleForTesting this.beforeReadContents,
    @visibleForTesting this.beforeDelete,
  }) : _name = _validateName(name),
       _directoryOverride = directory;

  static const int maxRecords = 10000;
  static const int maxRecordBytes = 1024 * 1024;
  static const int maxStoreBytes = 64 * 1024 * 1024;
  static const int _ioBatchSize = 16;
  static const int _writeBatchConcurrency = 8;

  final String _name;
  final Directory? _directoryOverride;

  @visibleForTesting
  final Future<void> Function(File file)? beforeReadContents;

  @visibleForTesting
  final Future<void> Function(File file)? beforeDelete;
  Future<void> _writeTail = Future<void>.value();
  Future<Directory>? _dirFuture;
  Map<String, int>? _fileSizes;
  int _totalBytes = 0;
  DateTime? _dirModified;

  Future<Map<String, Object?>?> read(String key) async => (await readWithMeta(key))?.value;

  Future<DurableJsonRecord?> readWithMeta(String key) async {
    _validateKey(key);
    await _writeTail;
    final directory = await _directory();
    final file = File(path.join(directory.path, '${_recordId(key)}.json'));
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) {
        return null;
      }
      final int fileBytes = await file.length();
      if (fileBytes > maxRecordBytes) {
        return null;
      }
      await beforeReadContents?.call(file);
      final Map<String, Object?>? value = await _readRecord(file, key);
      if (value == null) return null;
      return DurableJsonRecord(value: value, fileBytes: fileBytes, valueBytes: _valueBytesFromFileSize(key, fileBytes));
    } on FileSystemException {
      return null;
    }
  }

  Future<Map<String, Map<String, Object?>>> readAll() async {
    final Map<String, DurableJsonRecord> records = await readAllWithMeta();
    return <String, Map<String, Object?>>{
      for (final MapEntry<String, DurableJsonRecord> entry in records.entries) entry.key: entry.value.value,
    };
  }

  Future<Map<String, DurableJsonRecord>> readAllWithMeta() async {
    await _writeTail;
    final directory = await _directory();
    if (!await directory.exists()) return <String, DurableJsonRecord>{};
    final files = <File>[];
    var scanned = 0;
    await for (final entity in directory.list(followLinks: false)) {
      if (scanned++ >= maxRecords * 2) break;
      if (entity is File && path.extension(entity.path) == '.json' && files.length < maxRecords) {
        files.add(entity);
      }
    }
    if (files.isEmpty) return <String, DurableJsonRecord>{};
    files.sort((left, right) => path.basename(left.path).compareTo(path.basename(right.path)));
    final records = <String, DurableJsonRecord>{};
    var totalReadBytes = 0;
    for (var offset = 0; offset < files.length; offset += _ioBatchSize) {
      if (totalReadBytes >= maxStoreBytes) break;
      final int end = offset + _ioBatchSize < files.length ? offset + _ioBatchSize : files.length;
      final List<File> chunk = files.sublist(offset, end);
      final List<_ParsedRecord?> parsed = await Future.wait<_ParsedRecord?>(chunk.map(_readFileForReadAll));
      for (final _ParsedRecord? item in parsed) {
        if (item == null) continue;
        if (totalReadBytes + item.fileBytes > maxStoreBytes) continue;
        totalReadBytes += item.fileBytes;
        if (records.containsKey(item.key)) continue;
        records[item.key] = DurableJsonRecord(
          value: item.value,
          fileBytes: item.fileBytes,
          valueBytes: _valueBytesFromFileSize(item.key, item.fileBytes),
        );
      }
    }
    return records;
  }

  Future<void> write(String key, Map<String, Object?> value) {
    _validateKey(key);
    final Map<String, Object?> snapshot = _cloneJsonMap(value);
    final String recordId = _recordId(key);
    return _serialize(() async {
      final Directory directory = await _directory();
      final int currentOtherBytes = await _prepareSingleWrite(directory, recordId);
      try {
        final (int writtenBytes, DateTime dirModified) = await compute(_encodeAndWriteRecord, (
          directory.path,
          key,
          recordId,
          snapshot,
          _temporaryId++,
          currentOtherBytes,
        ), debugLabel: 'durableJson.write');
        final Map<String, int>? sizes = _fileSizes;
        if (sizes != null) {
          final int previous = sizes[recordId] ?? 0;
          sizes[recordId] = writtenBytes;
          _totalBytes = _totalBytes - previous + writtenBytes;
          _dirModified = dirModified;
        }
      } catch (_) {
        _invalidateStats();
        rethrow;
      }
    });
  }

  /// Writes multiple records in a single serialized isolate batch, returning
  /// each key's UTF-8 encoded value byte length.
  Future<Map<String, int>> writeBatch(Map<String, Map<String, Object?>> entries) {
    if (entries.isEmpty) {
      return Future<Map<String, int>>.value(const <String, int>{});
    }
    final List<(String, String, Map<String, Object?>, int)> prepared = <(String, String, Map<String, Object?>, int)>[];
    for (final MapEntry<String, Map<String, Object?>> entry in entries.entries) {
      _validateKey(entry.key);
      prepared.add((entry.key, _recordId(entry.key), _cloneJsonMap(entry.value), _temporaryId++));
    }
    return _serialize(() async {
      final Directory directory = await _directory();
      final List<String> recordIds = <String>[for (final entry in prepared) entry.$2];
      final int baseOtherBytes = await _prepareBatchWrite(directory, recordIds);
      try {
        final (
          Map<String, int> writtenFileSizes,
          Map<String, int> writtenValueSizes,
          DateTime? dirModified,
          Object? firstError,
        ) = await compute(_encodeAndWriteBatch, (
          directory.path,
          prepared,
          baseOtherBytes,
        ), debugLabel: 'durableJson.writeBatch');
        final Map<String, int>? sizes = _fileSizes;
        if (sizes != null) {
          if (dirModified != null) {
            for (final MapEntry<String, int> entry in writtenFileSizes.entries) {
              final int previous = sizes[entry.key] ?? 0;
              sizes[entry.key] = entry.value;
              _totalBytes = _totalBytes - previous + entry.value;
            }
            _dirModified = dirModified;
          } else {
            _invalidateStats();
          }
        }
        if (firstError != null) {
          throw DurableJsonBatchWriteException(
            writtenValueSizes: Map<String, int>.unmodifiable(writtenValueSizes),
            cause: firstError,
          );
        }
        return writtenValueSizes;
      } on DurableJsonBatchWriteException {
        rethrow;
      } catch (_) {
        _invalidateStats();
        rethrow;
      }
    });
  }

  static Future<(int, DateTime)> _encodeAndWriteRecord(
    (String, String, String, Map<String, Object?>, int, int) request,
  ) async {
    final (directoryPath, key, recordId, value, temporaryId, currentOtherBytes) = request;
    final Uint8List bytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': value}));
    if (bytes.length > maxRecordBytes) {
      throw const DurableJsonRecordTooLargeException();
    }
    if (currentOtherBytes + bytes.length > maxStoreBytes) {
      throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
    }
    final Directory directory = Directory(directoryPath);
    await directory.create(recursive: true);
    await _atomicWrite(directory.path, recordId, temporaryId, bytes);
    final DateTime dirModified = (await directory.stat()).modified;
    return (bytes.length, dirModified);
  }

  static Future<(Map<String, int>, Map<String, int>, DateTime?, Object?)> _encodeAndWriteBatch(
    (String, List<(String, String, Map<String, Object?>, int)>, int) request,
  ) async {
    final (directoryPath, entries, baseOtherBytes) = request;
    final List<(String, String, int, Uint8List, int)> encoded = <(String, String, int, Uint8List, int)>[];
    var totalBatchBytes = 0;
    for (final (key, recordId, value, temporaryId) in entries) {
      final Uint8List bytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': value}));
      if (bytes.length > maxRecordBytes) {
        throw const DurableJsonRecordTooLargeException();
      }
      totalBatchBytes += bytes.length;
      if (baseOtherBytes + totalBatchBytes > maxStoreBytes) {
        throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
      }
      encoded.add((key, recordId, temporaryId, bytes, _valueBytesFromFileSize(key, bytes.length)));
    }
    final Directory directory = Directory(directoryPath);
    await directory.create(recursive: true);
    final Map<String, int> writtenFileSizes = <String, int>{};
    final Map<String, int> writtenValueSizes = <String, int>{};
    Object? firstError;
    for (var offset = 0; offset < encoded.length; offset += _writeBatchConcurrency) {
      final int end = offset + _writeBatchConcurrency < encoded.length
          ? offset + _writeBatchConcurrency
          : encoded.length;
      final List<(String, String, int, Uint8List, int)> chunk = encoded.sublist(offset, end);
      await Future.wait(
        chunk.map((item) async {
          final (key, recordId, temporaryId, bytes, valueBytes) = item;
          try {
            await _atomicWrite(directory.path, recordId, temporaryId, bytes);
            writtenFileSizes[recordId] = bytes.length;
            writtenValueSizes[key] = valueBytes;
          } catch (error) {
            firstError ??= error;
          }
        }),
      );
      if (firstError != null) break;
    }
    DateTime? dirModified;
    try {
      dirModified = (await directory.stat()).modified;
    } on FileSystemException {
      dirModified = null;
    }
    return (writtenFileSizes, writtenValueSizes, dirModified, firstError);
  }

  static Future<void> _atomicWrite(String directoryPath, String recordId, int temporaryId, Uint8List bytes) async {
    final File target = File(path.join(directoryPath, '$recordId.json'));
    final File temporary = File(path.join(directoryPath, '.$recordId.$temporaryId.part'));
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } catch (_) {
      try {
        if (await temporary.exists()) await temporary.delete();
      } on FileSystemException catch (cleanupError) {
        if (cleanupError.path != temporary.path) rethrow;
      }
      rethrow;
    }
  }

  Future<void> delete(String key) {
    _validateKey(key);
    final String recordId = _recordId(key);
    return _serialize(() async {
      final directory = await _directory();
      final file = File(path.join(directory.path, '$recordId.json'));
      if (await file.exists()) {
        await file.delete();
        final Map<String, int>? sizes = _fileSizes;
        if (sizes != null) {
          final int? removed = sizes.remove(recordId);
          if (removed != null) _totalBytes -= removed;
          _dirModified = (await directory.stat()).modified;
        }
      }
    });
  }

  Future<Set<String>> deleteBatch(Iterable<String> keys) {
    final List<(String, String)> targets = <(String, String)>[];
    final Set<String> seenKeys = <String>{};
    for (final String key in keys) {
      _validateKey(key);
      if (seenKeys.add(key)) {
        targets.add((key, _recordId(key)));
      }
    }
    if (targets.isEmpty) {
      return Future<Set<String>>.value(const <String>{});
    }
    return _serialize(() async {
      final Directory directory = await _directory();
      if (!await directory.exists()) {
        return Set<String>.unmodifiable(seenKeys);
      }
      var deletedAny = false;
      final Set<String> deletedKeys = <String>{};
      Object? firstError;
      for (var offset = 0; offset < targets.length; offset += _ioBatchSize) {
        final int end = offset + _ioBatchSize < targets.length ? offset + _ioBatchSize : targets.length;
        final List<(String, String)> chunk = targets.sublist(offset, end);
        final List<(String, String, bool)?> outcomes = await Future.wait<(String, String, bool)?>(
          chunk.map(((String, String) target) async {
            final (String key, String recordId) = target;
            final File file = File(path.join(directory.path, '$recordId.json'));
            try {
              if (await file.exists()) {
                await beforeDelete?.call(file);
                await file.delete();
                return (key, recordId, true);
              }
              return (key, recordId, false);
            } on PathNotFoundException {
              return (key, recordId, false);
            } on FileSystemException catch (error) {
              firstError ??= error;
              return null;
            }
          }),
        );
        final Map<String, int>? sizes = _fileSizes;
        for (final (String, String, bool)? outcome in outcomes) {
          if (outcome == null) continue;
          final (String key, String recordId, bool removedFromDisk) = outcome;
          deletedKeys.add(key);
          if (removedFromDisk) {
            deletedAny = true;
          }
          if (sizes != null) {
            final int? removed = sizes.remove(recordId);
            if (removed != null) _totalBytes -= removed;
          }
        }
      }
      if (deletedAny && _fileSizes != null) {
        try {
          _dirModified = (await directory.stat()).modified;
        } on FileSystemException {
          _invalidateStats();
        }
      }
      final Object? deleteError = firstError;
      if (deleteError != null) {
        throw DurableJsonBatchDeleteException(deletedKeys: Set<String>.unmodifiable(deletedKeys), cause: deleteError);
      }
      return Set<String>.unmodifiable(deletedKeys);
    });
  }

  Future<void> clear() => _serialize(() async {
    final directory = await _directory();
    if (!await directory.exists()) {
      _fileSizes = <String, int>{};
      _totalBytes = 0;
      _dirModified = null;
      return;
    }
    final List<File> toDelete = <File>[];
    var scanned = 0;
    await for (final entity in directory.list(followLinks: false)) {
      if (scanned++ >= maxRecords * 2) break;
      if (entity is File && (path.extension(entity.path) == '.json' || path.extension(entity.path) == '.part')) {
        toDelete.add(entity);
      }
    }
    for (var offset = 0; offset < toDelete.length; offset += _ioBatchSize) {
      final int end = offset + _ioBatchSize < toDelete.length ? offset + _ioBatchSize : toDelete.length;
      await Future.wait(toDelete.sublist(offset, end).map((File file) => file.delete()));
    }
    _fileSizes = <String, int>{};
    _totalBytes = 0;
    _dirModified = (await directory.stat()).modified;
  });

  Future<int> _prepareSingleWrite(Directory directory, String recordId) async {
    final FileStat dirStat = await directory.stat();
    if (dirStat.type == FileSystemEntityType.notFound) {
      _fileSizes = <String, int>{};
      _totalBytes = 0;
      _dirModified = null;
      return 0;
    }
    if (dirStat.type != FileSystemEntityType.directory) {
      _invalidateStats();
      return 0;
    }
    final File target = File(path.join(directory.path, '$recordId.json'));
    if (_fileSizes == null || _dirModified == null || dirStat.modified != _dirModified) {
      await _rescanStats(directory, dirModified: dirStat.modified);
    } else {
      final FileStat targetStat = await target.stat();
      final bool targetExists = targetStat.type == FileSystemEntityType.file;
      final int actualTargetBytes = targetExists ? targetStat.size : 0;
      final int? cachedTargetBytes = _fileSizes![recordId];
      final bool targetMismatch = targetExists ? (cachedTargetBytes != actualTargetBytes) : (cachedTargetBytes != null);
      if (targetMismatch) {
        await _rescanStats(directory, dirModified: dirStat.modified);
      }
    }
    final Map<String, int> sizes = _fileSizes!;
    final bool targetExists = sizes.containsKey(recordId);
    final int targetBytes = sizes[recordId] ?? 0;
    if (!targetExists && sizes.length >= maxRecords) {
      throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
    }
    return _totalBytes - targetBytes;
  }

  Future<int> _prepareBatchWrite(Directory directory, List<String> recordIds) async {
    final FileStat dirStat = await directory.stat();
    if (dirStat.type == FileSystemEntityType.notFound) {
      _fileSizes = <String, int>{};
      _totalBytes = 0;
      _dirModified = null;
      if (recordIds.length > maxRecords) {
        throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
      }
      return 0;
    }
    if (dirStat.type != FileSystemEntityType.directory) {
      _invalidateStats();
      return 0;
    }
    if (_fileSizes == null || _dirModified == null || dirStat.modified != _dirModified) {
      await _rescanStats(directory, dirModified: dirStat.modified);
    }
    final Map<String, int> sizes = _fileSizes!;
    var newCount = 0;
    var replacedBytes = 0;
    for (final String recordId in recordIds) {
      final int? existingBytes = sizes[recordId];
      if (existingBytes == null) {
        newCount++;
      } else {
        replacedBytes += existingBytes;
      }
    }
    if (sizes.length + newCount > maxRecords) {
      throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
    }
    return _totalBytes - replacedBytes;
  }

  Future<void> _rescanStats(Directory directory, {required DateTime dirModified}) async {
    final List<File> files = <File>[];
    var scanned = 0;
    await for (final FileSystemEntity entity in directory.list(followLinks: false)) {
      if (scanned++ >= maxRecords * 2) break;
      if (entity is File && path.extension(entity.path) == '.json') {
        files.add(entity);
      }
    }
    final Map<String, int> sizes = <String, int>{};
    var total = 0;
    for (var offset = 0; offset < files.length; offset += _ioBatchSize) {
      final int end = offset + _ioBatchSize < files.length ? offset + _ioBatchSize : files.length;
      final List<(String, int)?> chunk = await Future.wait<(String, int)?>(
        files.sublist(offset, end).map((File file) async {
          try {
            return (path.basenameWithoutExtension(file.path), await file.length());
          } on FileSystemException {
            return null;
          }
        }),
      );
      for (final (String, int)? entry in chunk) {
        if (entry == null) continue;
        sizes[entry.$1] = entry.$2;
        total += entry.$2;
      }
    }
    _fileSizes = sizes;
    _totalBytes = total;
    _dirModified = dirModified;
  }

  void _invalidateStats() {
    _fileSizes = null;
    _totalBytes = 0;
    _dirModified = null;
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _writeTail.then((_) => operation());
    _writeTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<_ParsedRecord?> _readFileForReadAll(File file) async {
    try {
      final int fileBytes = await file.length();
      if (fileBytes > maxRecordBytes) return null;
      final String contents = await file.readAsString();
      final Object? decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic> || decoded['key'] is! String || decoded['value'] is! Map) {
        return null;
      }
      final String key = decoded['key'] as String;
      if (_recordId(key) != path.basenameWithoutExtension(file.path)) return null;
      return _ParsedRecord(key: key, value: Map<String, Object?>.from(decoded['value'] as Map), fileBytes: fileBytes);
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<Map<String, Object?>?> _readRecord(File file, String expectedKey) async {
    try {
      final contents = await file.readAsString();
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic> || decoded['key'] != expectedKey || decoded['value'] is! Map) return null;
      return Map<String, Object?>.from(decoded['value'] as Map);
    } on FormatException {
      return null;
    }
  }

  Future<Directory> _directory() {
    final Directory? override = _directoryOverride;
    if (override != null) {
      return Future<Directory>.value(override);
    }
    final Future<Directory> future = _dirFuture ??= getApplicationSupportDirectory().then(
      (Directory supportDir) => Directory(path.join(supportDir.path, 'prism', 'offline', _name)),
    );
    return future.catchError((Object error, StackTrace stackTrace) {
      if (identical(_dirFuture, future)) _dirFuture = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  static int _valueBytesFromFileSize(String key, int fileBytes) {
    // Envelope format: {"key":<jsonKey>,"value":<jsonValue>} -> 17 ASCII framing bytes + jsonKey UTF-8 bytes.
    final int envelopeOverhead = 17 + utf8.encode(jsonEncode(key)).length;
    return fileBytes > envelopeOverhead ? fileBytes - envelopeOverhead : fileBytes;
  }

  static Map<String, Object?> _cloneJsonMap(Map<String, Object?> map) => <String, Object?>{
    for (final MapEntry<String, Object?> entry in map.entries) entry.key: _cloneJsonValue(entry.value),
  };

  static Object? _cloneJsonValue(Object? value) {
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is List) {
      return List<Object?>.generate(value.length, (int i) => _cloneJsonValue(value[i]), growable: false);
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key.toString(): _cloneJsonValue(entry.value),
      };
    }
    return value;
  }

  static String _recordId(String key) => sha256.convert(utf8.encode(key)).toString();

  static String _validateName(String name) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'Use 1-64 letters, digits, underscores, or hyphens.');
    }
    return name;
  }

  static void _validateKey(String key) {
    if (key.isEmpty || utf8.encode(key).length > 4096) throw ArgumentError.value(key, 'key');
  }

  static int _temporaryId = 0;
}

class _ParsedRecord {
  const _ParsedRecord({required this.key, required this.value, required this.fileBytes});

  final String key;
  final Map<String, Object?> value;
  final int fileBytes;
}

class DurableJsonStoreLimitException implements Exception {
  const DurableJsonStoreLimitException(this.message);

  final String message;

  @override
  String toString() => 'DurableJsonStoreLimitException: $message';
}

class DurableJsonBatchWriteException implements Exception {
  const DurableJsonBatchWriteException({required this.writtenValueSizes, required this.cause});

  final Map<String, int> writtenValueSizes;
  final Object cause;

  @override
  String toString() => 'DurableJsonBatchWriteException(written=${writtenValueSizes.length}, cause=$cause)';
}

class DurableJsonBatchDeleteException implements Exception {
  const DurableJsonBatchDeleteException({required this.deletedKeys, required this.cause});

  final Set<String> deletedKeys;
  final Object cause;

  @override
  String toString() => 'DurableJsonBatchDeleteException(deleted=${deletedKeys.length}, cause=$cause)';
}

/// One record is over its own limit. The store itself is not full.
class DurableJsonRecordTooLargeException extends DurableJsonStoreLimitException {
  const DurableJsonRecordTooLargeException() : super('The JSON record is too large.');
}
