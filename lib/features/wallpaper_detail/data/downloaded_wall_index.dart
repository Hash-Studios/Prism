import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

typedef DownloadedWallRef = ({String id, WallpaperSource source});

/// Maps a downloaded file back to its wallpaper, so Downloads can open the detail screen.
/// Prism files keep their upload name, so only downloads made after this index existed resolve.
@lazySingleton
class DownloadedWallIndex {
  DownloadedWallIndex(this._settingsLocal, {@ignoreParam String Function()? ownerId})
    : _ownerId = ownerId ?? (() => app_state.prismUser.id);

  final SettingsLocalDataSource _settingsLocal;
  final String Function() _ownerId;

  String? _cachedRaw;
  _ParsedDownloadedWallIndex? _cachedIndex;

  static const String _key = 'downloaded_walls_v1';

  /// Bumps when the saved-downloads index changes, so button prices drop once an original is saved.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static final RegExp _copySuffix = RegExp(r' \(\d+\)$');
  static final RegExp _historicalTintSuffix = RegExp(r'_tint-[0-9a-f]{6}(?: \(\d+\))?$', caseSensitive: false);
  static final RegExp _wallhavenName = RegExp(r'^wallhaven-([a-z0-9]+)(?:\.(?:jpeg|jpg|png|webp|gif))?$');
  static final RegExp _pexelsName = RegExp(r'^pexels-photo-(\d+)(?:\.(?:jpeg|jpg|png|webp|gif))?$');

  String get _currentOwner => _ownerId().trim().isEmpty ? 'guest' : _ownerId().trim();

  _ParsedDownloadedWallIndex _ensureIndex() {
    final String raw = _settingsLocal.get<String>(_key, defaultValue: '{}');
    final _ParsedDownloadedWallIndex? cached = _cachedIndex;
    if (cached != null && (identical(raw, _cachedRaw) || raw == _cachedRaw)) {
      return cached;
    }
    final _ParsedDownloadedWallIndex parsed = _parseRaw(raw);
    _cachedRaw = raw;
    _cachedIndex = parsed;
    return parsed;
  }

  _ParsedDownloadedWallIndex _parseRaw(String raw) {
    try {
      final Object? decoded = json.decode(raw);
      return decoded is Map ? _parseMap(Map<String, Object?>.from(decoded)) : _ParsedDownloadedWallIndex.empty;
    } catch (_) {
      return _ParsedDownloadedWallIndex.empty;
    }
  }

