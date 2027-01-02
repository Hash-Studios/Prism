import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineAssetStore {
  OfflineAssetStore({
    Directory? directory,
    BaseCacheManager? cacheManager,
    this.maxRetainedBytes = defaultMaxRetainedBytes,
    this.maxRetainedAssets = defaultMaxRetainedAssets,
    @visibleForTesting this.clock = DateTime.now,
  }) : _directoryOverride = directory,
       _cacheManagerOverride = cacheManager {
    if (maxRetainedBytes < 0 ||
        maxRetainedBytes > defaultMaxRetainedBytes ||
        maxRetainedAssets < 0 ||
        maxRetainedAssets > defaultMaxRetainedAssets) {
      throw ArgumentError('Retained asset limits must stay within the hard caps.');
    }
  }

  static const int defaultMaxRetainedBytes = 512 * 1024 * 1024;
  static const int defaultMaxRetainedAssets = 500;

  /// The published day and night walls, as `NativeAssetPathsStore` saves them. iOS Shortcuts reads these files while the
  /// app is closed and has no other source for them, so they are never evicted.
  static const String _publishedDayNightKey = 'offline.native_asset_paths.daynight';
  static final OfflineAssetStore _defaultInstance = OfflineAssetStore();
  static OfflineAssetStore instance = _defaultInstance;
  static OfflineAssetStore? _testOverride;

  @visibleForTesting
  static OfflineAssetStore? get testOverride => _testOverride;

  @visibleForTesting
  static set testOverride(OfflineAssetStore? value) {
    _testOverride = value;
    instance = value ?? _defaultInstance;
  }

  final Directory? _directoryOverride;
  final BaseCacheManager? _cacheManagerOverride;
  final int maxRetainedBytes;
  final int maxRetainedAssets;
  @visibleForTesting
  final DateTime Function() clock;
  Future<void> _writeTail = Future<void>.value();
  Future<void>? _ready;
  bool _isReady = false;
  bool _warmRequested = false;
  Future<DurableJsonStore>? _manifestStore;
  Directory? _resolvedRoot;
  final Map<String, _PendingRetain> _retains = <String, _PendingRetain>{};
  final LinkedHashMap<String, _RetainedEntry> _entries = LinkedHashMap<String, _RetainedEntry>();

  /// Keys whose file could not be decoded. The file still takes space, so it stays in [_entries] until it is deleted.
  final Set<String> _undecodable = <String>{};

  /// Manifest keys that existed on disk during [_sweep] but failed verification, so [lookup] still discards them.
  final Set<String> _corruptManifestKeys = <String>{};
  bool _manifestSwept = false;

  /// Files that a published day and night wall still uses after a newer copy replaced them, or after their record was
  /// lost, by name. No source finds them, but they take space, so they count until they are unpublished.
  final Map<String, int> _preserved = <String, int>{};
  int _trackedBytes = 0;
  int _lastAccessMicros = 0;
  final ValueNotifier<int> _indexVersion = ValueNotifier<int>(0);

  /// Whether the persisted retained-asset manifest has finished loading into the in-memory index.
  bool get isIndexReady => _isReady;

  /// Notifies listeners when the persisted retained-asset index finishes loading.
  ValueListenable<int> get indexVersion => _indexVersion;

  /// Starts loading the persisted retained-asset manifest once in the background without blocking the caller.
  void warmIndex() {
    if (_isReady || _warmRequested) return;
    _warmRequested = true;
    unawaited(_ensureReady().catchError((Object _) {}));
  }

  /// Synchronous hint indicating whether [source] may already exist locally in this store.
  bool mayHaveLocalFile(String source) => lookupSync(source) != null || _retains.containsKey(source);
  int _fileId = 0;

  static bool _isNetworkUrl(String source) {
    if (source.length < 7) return false;
    final int first = source.codeUnitAt(0) | 0x20;
    if (first != 0x68) return false;
    final String prefix = source.substring(0, source.length >= 8 ? 8 : 7).toLowerCase();
    return prefix.startsWith('http://') || prefix.startsWith('https://');
  }

  /// Synchronous O(1) lookup against the in-memory retained-asset index.
  ///
  /// Returns the retained [File] if known, or `null` on a miss with zero filesystem syscalls,
  /// zero SHA-256 hashing, and zero SQLite queries.
  File? lookupSync(String source) => _undecodable.contains(source) ? null : _entries[source]?.file;

  /// Returns `true` when [source] is known in the retained-asset index, or when this store is a custom
  /// subclass overriding [lookup]. Returns `false` in O(1) for unretained network URLs.
  bool mayHaveEntry(String source) {
    if (mayHaveLocalFile(source)) return true;
    if (runtimeType != OfflineAssetStore) return true;
    return false;
  }

  /// Hides [source] from [lookupSync] (e.g. if the underlying file could not be decoded). Its bytes still count.
  void evictFromSyncIndex(String source) {
    if (_entries.containsKey(source)) _undecodable.add(source);
  }

  /// Looks up [source] strictly in the retained-asset store without consulting [_cacheManager].
  ///
  /// Intended for synthetic account-scoped keys (such as `prism:<ownerId>:<wallId>`) that only live in the retained
  /// manifest and never exist as URLs in `PrismFullImageCache`.
  Future<File?> lookupRetained(String source) async {
    if (_undecodable.contains(source)) return null;
    final _RetainedEntry? known = _entries[source];
    if (known != null && await _hasBytes(known.file, known.bytes) && await _verifiedFile(known.file)) {
      return _promote(source, known.file, known.bytes);
    }
    if (_isReady && !_entries.containsKey(source)) {
      return null;
    }
    final Directory? override = _directoryOverride;
    if (!_isReady && override != null && !override.existsSync()) {
      return null;
    }
    await _ensureReady();
    if (!_entries.containsKey(source)) return null;
    return _lookupRecord(source, await _manifest());
  }

  /// The retained file of [source], or null after a broken record is dropped. The file always comes from the record it
  /// is checked against, so a copy that replaced it in the meantime is never dropped by mistake.
  Future<File?> _lookupRecord(String source, DurableJsonStore manifest, {bool promote = true}) async {
    final _RetainedEntry? entry = _entries[source];
    final Map<String, Object?>? record = await manifest.read(source);
    if (record == null) {
      if (entry != null && identical(_entries[source], entry)) _untrackEntry(source);
      return null;
    }
    final File? file = _fileForRecord(record);
    final Object? bytes = record['bytes'];
    if (file != null && bytes is int && await _matchesRecord(file, record)) {
      return promote ? _promote(source, file, bytes) : file;
    }
    await _discardRecord(source, record, file);
    return null;
  }

  static Future<bool> _hasBytes(File file, int bytes) async {
    try {
      return await file.length() == bytes;
    } on FileSystemException {
      return false;
    }
  }

  void _resetIndex() {
    _entries.clear();
    _undecodable.clear();
    _corruptManifestKeys.clear();
    _preserved.clear();
    _trackedBytes = 0;
  }

  int get _totalBytes => _preserved.values.fold(_trackedBytes, (int sum, int bytes) => sum + bytes);

  int _nextAccessMicros() {
    int micros = clock().microsecondsSinceEpoch;
    if (micros <= _lastAccessMicros) micros = _lastAccessMicros + 1;
    _lastAccessMicros = micros;
    return micros;
  }

  void _trackEntry(String source, File file, int bytes, int accessedAtMicros) {
    final _RetainedEntry? previous = _entries.remove(source);
    if (previous != null) {
      _trackedBytes -= previous.bytes;
    }
    _entries[source] = _RetainedEntry(file: file, bytes: bytes, accessedAtMicros: accessedAtMicros);
    _trackedBytes += bytes;
  }

  /// Marks [source] as the most recently used and returns its file. The file's modified time keeps that across restarts,
  /// which is much cheaper than a manifest write on every lookup.
  ///
  /// [source] can change while its file is checked: a removed one stays removed, and a newer copy wins.
  Future<File?> _promote(String source, File file, int bytes) async {
    final _RetainedEntry? current = _entries[source];
    if (current == null || current.file.path != file.path) return current?.file;
    // Some file systems keep only whole seconds. A whole second after every earlier access survives that, and later
    // accesses come after it, so the order never depends on how precise the file system is.
    const int second = Duration.microsecondsPerSecond;
    final int accessedAt = _lastAccessMicros = (_nextAccessMicros() ~/ second + 1) * second;
    _trackEntry(source, file, bytes, accessedAt);
    try {
      // Not the clock, which can be behind the recorded times after the user moves it back.
      await file.setLastModified(DateTime.fromMicrosecondsSinceEpoch(accessedAt));
    } on FileSystemException {
      return file;
    }
    return file;
  }

  void _untrackEntry(String source) {
    _undecodable.remove(source);
    final _RetainedEntry? removed = _entries.remove(source);
    if (removed != null) {
      _trackedBytes -= removed.bytes;
    }
  }

  Future<File?> lookup(String source) async {
    if (!_isNetworkUrl(source)) {
      final local = File(source);
      if (await _verifiedFile(local)) return local;
    }
    await _ensureReady();
    if (!_manifestSwept || _entries.containsKey(source) || _corruptManifestKeys.remove(source)) {
      final manifest = await _manifest();
      final File? retained = await _lookupRecord(source, manifest);
      if (retained != null) return retained;
    }
    try {
      // Files cached before stable keys existed sit under the raw URL, so try it after the stable key.
      final String? stableKey = stableCacheKey(source);
      final BaseCacheManager cacheManager = _cacheManager;
      final bool isDefaultFullCache =
          identical(cacheManager, PrismFullImageCache.instance) && PrismFullImageCache.hasSyncIndex;
      final bool syncIndexAuthoritative = isDefaultFullCache && PrismFullImageCache.isIndexLoaded;
      for (final String key in <String>[?stableKey, source]) {
        if (isDefaultFullCache) {
          final File? syncFile = PrismFullImageCache.getCachedFileSync(key);
          if (syncFile != null && await _verifiedFile(syncFile)) return syncFile;
          if (syncIndexAuthoritative) continue;
        }
        final cached = await cacheManager.getFileFromCache(key);
        if (cached != null && await _verifiedFile(cached.file)) return cached.file;
      }
    } on Exception {
      return null;
    }
    return null;
  }

  Future<File> resolve(String source, {bool allowNetwork = true}) async {
    final local = await lookup(source);
    if (local != null) return local;
    if (!allowNetwork) throw OfflineAssetUnavailableException(source);
    final String? stableKey = stableCacheKey(source);
    final downloaded = stableKey == null
        ? await _cacheManager.getSingleFile(source)
        : await _cacheManager.getSingleFile(source, key: stableKey);
    if (!await _verifiedFile(downloaded)) {
      throw const FormatException('The downloaded asset is empty, unreadable, or not a supported image.');
    }
    return downloaded;
  }

  /// Returns a stable cache key for presigned S3/R2 URLs by stripping volatile `X-Amz-*` query parameters so repeat
  /// lookups for the same object hit disk cache instead of evicting other entries. Returns null for non-presigned URLs.
  static String? stableCacheKey(String source) {
    final Uri? uri = Uri.tryParse(source);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.queryParameters.isEmpty) {
      return null;
    }
    final bool hasAmzParams = uri.queryParameters.keys.any((String key) => key.toLowerCase().startsWith('x-amz-'));
    if (!hasAmzParams) return null;
    final Map<String, List<String>> kept = <String, List<String>>{};
    for (final MapEntry<String, List<String>> entry in uri.queryParametersAll.entries) {
      if (!entry.key.toLowerCase().startsWith('x-amz-')) {
        kept[entry.key] = entry.value;
      }
    }
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: kept.isEmpty ? null : kept,
    ).toString();
  }

  Future<File> retain(String source, {File? file}) {
    final pending = _retains[source];
    if (pending != null) return pending.future;
    final operation = _PendingRetain();
    _retains[source] = operation;
    final save = Future<File>(() async {
      final sourceFile = file ?? await resolve(source);
      return _serialize(() {
        if (operation.cancelled) throw OfflineAssetRetainCancelledException(source);
        return _retain(source, sourceFile);
      });
    });
    return operation.future = save.whenComplete(() {
      if (identical(_retains[source], operation)) _retains.remove(source);
    });
  }

  Future<Map<String, String>> localPaths() async {
    await _ensureReady();
    final manifest = await _manifest();
    final result = <String, String>{};
    for (final String source in _entries.keys.toList()) {
      final File? file = await _lookupRecord(source, manifest, promote: false);
      if (file != null) result[source] = file.path;
    }
    return result;
  }

  /// Runs [use] with the path of each of [sources] that has a good copy. Until [use] ends, nothing is saved, replaced or
  /// evicted, so the paths stay right. [use] must not call this store, which would wait for itself.
  Future<T> withPaths<T>(Iterable<String> sources, Future<T> Function(Map<String, String> paths) use) async {
    await _ensureReady();
    return _serialize(() async {
      final DurableJsonStore manifest = await _manifest();
      final Map<String, String> paths = <String, String>{};
      for (final String source in sources) {
        final Map<String, Object?>? record = await manifest.read(source);
        final File? file = record == null ? null : _fileForRecord(record);
        if (file != null && await _matchesRecord(file, record!)) paths[source] = file.path;
      }
      return use(paths);
    });
  }

  Future<void> remove(String source) async {
    _retains.remove(source)?.cancelled = true;
    _untrackEntry(source);
    await _ensureReady();
    await _serialize(() async {
      final manifest = await _manifest();
      final record = await manifest.read(source);
      final file = record == null ? null : _fileForRecord(record);
      await manifest.delete(source);
      _untrackEntry(source);
      await _deleteDropped(file);
    });
  }

  Future<void> clearRetained() async {
    for (final operation in _retains.values) {
      operation.cancelled = true;
    }
    _retains.clear();
    _resetIndex();
    await _ensureReady();
    await _serialize(() async {
      final assets = await _assetsDirectory(create: true);
      if (await assets.exists()) await assets.delete(recursive: true);
      await assets.create(recursive: true);
      await (await _manifest()).clear();
      _resetIndex();
    });
  }

  Future<int> get storedBytes async {
    await _ensureReady();
    return _totalBytes;
  }

  Future<File> _retain(String source, File suppliedFile) async {
    await _ensureReady();
    final manifest = await _manifest();
    final oldRecord = await manifest.read(source);
    final oldFile = oldRecord == null ? null : _fileForRecord(oldRecord);
    final Object? oldRecordBytes = oldRecord?['bytes'];
    if (oldFile != null &&
        oldRecordBytes is int &&
        suppliedFile.path == oldFile.path &&
        await _matchesRecord(oldFile, oldRecord!)) {
      await _promote(source, oldFile, oldRecordBytes);
      return oldFile;
    }
    final sourceLength = await _validatedImageLength(suppliedFile);
    if (maxRetainedAssets <= 0) {
      _trackLimitHit('count', maxRetainedAssets);
      throw OfflineAssetStoreLimitException(maxRetainedBytes, reason: 'The retained asset count limit is full.');
    }
    if (sourceLength > maxRetainedBytes) {
      _trackLimitHit('bytes', maxRetainedBytes);
      throw OfflineAssetStoreLimitException(maxRetainedBytes);
    }

    final assets = await _assetsDirectory(create: true);
    final int accessedAt = _nextAccessMicros();
    final basename = '${_sourceId(source)}-$accessedAt-${_fileId++}.asset';
    final destination = File(path.join(assets.path, basename));
    final part = File('${destination.path}.part');
    try {
      await _copyAndFlush(suppliedFile, part, sourceLength);
      if (!await _verifiedFile(part) || await part.length() != sourceLength) {
        throw const FormatException('The retained asset copy is incomplete or invalid.');
      }
      // Only now, because [suppliedFile] can itself be a retained file that this evicts.
      await _makeRoom(manifest, source, sourceLength);
      await part.rename(destination.path);
      final relativePath = path.join('assets', basename);
      await manifest.write(source, <String, Object?>{
        'file': relativePath,
        'bytes': sourceLength,
        'accessedAt': accessedAt,
      });
      _undecodable.remove(source);
      _trackEntry(source, destination, sourceLength, accessedAt);
    } catch (_) {
      try {
        if (await part.exists()) await part.delete();
        if (await destination.exists()) await destination.delete();
      } on FileSystemException catch (cleanupError) {
        if (cleanupError.path != part.path && cleanupError.path != destination.path) rethrow;
      }
      rethrow;
    }
    // A published copy stays until the next sweep after it is unpublished, because Shortcuts still reads it by name.
    if (oldFile != null && oldFile.path != destination.path && await oldFile.exists()) {
      final String oldName = path.basename(oldFile.path);
      if ((await _publishedFiles()).contains(oldName)) {
        _preserved[oldName] = await oldFile.length();
        return destination;
      }
      try {
        await oldFile.delete();
      } on FileSystemException catch (cleanupError) {
        if (cleanupError.path != oldFile.path) rethrow;
      }
    }
    return destination;
  }

  /// Evicts least-recently-used entries until [incomingBytes] for [source] fit, in O(evicted) with the running counters.
  Future<void> _makeRoom(DurableJsonStore manifest, String source, int incomingBytes) async {
    final _RetainedEntry? replaced = _entries[source];
    Set<String>? published;
    bool replacedGoes = replaced != null;
    if (replaced != null || _preserved.isNotEmpty) {
      published = await _publishedFiles();
      await _dropUnpublished(published);
      // A published file stays on disk next to its newer copy, so it makes no room.
      if (replaced != null) replacedGoes = !published.contains(path.basename(replaced.file.path));
    }
    bool checked = false;
    while (true) {
      final int count = _entries.length + _preserved.length - (replacedGoes ? 1 : 0);
      final int bytes = _totalBytes - (replacedGoes ? replaced!.bytes : 0);
      if (count < maxRetainedAssets && bytes + incomingBytes <= maxRetainedBytes) return;
      published ??= await _publishedFiles();
      if (!checked) _checkFitsBesidePublished(published, incomingBytes);
      checked = true;
      final String? victim = _leastRecentlyUsed(except: source, kept: published);
      if (victim == null) return;
      await _evictEntry(manifest, victim);
    }
  }

  /// Refuses a file that has no room next to the published walls, before anything is evicted for it.
  void _checkFitsBesidePublished(Set<String> published, int incomingBytes) {
    int count = _preserved.length;
    int bytes = _totalBytes - _trackedBytes + incomingBytes;
    for (final _RetainedEntry entry in _entries.values) {
      if (!published.contains(path.basename(entry.file.path))) continue;
      count++;
      bytes += entry.bytes;
    }
    if (count >= maxRetainedAssets) {
      _trackLimitHit('count', maxRetainedAssets);
      throw OfflineAssetStoreLimitException(maxRetainedBytes, reason: 'The retained asset count limit is full.');
    }
    if (bytes > maxRetainedBytes) {
      _trackLimitHit('bytes', maxRetainedBytes);
      throw OfflineAssetStoreLimitException(maxRetainedBytes);
    }
  }

  /// Deletes the preserved files that no published wall uses any more.
  Future<void> _dropUnpublished(Set<String> published) async {
    final Directory assets = await _assetsDirectory(create: true);
    for (final String name in _preserved.keys.where((String name) => !published.contains(name)).toList()) {
      try {
        await File(path.join(assets.path, name)).delete();
      } on PathNotFoundException {
        // Already gone.
      } on FileSystemException {
        continue;
      }
      _preserved.remove(name);
    }
  }

  String? _leastRecentlyUsed({required Set<String> kept, String? except}) {
    for (final MapEntry<String, _RetainedEntry> entry in _entries.entries) {
      if (entry.key != except && !kept.contains(path.basename(entry.value.file.path))) return entry.key;
    }
    return null;
  }

  /// The names of the retained files that the published day and night walls use.
  static Future<Set<String>> _publishedFiles() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final Object? decoded = jsonDecode(prefs.getString(_publishedDayNightKey) ?? '{}');
      return decoded is Map ? decoded.values.whereType<String>().map(path.basename).toSet() : const <String>{};
    } catch (_) {
      return const <String>{};
    }
  }

  Future<void> _evictEntry(DurableJsonStore manifest, String key) async {
    final _RetainedEntry? victim = _entries[key];
    _untrackEntry(key);
    await manifest.delete(key);
    if (victim != null && await _isConfinedRetainedFile(victim.file) && await victim.file.exists()) {
      try {
        await victim.file.delete();
      } on FileSystemException catch (cleanupError) {
        if (cleanupError.path != victim.file.path) rethrow;
      }
    }
  }

  Future<void> _copyAndFlush(File source, File target, int expectedLength) async {
    final input = await source.open();
    final output = await target.open(mode: FileMode.writeOnly);
    var copied = 0;
    try {
      while (true) {
        final chunk = await input.read(64 * 1024);
        if (chunk.isEmpty) break;
        copied += chunk.length;
        if (copied > expectedLength || copied > maxRetainedBytes) {
          if (copied > maxRetainedBytes) {
            _trackLimitHit('bytes', maxRetainedBytes);
          }
          throw OfflineAssetStoreLimitException(maxRetainedBytes);
        }
        await output.writeFrom(chunk);
      }
      if (copied != expectedLength) throw const FileSystemException('Asset changed while it was being retained.');
      await output.flush();
    } finally {
      await input.close();
      await output.close();
    }
  }

  Future<void> _discardRecord(String source, Map<String, Object?> expectedRecord, File? file) => _serialize(() async {
    final manifest = await _manifest();
    final current = await manifest.read(source);
    if (current == null || current['file'] != expectedRecord['file'] || current['bytes'] != expectedRecord['bytes']) {
      return;
    }
    await manifest.delete(source);
    _untrackEntry(source);
    await _deleteDropped(file);
  });

  /// Deletes the file of a dropped record. The sweep counts a damaged file of a published wall as preserved, so that
  /// ends here too.
  Future<void> _deleteDropped(File? file) async {
    if (file == null || !await _isConfinedRetainedFile(file)) return;
    if (await file.exists()) await file.delete();
    _preserved.remove(path.basename(file.path));
  }

  Future<int> _validatedImageLength(File file) async {
    final length = await file.length();
    if (length <= 0) throw const FormatException('Cannot retain an empty image.');
    if (!await _verifiedFile(file)) throw const FormatException('Cannot retain unreadable or unsupported image bytes.');
    return length;
  }

  Future<bool> _verifiedFile(File file) async {
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
          await file.length() <= 0) {
        return false;
      }
      final handle = await file.open();
      late final Uint8List header;
      try {
        header = await handle.read(16);
      } finally {
        await handle.close();
      }
      return _isSupportedImage(header);
    } on FileSystemException {
      return false;
    }
  }

  static bool _isSupportedImageBytes(Uint8List bytes) {
    final int len = bytes.length;
    // JPEG: FF D8 FF
    if (len >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return true;
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (len >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return true;
    }
    // GIF8
    if (len >= 6 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) return true;
    // RIFF....WEBP
    if (len >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // BMP: BM
    if (len >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4d) return true;
    // ISO BMFF: ....ftyp(heic|heix|hevc|mif1|msf1|avif)
    if (len >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) {
      final int b8 = bytes[8];
      final int b9 = bytes[9];
      final int b10 = bytes[10];
      final int b11 = bytes[11];
      // heic / heix / hevc
      if (b8 == 0x68 && b9 == 0x65) {
        if (b10 == 0x69 && (b11 == 0x63 || b11 == 0x78)) return true;
        if (b10 == 0x76 && b11 == 0x63) return true;
      }
      // mif1 / msf1
      if (b8 == 0x6d && (b9 == 0x69 || b9 == 0x73) && b10 == 0x66 && b11 == 0x31) return true;
      // avif
      if (b8 == 0x61 && b9 == 0x76 && b10 == 0x69 && b11 == 0x66) return true;
    }
    return false;
  }

  bool _isSupportedImage(Uint8List bytes) => _isSupportedImageBytes(bytes);

  static List<(String key, String filePath, int bytes, int accessedAt)> _verifyRetainedFilesInIsolate(
    (String canonicalAssets, List<(String key, String filePath, int bytes, int recordedAt)> candidates) request,
  ) {
    final (String canonicalAssets, List<(String, String, int, int)> candidates) = request;
    final List<(String, String, int, int)> verified = <(String, String, int, int)>[];
    for (final (String key, String filePath, int expectedBytes, int recordedAt) in candidates) {
      try {
        if (expectedBytes <= 0) continue;
        if (FileSystemEntity.typeSync(filePath, followLinks: false) != FileSystemEntityType.file) continue;
        final File file = File(filePath);
        final String canonicalFile = file.resolveSymbolicLinksSync();
        if (!path.equals(path.dirname(canonicalFile), canonicalAssets) ||
            !path.equals(canonicalFile, path.join(canonicalAssets, path.basename(filePath)))) {
          continue;
        }
        final FileStat stat = file.statSync();
        if (stat.type != FileSystemEntityType.file || stat.size != expectedBytes) continue;
        final RandomAccessFile handle = file.openSync();
        late final Uint8List header;
        try {
          header = handle.readSync(16);
        } finally {
          handle.closeSync();
        }
        if (!_isSupportedImageBytes(header)) continue;
        final int touchedAt = stat.modified.microsecondsSinceEpoch;
        final int accessedAt = touchedAt > recordedAt ? touchedAt : recordedAt;
        verified.add((key, filePath, expectedBytes, accessedAt));
      } on FileSystemException {
        continue;
      }
    }
    return verified;
  }

  Future<bool> _matchesRecord(File file, Map<String, Object?> record) async {
    try {
      final expectedBytes = record['bytes'];
      if (expectedBytes is! int ||
          expectedBytes <= 0 ||
          !await _isConfinedRetainedFile(file) ||
          await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
          await file.length() != expectedBytes) {
        return false;
      }
      return await _verifiedFile(file);
    } on FileSystemException {
      return false;
    }
  }

  File? _fileForRecord(Map<String, Object?> record) {
    final relativePath = record['file'];
    if (relativePath is! String || path.isAbsolute(relativePath)) return null;
    final normalized = path.normalize(relativePath);
    if (!normalized.startsWith('assets${path.separator}') || path.split(normalized).length != 2) return null;
    final directory = _resolvedRoot;
    if (directory == null) return null;
    final candidate = File(path.join(directory.path, normalized));
    final relative = path.relative(candidate.path, from: directory.path);
    if (relative.startsWith('..${path.separator}') || path.isAbsolute(relative)) return null;
    return candidate;
  }

  Future<void> _ensureReady() {
    final existing = _ready;
    if (existing != null) return existing;
    final Future<void> ready = _sweep().then((_) {
      _isReady = true;
      _indexVersion.value++;
    });
    _ready = ready;
    return ready.catchError((Object error, StackTrace stackTrace) {
      if (identical(_ready, ready)) _ready = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  Future<void> _sweep() async {
    final root = await _rootDirectory();
    if (!await root.exists()) {
      _resetIndex();
      _manifestSwept = true;
      return;
    }
    final assets = Directory(path.join(root.path, 'assets'));
    if (await FileSystemEntity.type(assets.path, followLinks: false) == FileSystemEntityType.link ||
        !await assets.exists() ||
        !await _isConfinedAssetsDirectory(assets)) {
      _resetIndex();
      _manifestSwept = false;
      if (await root.exists()) {
        var hasJson = false;
        await for (final FileSystemEntity entity in root.list(followLinks: false)) {
          if (entity is File && path.extension(entity.path) == '.json') {
            hasJson = true;
            break;
          }
        }
        _manifestSwept = !hasJson;
      } else {
        _manifestSwept = true;
      }
      return;
    }
    final String canonicalAssets = await assets.resolveSymbolicLinks();
    final manifest = await _manifest();
    final records = await manifest.readAll();
    final List<(String, String, int, int)> candidates = <(String, String, int, int)>[];
    for (final entry in records.entries) {
      final file = _fileForRecord(entry.value);
      final Object? recordBytes = entry.value['bytes'];
      if (file != null && recordBytes is int && recordBytes > 0) {
        final Object? rawAccessed = entry.value['accessedAt'];
        candidates.add((entry.key, file.path, recordBytes, rawAccessed is int ? rawAccessed : 0));
      }
    }
    final List<(String, String, int, int)> verified = candidates.isEmpty
        ? const <(String, String, int, int)>[]
        : await compute(_verifyRetainedFilesInIsolate, (
            canonicalAssets,
            candidates,
          ), debugLabel: 'offlineAssets.sweep');
    final liveFiles = <String>{};
    final List<MapEntry<String, _RetainedEntry>> loaded = <MapEntry<String, _RetainedEntry>>[];
    final Set<String> verifiedKeys = <String>{};
    for (final (String key, String filePath, int recordBytes, int accessedAt) in verified) {
      if (accessedAt > _lastAccessMicros) _lastAccessMicros = accessedAt;
      verifiedKeys.add(key);
      final File file = File(filePath);
      liveFiles.add(path.normalize(filePath));
      loaded.add(
        MapEntry<String, _RetainedEntry>(
          key,
          _RetainedEntry(file: file, bytes: recordBytes, accessedAtMicros: accessedAt),
        ),
      );
    }
    loaded.sort((a, b) => a.value.accessedAtMicros.compareTo(b.value.accessedAtMicros));
    _resetIndex();
    _manifestSwept = true;
    for (final String key in records.keys) {
      if (!verifiedKeys.contains(key)) {
        _corruptManifestKeys.add(key);
      }
    }
    for (final MapEntry<String, _RetainedEntry> entry in loaded) {
      _entries[entry.key] = entry.value;
      _trackedBytes += entry.value.bytes;
    }
    final Set<String> published = await _publishedFiles();
    for (final String name in published) {
      final File file = File(path.join(assets.path, name));
      if (liveFiles.contains(path.normalize(file.path)) ||
          await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) {
        continue;
      }
      _preserved[name] = await file.length();
    }
    while (_entries.length + _preserved.length > maxRetainedAssets || _totalBytes > maxRetainedBytes) {
      final String? oldestKey = _leastRecentlyUsed(kept: published);
      if (oldestKey == null) break;
      final _RetainedEntry? victim = _entries[oldestKey];
      await _evictEntry(manifest, oldestKey);
      if (victim != null) liveFiles.remove(path.normalize(victim.file.path));
    }
    var scanned = 0;
    await for (final entity in assets.list(followLinks: false)) {
      if (scanned++ >= maxRetainedAssets * 2) break;
      if (entity is! File) continue;
      final normalized = path.normalize(entity.path);
      final isPart = path.extension(entity.path) == '.part';
      if (isPart || !liveFiles.contains(normalized)) {
        if (_preserved.containsKey(path.basename(entity.path))) continue;
        try {
          await entity.delete();
        } on FileSystemException {
          continue;
        }
      }
    }
  }

  Future<Directory> _rootDirectory() async {
    final root =
        _directoryOverride ??
        Directory(path.join((await getApplicationSupportDirectory()).path, 'prism', 'offline', 'assets'));
    _resolvedRoot = root;
    return root;
  }

  Future<Directory> _assetsDirectory({required bool create}) async {
    final root = await _rootDirectory();
    if (create) await root.create(recursive: true);
    if (!await root.exists()) throw FileSystemException('Retained root does not exist.', root.path);
    final assets = Directory(path.join(root.path, 'assets'));
    final type = await FileSystemEntity.type(assets.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw FileSystemException('Retained assets directory must not be a symlink.', assets.path);
    }
    if (create && type == FileSystemEntityType.notFound) await assets.create(recursive: true);
    if (!await _isConfinedAssetsDirectory(assets)) {
      throw FileSystemException('Retained assets directory is outside the retained root.', assets.path);
    }
    return assets;
  }

  Future<bool> _isConfinedAssetsDirectory(Directory assets) async {
    try {
      if (await FileSystemEntity.type(assets.path, followLinks: false) != FileSystemEntityType.directory) return false;
      final root = await _rootDirectory();
      final canonicalRoot = await root.resolveSymbolicLinks();
      final canonicalAssets = await assets.resolveSymbolicLinks();
      return path.equals(canonicalAssets, path.join(canonicalRoot, 'assets'));
    } on FileSystemException {
      return false;
    }
  }

  Future<bool> _isConfinedRetainedFile(File file) async {
    try {
      final assets = await _assetsDirectory(create: false);
      if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) return false;
      final canonicalAssets = await assets.resolveSymbolicLinks();
      final canonicalFile = await file.resolveSymbolicLinks();
      return path.equals(path.dirname(canonicalFile), canonicalAssets) &&
          path.equals(canonicalFile, path.join(canonicalAssets, path.basename(file.path)));
    } on FileSystemException {
      return false;
    }
  }

  Future<DurableJsonStore> _manifest() =>
      _manifestStore ??= _rootDirectory().then((root) => DurableJsonStore('asset_manifest', directory: root));

  BaseCacheManager get _cacheManager => _cacheManagerOverride ?? PrismFullImageCache.instance;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _writeTail.then((_) => operation());
    _writeTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static String _sourceId(String source) => sha256.convert(utf8.encode(source)).toString();

  static void _trackLimitHit(String limitKind, int limitValue) {
    try {
      unawaited(
        analytics
            .track(OfflineAssetLimitHitEvent(limitKind: limitKind, limitValue: limitValue))
            .catchError((Object _) {}),
      );
    } catch (_) {
      // Telemetry never interferes with offline storage limits.
    }
  }
}

class _RetainedEntry {
  const _RetainedEntry({required this.file, required this.bytes, required this.accessedAtMicros});

  final File file;
  final int bytes;
  final int accessedAtMicros;
}

class _PendingRetain {
  late Future<File> future;
  bool cancelled = false;
}

class OfflineAssetRetainCancelledException implements Exception {
  const OfflineAssetRetainCancelledException(this.source);

  final String source;

  @override
  String toString() => 'The pending retain for $source was cancelled.';
}

class OfflineAssetStoreLimitException implements Exception {
  const OfflineAssetStoreLimitException(this.limit, {this.reason = 'The retained asset byte limit is full.'});

  final int limit;
  final String reason;

  @override
  String toString() => 'OfflineAssetStoreLimitException($limit): $reason';
}

class OfflineAssetUnavailableException implements Exception {
  const OfflineAssetUnavailableException(this.source);

  final String source;

  @override
  String toString() => 'No local asset is available for $source.';
}
