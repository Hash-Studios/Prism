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
    @visibleForTesting int? maxRecordsLimit,
    @visibleForTesting int? maxStoreBytesLimit,
    @visibleForTesting this.beforeReadContents,
    @visibleForTesting this.beforeDelete,
  }) : _name = _validateName(name),
       _directoryOverride = directory,
       _maxRecords = maxRecordsLimit ?? maxRecords,
       _maxStoreBytes = maxStoreBytesLimit ?? maxStoreBytes;

  static const int maxRecords = 10000;
  static const int maxRecordBytes = 1024 * 1024;
  static const int maxStoreBytes = 64 * 1024 * 1024;

  /// Payloads larger than this UTF-8 byte threshold are gzip-compressed on disk when compression saves bytes.
  static const int gzipThresholdBytes = 512;
  static const int _ioBatchSize = 16;
  static const int _writeBatchConcurrency = 8;
  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

  final String _name;
  final Directory? _directoryOverride;
  final int _maxRecords;
  final int _maxStoreBytes;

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
    final String recordId = _recordId(key);
    final file = File(path.join(directory.path, '$recordId.json'));
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) {
        return null;
      }
      final int fileBytes = await file.length();
      if (fileBytes > maxRecordBytes) {
        return null;
      }
      await beforeReadContents?.call(file);
      final _ParsedRecord? parsed = await _readRecord(file, key, fileBytes: fileBytes);
      if (parsed == null) return null;
      _touchRecord(recordId);
      return DurableJsonRecord(
        value: parsed.value,
        fileBytes: parsed.fileBytes,
        valueBytes: _valueBytesFromFileSize(key, parsed.uncompressedBytes),
      );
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
      if (scanned++ >= _maxRecords * 2) break;
      if (entity is File && path.extension(entity.path) == '.json' && files.length < _maxRecords) {
        files.add(entity);
      }
    }
    if (files.isEmpty) return <String, DurableJsonRecord>{};
    files.sort((left, right) => path.basename(left.path).compareTo(path.basename(right.path)));
    final records = <String, DurableJsonRecord>{};
    var totalReadBytes = 0;
    for (var offset = 0; offset < files.length; offset += _ioBatchSize) {
      if (totalReadBytes >= _maxStoreBytes) break;
      final int end = offset + _ioBatchSize < files.length ? offset + _ioBatchSize : files.length;
      final List<File> chunk = files.sublist(offset, end);
      final List<_ParsedRecord?> parsed = await Future.wait<_ParsedRecord?>(chunk.map(_readFileForReadAll));
      for (final _ParsedRecord? item in parsed) {
        if (item == null) continue;
        if (totalReadBytes + item.fileBytes > _maxStoreBytes) continue;
        totalReadBytes += item.fileBytes;
        if (records.containsKey(item.key)) continue;
        records[item.key] = DurableJsonRecord(
          value: item.value,
          fileBytes: item.fileBytes,
          valueBytes: _valueBytesFromFileSize(item.key, item.uncompressedBytes),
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
      int currentOtherBytes = await _prepareSingleWrite(directory, recordId);
      try {
        var (int writtenBytes, DateTime? dirModified) = await compute(_encodeAndWriteRecord, (
          directory.path,
          key,
          recordId,
          snapshot,
          _temporaryId++,
          currentOtherBytes,
          _maxStoreBytes,
        ), debugLabel: 'durableJson.write');
        if (writtenBytes < 0) {
          final int neededBytes = -writtenBytes;
          currentOtherBytes = await _evictForByteBudget(
            directory,
            excludeIds: <String>{recordId},
            neededBytes: neededBytes,
          );
          if (currentOtherBytes + neededBytes > _maxStoreBytes) {
            throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
          }
          (writtenBytes, dirModified) = await compute(_encodeAndWriteRecord, (
            directory.path,
            key,
            recordId,
            snapshot,
            _temporaryId++,
            currentOtherBytes,
            _maxStoreBytes,
          ), debugLabel: 'durableJson.write');
          if (writtenBytes < 0) {
            throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
          }
        }
        final Map<String, int>? sizes = _fileSizes;
        if (sizes != null) {
          final int previous = sizes.remove(recordId) ?? 0;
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
      int baseOtherBytes = await _prepareBatchWrite(directory, recordIds);
      try {
        var (
          Map<String, int> writtenFileSizes,
          Map<String, int> writtenValueSizes,
          DateTime? dirModified,
          Object? firstError,
          int neededBatchBytes,
        ) = await compute(_encodeAndWriteBatch, (
          directory.path,
          prepared,
          baseOtherBytes,
          _maxStoreBytes,
        ), debugLabel: 'durableJson.writeBatch');
        if (neededBatchBytes > 0) {
          baseOtherBytes = await _evictForByteBudget(
            directory,
            excludeIds: recordIds.toSet(),
            neededBytes: neededBatchBytes,
          );
          if (baseOtherBytes + neededBatchBytes > _maxStoreBytes) {
            throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
          }
          final List<(String, String, Map<String, Object?>, int)> retryPrepared =
              <(String, String, Map<String, Object?>, int)>[
                for (final (key, recordId, val, _) in prepared) (key, recordId, val, _temporaryId++),
              ];
          (writtenFileSizes, writtenValueSizes, dirModified, firstError, neededBatchBytes) = await compute(
            _encodeAndWriteBatch,
            (directory.path, retryPrepared, baseOtherBytes, _maxStoreBytes),
            debugLabel: 'durableJson.writeBatch',
          );
          if (neededBatchBytes > 0) {
            throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
          }
        }
        final Map<String, int>? sizes = _fileSizes;
        if (sizes != null) {
          if (dirModified != null) {
            for (final MapEntry<String, int> entry in writtenFileSizes.entries) {
              final int previous = sizes.remove(entry.key) ?? 0;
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

  static Uint8List _maybeCompress(Uint8List rawBytes) {
    if (rawBytes.length <= gzipThresholdBytes) return rawBytes;
    final Uint8List compressed = Uint8List.fromList(gzip.encode(rawBytes));
    return compressed.length < rawBytes.length ? compressed : rawBytes;
  }

  static Future<(int, DateTime?)> _encodeAndWriteRecord(
    (String, String, String, Map<String, Object?>, int, int, int) request,
  ) async {
    final (directoryPath, key, recordId, value, temporaryId, currentOtherBytes, storeByteLimit) = request;
    final Uint8List rawBytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': value}));
    if (rawBytes.length > maxRecordBytes) {
      throw const DurableJsonRecordTooLargeException();
    }
    final Uint8List bytes = _maybeCompress(rawBytes);
    if (bytes.length > storeByteLimit) {
      throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
    }
    if (currentOtherBytes + bytes.length > storeByteLimit) {
      return (-bytes.length, null);
    }
    final Directory directory = Directory(directoryPath);
    await directory.create(recursive: true);
    await _atomicWrite(directory.path, recordId, temporaryId, bytes);
    final DateTime dirModified = (await directory.stat()).modified;
    return (bytes.length, dirModified);
  }

  static Future<(Map<String, int>, Map<String, int>, DateTime?, Object?, int)> _encodeAndWriteBatch(
    (String, List<(String, String, Map<String, Object?>, int)>, int, int) request,
  ) async {
    final (directoryPath, entries, baseOtherBytes, storeByteLimit) = request;
    final List<(String, String, int, Uint8List, int)> encoded = <(String, String, int, Uint8List, int)>[];
    var totalBatchBytes = 0;
    for (final (key, recordId, value, temporaryId) in entries) {
      final Uint8List rawBytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': value}));
      if (rawBytes.length > maxRecordBytes) {
        throw const DurableJsonRecordTooLargeException();
      }
      final Uint8List bytes = _maybeCompress(rawBytes);
      totalBatchBytes += bytes.length;
      if (totalBatchBytes > storeByteLimit) {
        throw const DurableJsonStoreLimitException('The JSON store has reached its byte limit.');
      }
      encoded.add((key, recordId, temporaryId, bytes, _valueBytesFromFileSize(key, rawBytes.length)));
    }
    if (baseOtherBytes + totalBatchBytes > storeByteLimit) {
      return (const <String, int>{}, const <String, int>{}, null, null, totalBatchBytes);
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
    return (writtenFileSizes, writtenValueSizes, dirModified, firstError, 0);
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
      if (scanned++ >= _maxRecords * 2) break;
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

  void _touchRecord(String recordId) {
    final Map<String, int>? sizes = _fileSizes;
    if (sizes == null) return;
    final int? bytes = sizes.remove(recordId);
    if (bytes != null) {
      sizes[recordId] = bytes;
    }
  }

  static bool _isEvictableRecord(String recordId, int bytes) =>
      _sha256HexPattern.hasMatch(recordId) && bytes <= maxRecordBytes;

  Future<void> _evictRecordIds(Directory directory, List<String> toEvict) async {
    if (toEvict.isEmpty) return;
    final Map<String, int>? sizes = _fileSizes;
    for (var offset = 0; offset < toEvict.length; offset += _ioBatchSize) {
      final int end = offset + _ioBatchSize < toEvict.length ? offset + _ioBatchSize : toEvict.length;
      final List<String> chunk = toEvict.sublist(offset, end);
      await Future.wait(
        chunk.map((String recordId) async {
          final File file = File(path.join(directory.path, '$recordId.json'));
          try {
            if (await file.exists()) {
              await file.delete();
            }
            if (sizes != null) {
              final int? removed = sizes.remove(recordId);
              if (removed != null) _totalBytes -= removed;
            }
          } on FileSystemException {
            // Keep tracking the file if deletion failed so limits remain accurate.
          }
        }),
      );
    }
    try {
      _dirModified = (await directory.stat()).modified;
    } on FileSystemException {
      _invalidateStats();
    }
  }

  Future<int> _evictForByteBudget(
    Directory directory, {
    required Set<String> excludeIds,
    required int neededBytes,
  }) async {
    final Map<String, int>? sizes = _fileSizes;
    if (sizes == null) return _totalBytes;
    var excludedBytes = 0;
    for (final String id in excludeIds) {
      excludedBytes += sizes[id] ?? 0;
    }
    var otherBytes = _totalBytes - excludedBytes;
    if (otherBytes + neededBytes <= _maxStoreBytes) return otherBytes;
    final List<String> toEvict = <String>[];
    for (final MapEntry<String, int> entry in sizes.entries) {
      if (otherBytes + neededBytes <= _maxStoreBytes) break;
      if (excludeIds.contains(entry.key)) continue;
      if (!_isEvictableRecord(entry.key, entry.value)) continue;
      toEvict.add(entry.key);
      otherBytes -= entry.value;
    }
    await _evictRecordIds(directory, toEvict);
    final Map<String, int>? updatedSizes = _fileSizes;
    if (updatedSizes == null) return _totalBytes;
    var updatedExcluded = 0;
    for (final String id in excludeIds) {
      updatedExcluded += updatedSizes[id] ?? 0;
    }
    return _totalBytes - updatedExcluded;
  }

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
    if (!targetExists && sizes.length >= _maxRecords) {
      final int overflow = sizes.length - _maxRecords + 1;
      final List<String> toEvict = <String>[];
      for (final MapEntry<String, int> entry in sizes.entries) {
        if (toEvict.length >= overflow) break;
        if (entry.key == recordId || !_isEvictableRecord(entry.key, entry.value)) continue;
        toEvict.add(entry.key);
      }
      await _evictRecordIds(directory, toEvict);
      if ((_fileSizes?.length ?? 0) >= _maxRecords) {
        throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
      }
    }
    final int targetBytes = _fileSizes?[recordId] ?? 0;
    return _totalBytes - targetBytes;
  }

  Future<int> _prepareBatchWrite(Directory directory, List<String> recordIds) async {
    final FileStat dirStat = await directory.stat();
    if (dirStat.type == FileSystemEntityType.notFound) {
      _fileSizes = <String, int>{};
      _totalBytes = 0;
      _dirModified = null;
      if (recordIds.length > _maxRecords) {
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
    final Set<String> batchIds = recordIds.toSet();
    if (batchIds.length > _maxRecords) {
      throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
    }
    final Map<String, int> sizes = _fileSizes!;
    var newCount = 0;
    for (final String recordId in batchIds) {
      if (!sizes.containsKey(recordId)) {
        newCount++;
      }
    }
    if (sizes.length + newCount > _maxRecords) {
      final int overflow = sizes.length + newCount - _maxRecords;
      final List<String> toEvict = <String>[];
      for (final MapEntry<String, int> entry in sizes.entries) {
        if (toEvict.length >= overflow) break;
        if (batchIds.contains(entry.key) || !_isEvictableRecord(entry.key, entry.value)) continue;
        toEvict.add(entry.key);
      }
      await _evictRecordIds(directory, toEvict);
      final Map<String, int> afterEvict = _fileSizes ?? <String, int>{};
      var remainingNew = 0;
      for (final String recordId in batchIds) {
        if (!afterEvict.containsKey(recordId)) remainingNew++;
      }
      if (afterEvict.length + remainingNew > _maxRecords) {
        throw const DurableJsonStoreLimitException('The JSON store has reached its record limit.');
      }
    }
    var replacedBytes = 0;
    for (final String recordId in batchIds) {
      replacedBytes += _fileSizes?[recordId] ?? 0;
    }
    return _totalBytes - replacedBytes;
  }

  Future<void> _rescanStats(Directory directory, {required DateTime dirModified}) async {
    final List<File> files = <File>[];
    var scanned = 0;
    await for (final FileSystemEntity entity in directory.list(followLinks: false)) {
      if (scanned++ >= _maxRecords * 2) break;
      if (entity is File && path.extension(entity.path) == '.json') {
        files.add(entity);
      }
    }
    final List<(String, int, DateTime)> scannedEntries = <(String, int, DateTime)>[];
    for (var offset = 0; offset < files.length; offset += _ioBatchSize) {
      final int end = offset + _ioBatchSize < files.length ? offset + _ioBatchSize : files.length;
      final List<(String, int, DateTime)?> chunk = await Future.wait<(String, int, DateTime)?>(
        files.sublist(offset, end).map((File file) async {
          try {
            final FileStat stat = await file.stat();
            if (stat.type != FileSystemEntityType.file) return null;
            return (path.basenameWithoutExtension(file.path), stat.size, stat.modified);
          } on FileSystemException {
            return null;
          }
        }),
      );
      for (final (String, int, DateTime)? entry in chunk) {
        if (entry != null) scannedEntries.add(entry);
      }
    }
    // Sort oldest modified first so the LinkedHashMap front is the LRU eviction candidate.
    scannedEntries.sort((left, right) {
      final int byTime = left.$3.compareTo(right.$3);
      return byTime != 0 ? byTime : left.$1.compareTo(right.$1);
    });
    final Map<String, int> sizes = <String, int>{};
    var total = 0;
    for (final (String recordId, int size, DateTime _) in scannedEntries) {
      sizes[recordId] = size;
      total += size;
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

  static List<int>? _decodePayloadBytes(Uint8List rawBytes) {
    if (rawBytes.length >= 2 && rawBytes[0] == 0x1f && rawBytes[1] == 0x8b) {
      try {
        final List<int> decoded = gzip.decode(rawBytes);
        if (decoded.length > maxRecordBytes) return null;
        return decoded;
      } on FormatException {
        return null;
      } on IOException {
        return null;
      }
    }
    return rawBytes;
  }

  Future<_ParsedRecord?> _readFileForReadAll(File file) async {
    try {
      final int fileBytes = await file.length();
      if (fileBytes > maxRecordBytes) return null;
      final Uint8List rawBytes = await file.readAsBytes();
      final List<int>? jsonBytes = _decodePayloadBytes(rawBytes);
      if (jsonBytes == null) return null;
      final String contents = utf8.decode(jsonBytes);
      final Object? decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic> || decoded['key'] is! String || decoded['value'] is! Map) {
        return null;
      }
      final String key = decoded['key'] as String;
      if (_recordId(key) != path.basenameWithoutExtension(file.path)) return null;
      return _ParsedRecord(
        key: key,
        value: Map<String, Object?>.from(decoded['value'] as Map),
        fileBytes: rawBytes.length,
        uncompressedBytes: jsonBytes.length,
      );
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<_ParsedRecord?> _readRecord(File file, String expectedKey, {required int fileBytes}) async {
    try {
      final Uint8List rawBytes = await file.readAsBytes();
      final List<int>? jsonBytes = _decodePayloadBytes(rawBytes);
      if (jsonBytes == null) return null;
      final String contents = utf8.decode(jsonBytes);
      final Object? decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic> || decoded['key'] != expectedKey || decoded['value'] is! Map) return null;
      return _ParsedRecord(
        key: expectedKey,
        value: Map<String, Object?>.from(decoded['value'] as Map),
        fileBytes: rawBytes.length,
        uncompressedBytes: jsonBytes.length,
      );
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
  const _ParsedRecord({
    required this.key,
    required this.value,
    required this.fileBytes,
    required this.uncompressedBytes,
  });

  final String key;
  final Map<String, Object?> value;
  final int fileBytes;
  final int uncompressedBytes;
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