  _ParsedDownloadedWallIndex _parseMap(Map<String, Object?> rawMap) {
    final Map<(String, String), Set<DownloadedWallRef>> identitiesByOwnerAndLink =
        <(String, String), Set<DownloadedWallRef>>{};
    final Set<(String, String, String, WallpaperSource)> acquiredTuples = <(String, String, String, WallpaperSource)>{};
    final Map<(String, String), Set<DownloadedWallRef>> exactIdentitiesByOwnerAndBaseName =
        <(String, String), Set<DownloadedWallRef>>{};
    final Map<(String, String), Set<DownloadedWallRef>> normalizedIdentitiesByOwnerAndBaseName =
        <(String, String), Set<DownloadedWallRef>>{};
    final Map<String, Set<DownloadedWallRef>> legacyIdentitiesByNormalizedBaseName = <String, Set<DownloadedWallRef>>{};
    final Map<String, Set<String>> allIdentityKeysByNormalizedBaseName = <String, Set<String>>{};
    final Map<(String, String, WallpaperSource), Set<String>> originalBaseNamesByOwnerAndIdentity =
        <(String, String, WallpaperSource), Set<String>>{};
    final Map<(String, String, WallpaperSource, String), Set<String>> linksByOwnerIdentityAndNormalizedBaseName =
        <(String, String, WallpaperSource, String), Set<String>>{};

    for (final MapEntry<String, Object?> entry in rawMap.entries) {
      final _AcquiredWall? record = _decode(entry.key, entry.value);
      if (record != null) {
        final DownloadedWallRef ref = (id: record.id, source: record.source);
        final String baseName = downloadBaseName(record.link);
        final String normalizedBaseName = _withoutCopySuffix(baseName);
        identitiesByOwnerAndLink.putIfAbsent((record.owner, record.link), () => <DownloadedWallRef>{}).add(ref);
        acquiredTuples.add((record.owner, record.link, record.id, record.source));
        exactIdentitiesByOwnerAndBaseName.putIfAbsent((record.owner, baseName), () => <DownloadedWallRef>{}).add(ref);
        normalizedIdentitiesByOwnerAndBaseName
            .putIfAbsent((record.owner, baseName), () => <DownloadedWallRef>{})
            .add(ref);
        normalizedIdentitiesByOwnerAndBaseName
            .putIfAbsent((record.owner, normalizedBaseName), () => <DownloadedWallRef>{})
            .add(ref);
        allIdentityKeysByNormalizedBaseName
            .putIfAbsent(normalizedBaseName, () => <String>{})
            .add('${record.id}\u0000${record.source.wireValue}');
        if (record.original) {
          originalBaseNamesByOwnerAndIdentity
              .putIfAbsent((record.owner, record.id, record.source), () => <String>{})
              .add(baseName);
        }
        linksByOwnerIdentityAndNormalizedBaseName
            .putIfAbsent((record.owner, record.id, record.source, normalizedBaseName), () => <String>{})
            .add(record.link);
      }
      final Object? value = entry.value;
      if (value is Map) {
        final Object? id = value['id'];
        final WallpaperSource source = WallpaperSourceX.fromWire(value['source']);
        if (id is String && id.isNotEmpty && source != WallpaperSource.unknown) {
          final String normalizedKey = _withoutCopySuffix(p.basenameWithoutExtension(entry.key));
          legacyIdentitiesByNormalizedBaseName.putIfAbsent(normalizedKey, () => <DownloadedWallRef>{}).add((
            id: id,
            source: source,
          ));
          allIdentityKeysByNormalizedBaseName
              .putIfAbsent(normalizedKey, () => <String>{})
              .add('$id\u0000${source.wireValue}');
        }
      }
    }

    return _ParsedDownloadedWallIndex(
      rawMap: rawMap,
      identitiesByOwnerAndLink: identitiesByOwnerAndLink,
      acquiredTuples: acquiredTuples,
      exactIdentitiesByOwnerAndBaseName: exactIdentitiesByOwnerAndBaseName,
      normalizedIdentitiesByOwnerAndBaseName: normalizedIdentitiesByOwnerAndBaseName,
      legacyIdentitiesByNormalizedBaseName: legacyIdentitiesByNormalizedBaseName,
      allIdentityKeysByNormalizedBaseName: allIdentityKeysByNormalizedBaseName,
      originalBaseNamesByOwnerAndIdentity: originalBaseNamesByOwnerAndIdentity,
      linksByOwnerIdentityAndNormalizedBaseName: linksByOwnerIdentityAndNormalizedBaseName,
    );
  }

  Future<void> remember({
    required String link,
    required String id,
    required WallpaperSource source,
    String? ownerId,
    bool original = true,
  }) async {
    final String requestedOwner = (ownerId ?? _ownerId()).trim();
    final String owner = requestedOwner.isEmpty ? 'guest' : requestedOwner;
    if (link.trim().isEmpty || id.trim().isEmpty || source == WallpaperSource.unknown) return;
    final Map<String, Object?> index = Map<String, Object?>.of(_ensureIndex().rawMap);
    final String key = _acquisitionKey(owner: owner, link: link, id: id, source: source);
    final bool alreadyOriginal = _decode(key, index[key])?.original ?? false;
    index[key] = <String, Object?>{
      'owner': owner,
      'link': link,
      'id': id,
      'source': source.wireValue,
      'acquired': true,
      'original': original || alreadyOriginal,
    };
    final String encoded = json.encode(index);
    try {
      await _settingsLocal.set(_key, encoded);
      _cachedRaw = encoded;
      _cachedIndex = _parseMap(index);
      changes.value++;
    } catch (error, stackTrace) {
      logger.w('Unable to remember downloaded wallpaper', error: error, stackTrace: stackTrace);
    }
  }

  bool has(String link) => (_ensureIndex().identitiesByOwnerAndLink[(_currentOwner, link)]?.length ?? 0) == 1;

  bool hasAcquired({required String link, required String id, required WallpaperSource source}) =>
      _ensureIndex().acquiredTuples.contains((_currentOwner, link, id, source));

  /// The index says this account saved the original of the wall. The file can be gone, so check it before use.
  bool hasOriginal({required String id, required WallpaperSource source}) {
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    final Set<String>? names = index.originalBaseNamesByOwnerAndIdentity[(_currentOwner, id, source)];
    if (names == null || names.isEmpty) return false;
    return names.any((name) => !_hasAmbiguousBasename(name, index: index));
  }

  /// Legacy recovery evidence only. Index metadata must also resolve to a current, decodable native image.
  Future<bool> hasVerifiedLegacyNativeFile(String link) async {
    final String expectedName = downloadBaseName(link);
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    final Object? legacyValue = index.rawMap[expectedName];
    if (legacyValue is! Map ||
        legacyValue['id'] is! String ||
        (legacyValue['id'] as String).isEmpty ||
        WallpaperSourceX.fromWire(legacyValue['source']) == WallpaperSource.unknown ||
        _hasAmbiguousBasename(expectedName, index: index)) {
      return false;
    }

    final File? file = await _listedFileForName(expectedName);
    if (file == null) return false;
    ui.Codec? codec;
    try {
      final bytes = await file.readAsBytes();
      codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      frame.image.dispose();
      return true;
    } catch (_) {
      return false;
    } finally {
      codec?.dispose();
    }
  }

  /// Forgets everything. Used by Clear downloads and when the account data is wiped.
  Future<void> clear() async {
    try {
      await _settingsLocal.set(_key, '{}');
      _cachedRaw = '{}';
      _cachedIndex = _ParsedDownloadedWallIndex.empty;
      changes.value++;
    } catch (error, stackTrace) {
      logger.w('Unable to clear the downloaded wallpaper index', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> clearOwner(String userId) async {
    final String requestedOwner = userId.trim().isEmpty ? 'guest' : userId.trim();
    final Map<String, Object?> index = Map<String, Object?>.of(_ensureIndex().rawMap);
    final List<String> ownedKeys = index.entries
        .where((entry) => _decode(entry.key, entry.value)?.owner == requestedOwner)
        .map((entry) => entry.key)
        .toList(growable: false);
    if (ownedKeys.isEmpty) return;
    for (final String key in ownedKeys) {
      index.remove(key);
    }
    final String encoded = json.encode(index);
    try {
      await _settingsLocal.set(_key, encoded);
      _cachedRaw = encoded;
      _cachedIndex = _parseMap(index);
      changes.value++;
    } catch (error, stackTrace) {
      logger.w(
        'Unable to clear downloaded wallpaper acquisitions for an account',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Drops the entries of deleted files. An entry stays while a file that still exists uses it, so deleting
  /// `name.jpg` keeps the entry for `name (1).jpg`. [remainingPaths] are the files that are left.
  Future<void> forget(Iterable<String> deletedPaths, {required Iterable<String> remainingPaths}) async {
    final Set<String> remaining = remainingPaths.map(p.basenameWithoutExtension).toSet();
    final Set<String> stillUsed = <String>{...remaining, ...remaining.map(_withoutCopySuffix)};
    final Set<String> candidates = deletedPaths.map(p.basenameWithoutExtension).expand((name) {
      return <String>{name, _withoutCopySuffix(name)};
    }).toSet()..removeAll(stillUsed);
    final Map<String, Object?> index = Map<String, Object?>.of(_ensureIndex().rawMap);
    final Iterable<String> removable = index.entries
        .where((entry) {
          final _AcquiredWall? record = _decode(entry.key, entry.value);
          if (record == null) {
            final Object? value = entry.value;
            return value is Map &&
                value['id'] is String &&
                WallpaperSourceX.fromWire(value['source']) != WallpaperSource.unknown &&
                candidates.contains(entry.key);
          }
          if (record.owner != _currentOwner) return false;
          final String name = downloadBaseName(record.link);
          return candidates.contains(name);
        })
        .map((entry) => entry.key);
    final List<String> keys = removable.toList(growable: false);
    if (keys.isEmpty) return;
    keys.forEach(index.remove);
    final String encoded = json.encode(index);
    try {
      await _settingsLocal.set(_key, encoded);
      _cachedRaw = encoded;
      _cachedIndex = _parseMap(index);
      changes.value++;
    } catch (error, stackTrace) {
      logger.w('Unable to forget deleted wallpapers', error: error, stackTrace: stackTrace);
    }
  }

  static String _withoutCopySuffix(String name) => name.replaceFirst(_copySuffix, '');

  DownloadedWallRef? resolve(String filePath) {
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    final String owner = _currentOwner;
    final String name = p.basenameWithoutExtension(filePath);
    final String withoutCopySuffix = _withoutCopySuffix(name);
    final Set<DownloadedWallRef>? exactIdentities = index.exactIdentitiesByOwnerAndBaseName[(owner, name)];
    if (exactIdentities != null && exactIdentities.isNotEmpty) {
      return exactIdentities.length == 1 ? exactIdentities.single : null;
    }

    final Set<DownloadedWallRef>? normalized = index.normalizedIdentitiesByOwnerAndBaseName[(owner, withoutCopySuffix)];
    final Set<DownloadedWallRef>? legacy = index.legacyIdentitiesByNormalizedBaseName[withoutCopySuffix];
    if ((normalized != null && normalized.isNotEmpty) || (legacy != null && legacy.isNotEmpty)) {
      final Set<DownloadedWallRef> uniqueIdentities = <DownloadedWallRef>{
        if (normalized != null) ...normalized,
        if (legacy != null) ...legacy,
      };
      if (uniqueIdentities.length == 1) return uniqueIdentities.single;
      if (uniqueIdentities.length > 1) return null;
    }

    final String? wallhavenId = _wallhavenName.firstMatch(withoutCopySuffix)?.group(1);
    if (wallhavenId != null) return (id: wallhavenId, source: WallpaperSource.wallhaven);
    final String? pexelsId = _pexelsName.firstMatch(withoutCopySuffix)?.group(1);
    if (pexelsId != null) return (id: pexelsId, source: WallpaperSource.pexels);
    return null;
  }

  /// Recovers the stable acquisition key of a reopened local copy, without promoting it to an original.
  String? acquiredIdentityForLocalFile({
    required String filePath,
    required String id,
    required WallpaperSource source,
  }) {
    final String name = _withoutCopySuffix(p.basenameWithoutExtension(filePath));
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    if (!File(filePath).existsSync() || _hasAmbiguousBasename(name, index: index)) return null;
    final Set<String>? links = index.linksByOwnerIdentityAndNormalizedBaseName[(_currentOwner, id, source, name)];
    return links != null && links.length == 1 ? links.single : null;
  }

  Future<File?> localFileFor({required String link, required String id, required WallpaperSource source}) async {
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    final String expectedName = downloadBaseName(link);
    final bool currentIdentity = index.acquiredTuples.contains((_currentOwner, link, id, source));
    final Object? legacyValue = index.rawMap[expectedName];
    final bool legacyIdentity =
        legacyValue is Map && legacyValue['id'] == id && WallpaperSourceX.fromWire(legacyValue['source']) == source;
    if ((!currentIdentity && !legacyIdentity) || _hasAmbiguousBasename(expectedName, index: index)) return null;

    return _listedFileForName(expectedName);
  }

  Future<File?> localFileForIdentity({required String id, required WallpaperSource source}) async {
    final String owner = _currentOwner;
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    final Set<String> names = index.originalBaseNamesByOwnerAndIdentity[(owner, id, source)] ?? const <String>{};
    final Map<String, File> files = <String, File>{};
    for (final String name in names) {
      if (_hasAmbiguousBasename(name, index: index)) continue;
      final File? file = await _listedFileForName(name);
      if (_currentOwner != owner) return null;
      if (file != null) files[file.path] = file;
    }
    return files.length == 1 ? files.values.single : null;
  }

  Future<File?> localFileForLink(String link) async {
    final _ParsedDownloadedWallIndex index = _ensureIndex();
    if ((index.identitiesByOwnerAndLink[(_currentOwner, link)]?.length ?? 0) != 1) return null;
    final String expectedName = downloadBaseName(link);
    if (_hasAmbiguousBasename(expectedName, index: index)) return null;
    return _listedFileForName(expectedName);
  }

  bool _hasAmbiguousBasename(String expectedName, {_ParsedDownloadedWallIndex? index}) {
    final _ParsedDownloadedWallIndex resolved = index ?? _ensureIndex();
    final String normalizedName = _withoutCopySuffix(expectedName);
    return (resolved.allIdentityKeysByNormalizedBaseName[normalizedName]?.length ?? 0) > 1;
  }

  Future<File?> _listedFileForName(String expectedName) async {
    try {
      final DownloadItemsResult result = await PrismMediaHostApi().listDownloads();
      if (!result.success) return null;
      final List<File> matches = result.items
          .where((filePath) {
            final String name = p.basenameWithoutExtension(filePath);
            return name == expectedName || _withoutCopySuffix(name) == expectedName;
          })
          .map(File.new)
          .where((file) => file.existsSync())
          .toList(growable: false);
      return matches.length == 1 ? matches.single : null;
    } catch (error, stackTrace) {
      logger.w('Could not resolve an existing native download', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  _AcquiredWall? _decode(String key, Object? value) {
    if (!key.startsWith('acquired:') || value is! Map) return null;
    final Object? owner = value['owner'];
    final Object? link = value['link'];
    final Object? id = value['id'];
    final WallpaperSource source = WallpaperSourceX.fromWire(value['source']);
    if (owner is! String || owner.isEmpty || link is! String || link.isEmpty || id is! String || id.isEmpty) {
      return null;
    }
    if (source == WallpaperSource.unknown || value['acquired'] != true) return null;
    return _AcquiredWall(
      owner: owner,
      link: link,
      id: id,
      source: source,
      original:
          value['original'] == true ||
          (value['original'] == null && !_historicalTintSuffix.hasMatch(downloadBaseName(link))),
    );
  }

  String _acquisitionKey({
    required String owner,
    required String link,
    required String id,
    required WallpaperSource source,
  }) => 'acquired:${base64Url.encode(utf8.encode(json.encode(<String>[owner, source.wireValue, id, link])))}';
}

class _ParsedDownloadedWallIndex {
  const _ParsedDownloadedWallIndex({
    required this.rawMap,
    required this.identitiesByOwnerAndLink,
    required this.acquiredTuples,
    required this.exactIdentitiesByOwnerAndBaseName,
    required this.normalizedIdentitiesByOwnerAndBaseName,
    required this.legacyIdentitiesByNormalizedBaseName,
    required this.allIdentityKeysByNormalizedBaseName,
    required this.originalBaseNamesByOwnerAndIdentity,
    required this.linksByOwnerIdentityAndNormalizedBaseName,
  });

  static const _ParsedDownloadedWallIndex empty = _ParsedDownloadedWallIndex(
    rawMap: <String, Object?>{},
    identitiesByOwnerAndLink: <(String, String), Set<DownloadedWallRef>>{},
    acquiredTuples: <(String, String, String, WallpaperSource)>{},
    exactIdentitiesByOwnerAndBaseName: <(String, String), Set<DownloadedWallRef>>{},
    normalizedIdentitiesByOwnerAndBaseName: <(String, String), Set<DownloadedWallRef>>{},
    legacyIdentitiesByNormalizedBaseName: <String, Set<DownloadedWallRef>>{},
    allIdentityKeysByNormalizedBaseName: <String, Set<String>>{},
    originalBaseNamesByOwnerAndIdentity: <(String, String, WallpaperSource), Set<String>>{},
    linksByOwnerIdentityAndNormalizedBaseName: <(String, String, WallpaperSource, String), Set<String>>{},
  );

  final Map<String, Object?> rawMap;
  final Map<(String, String), Set<DownloadedWallRef>> identitiesByOwnerAndLink;
  final Set<(String, String, String, WallpaperSource)> acquiredTuples;
  final Map<(String, String), Set<DownloadedWallRef>> exactIdentitiesByOwnerAndBaseName;
  final Map<(String, String), Set<DownloadedWallRef>> normalizedIdentitiesByOwnerAndBaseName;
  final Map<String, Set<DownloadedWallRef>> legacyIdentitiesByNormalizedBaseName;
  final Map<String, Set<String>> allIdentityKeysByNormalizedBaseName;
  final Map<(String, String, WallpaperSource), Set<String>> originalBaseNamesByOwnerAndIdentity;
  final Map<(String, String, WallpaperSource, String), Set<String>> linksByOwnerIdentityAndNormalizedBaseName;
}

class _AcquiredWall {
  const _AcquiredWall({
    required this.owner,
    required this.link,
    required this.id,
    required this.source,
    required this.original,
  });

  final String owner;
  final String link;
  final String id;
  final WallpaperSource source;
  final bool original;
}
