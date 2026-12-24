import 'dart:convert';

import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:injectable/injectable.dart';

String buildInAppNotificationId({
  required String title,
  required String body,
  required String pageName,
  required String url,
  required DateTime createdAt,
}) {
  return '${title.trim()}|${body.trim()}|${pageName.trim()}|${url.trim()}|${createdAt.toUtc().toIso8601String()}';
}

@lazySingleton
class NotificationsLocalDataSource {
  NotificationsLocalDataSource() : this._(DurableJsonStore('notification_inbox'));

  NotificationsLocalDataSource.withStore(DurableJsonStore store) : this._(store);

  NotificationsLocalDataSource._(this._store);

  static const int _schemaVersion = 1;
  static const int _maxItems = 500;
  static const int _maxEncodedRecordBytes = 900 * 1024;

  final DurableJsonStore _store;
  String _ownerId = 'guest';
  int _ownerGeneration = 0;
  Future<void> _writeTail = Future<void>.value();

  String? _cachedOwnerId;
  int? _cachedGeneration;
  int _cacheVersion = 0;
  List<InAppNotificationEntity>? _cachedItems;
  List<Map<String, Object?>>? _cachedEncodedItems;
  List<int>? _cachedItemByteLengths;
  DateTime? _cachedLastFetchAtUtc;

  String get ownerId => _ownerId;
  int get ownerGeneration => _ownerGeneration;

  void setOwner(String ownerId) {
    final normalized = ownerId.trim().isEmpty ? 'guest' : ownerId.trim();
    if (_ownerId == normalized) return;
    _ownerId = normalized;
    _ownerGeneration++;
    _invalidateCache();
  }

  Future<void> clearForUser(String userId) {
    final normalized = userId.trim();
    if (normalized.isEmpty) return Future<void>.value();
    if (_ownerId == normalized) {
      _ownerGeneration++;
      _invalidateCache();
    }
    return _serialize(() => _store.delete(_keyFor(normalized)));
  }

  String _keyFor(String ownerId) => 'owner:${base64Url.encode(utf8.encode(ownerId))}';

  bool _hasCacheFor(String owner, int generation) =>
      _cachedOwnerId == owner && _cachedGeneration == generation && _cachedItems != null;

  void _invalidateCache() {
    _cacheVersion++;
    _cachedOwnerId = null;
    _cachedGeneration = null;
    _cachedItems = null;
    _cachedEncodedItems = null;
    _cachedItemByteLengths = null;
    _cachedLastFetchAtUtc = null;
  }

  void _storeCache(
    String owner,
    int generation, {
    required List<InAppNotificationEntity> items,
    required List<Map<String, Object?>> encodedItems,
    required List<int> itemByteLengths,
    required DateTime? lastFetchAtUtc,
  }) {
    if (!_isCurrent(owner, generation)) return;
    _cacheVersion++;
    _cachedOwnerId = owner;
    _cachedGeneration = generation;
    _cachedItems = List<InAppNotificationEntity>.unmodifiable(items);
    _cachedEncodedItems = encodedItems;
    _cachedItemByteLengths = itemByteLengths;
    _cachedLastFetchAtUtc = lastFetchAtUtc;
  }

  Future<({Map<String, Object?> record, List<InAppNotificationEntity> items, DateTime? lastFetchAtUtc})> _loadCurrent(
    String owner,
    int generation,
    String key,
  ) async {
    if (_hasCacheFor(owner, generation)) {
      final Map<String, Object?> record = <String, Object?>{
        'schemaVersion': _schemaVersion,
        if (_cachedLastFetchAtUtc != null) 'lastFetchAtUtc': _cachedLastFetchAtUtc!.toUtc().toIso8601String(),
        'items': _cachedEncodedItems,
      };
      return (record: record, items: _cachedItems!, lastFetchAtUtc: _cachedLastFetchAtUtc);
    }
    final Map<String, Object?>? disk = await _store.read(key);
    final Map<String, Object?> record = disk != null
        ? Map<String, Object?>.of(disk)
        : <String, Object?>{'schemaVersion': _schemaVersion};
    final List<InAppNotificationEntity> items = _decodeItems(record['items']);
    final Object? rawFetch = record['lastFetchAtUtc'];
    final DateTime? lastFetch = rawFetch is String ? DateTime.tryParse(rawFetch)?.toUtc() : null;
    return (record: record, items: items, lastFetchAtUtc: lastFetch);
  }

  Future<void> _writeBoundedRecord({
    required String owner,
    required int generation,
    required String key,
    required Map<String, Object?> record,
    required List<InAppNotificationEntity> items,
    required DateTime? lastFetchAtUtc,
  }) async {
    final ({List<InAppNotificationEntity> entities, List<Map<String, Object?>> encoded, List<int> itemBytes}) bounded =
        _boundItems(items, key, record);
    record['items'] = bounded.encoded;
    await _store.write(key, record);
    _storeCache(
      owner,
      generation,
      items: bounded.entities,
      encodedItems: bounded.encoded,
      itemByteLengths: bounded.itemBytes,
      lastFetchAtUtc: lastFetchAtUtc,
    );
  }

  Future<List<InAppNotificationEntity>> readAll() async {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    if (_hasCacheFor(owner, generation)) {
      return List<InAppNotificationEntity>.of(_cachedItems!, growable: false);
    }
    final int cacheVersionBeforeRead = _cacheVersion;
    final String key = _keyFor(owner);
    final record = await _store.read(key);
    if (!_isCurrent(owner, generation)) return const <InAppNotificationEntity>[];
    final List<InAppNotificationEntity> items = _decodeItems(record?['items']);
    final Object? rawFetch = record?['lastFetchAtUtc'];
    final DateTime? lastFetch = rawFetch is String ? DateTime.tryParse(rawFetch)?.toUtc() : null;
    if (_cacheVersion == cacheVersionBeforeRead) {
      final List<Map<String, Object?>> encoded = <Map<String, Object?>>[
        for (final InAppNotificationEntity item in items) _encode(item),
      ];
      final List<int> itemBytes = <int>[
        for (final Map<String, Object?> e in encoded) utf8.encode(jsonEncode(e)).length,
      ];
      _storeCache(
        owner,
        generation,
        items: items,
        encodedItems: encoded,
        itemByteLengths: itemBytes,
        lastFetchAtUtc: lastFetch,
      );
    }
    return items;
  }

  Future<void> writeAll(List<InAppNotificationEntity> items) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (!_isCurrent(owner, generation)) return;
      final current = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation)) return;
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: current.record,
        items: items,
        lastFetchAtUtc: current.lastFetchAtUtc,
      );
    });
  }

  Future<void> replaceAllPreservingReadState(
    List<InAppNotificationEntity> incoming, {
    required Future<List<InAppNotificationEntity>> Function(List<InAppNotificationEntity> items) filterRemoved,
    required bool Function() isCurrentSession,
  }) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (!_isCurrent(owner, generation) || !isCurrentSession()) return;
      final loaded = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation) || !isCurrentSession()) return;
      final List<InAppNotificationEntity> current = loaded.items;
      final Map<String, DateTime> readAt = {
        for (final item in current.where((item) => item.read)) item.id: item.createdAt,
      };
      final Set<String> incomingIds = incoming.map((item) => item.id).toSet();
      final List<InAppNotificationEntity> localOnly = current
          .where((item) => item.id.startsWith('local_') && !incomingIds.contains(item.id))
          .toList();
      final List<InAppNotificationEntity> filtered = await filterRemoved(<InAppNotificationEntity>[
        ...incoming,
        ...localOnly,
      ]);
      if (!_isCurrent(owner, generation) || !isCurrentSession()) return;
      final List<InAppNotificationEntity> merged =
          filtered.map((item) => _stillRead(readAt[item.id], item) ? item.copyWith(read: true) : item).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!_isCurrent(owner, generation) || !isCurrentSession()) return;
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: loaded.record,
        items: merged,
        lastFetchAtUtc: loaded.lastFetchAtUtc,
      );
    });
  }

  /// Atomically prunes blocked actors, merges [incoming] (either full replacement or incremental upsert), and updates
  /// `lastFetchAtUtc` in a single disk write.
  Future<void> applySyncResult({
    required List<InAppNotificationEntity> incoming,
    required bool replaceAll,
    required DateTime fetchedAtUtc,
    bool Function(InAppNotificationEntity item)? prunePredicate,
    Future<List<InAppNotificationEntity>> Function(List<InAppNotificationEntity> items)? filterRemoved,
    bool Function()? isCurrentSession,
  }) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    final DateTime utc = fetchedAtUtc.toUtc();
    return _serialize(() async {
      if (!_isCurrent(owner, generation) || !(isCurrentSession?.call() ?? true)) return;
      final loaded = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation) || !(isCurrentSession?.call() ?? true)) return;
      final List<InAppNotificationEntity> current = prunePredicate == null
          ? loaded.items
          : loaded.items.where((item) => !prunePredicate(item)).toList(growable: false);

      final List<InAppNotificationEntity> merged;
      if (replaceAll) {
        final Map<String, DateTime> readAt = <String, DateTime>{
          for (final item in current.where((item) => item.read)) item.id: item.createdAt,
        };
        final Set<String> incomingIds = incoming.map((item) => item.id).toSet();
        final List<InAppNotificationEntity> localOnly = current
            .where((item) => item.id.startsWith('local_') && !incomingIds.contains(item.id))
            .toList(growable: false);
        final List<InAppNotificationEntity> combined = <InAppNotificationEntity>[...incoming, ...localOnly];
        final List<InAppNotificationEntity> filtered = filterRemoved == null ? combined : await filterRemoved(combined);
        if (!_isCurrent(owner, generation) || !(isCurrentSession?.call() ?? true)) return;
        merged = filtered.map((item) => _stillRead(readAt[item.id], item) ? item.copyWith(read: true) : item).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      } else {
        final Map<String, InAppNotificationEntity> byId = <String, InAppNotificationEntity>{
          for (final item in current) item.id: item,
        };
        for (final item in incoming) {
          final previous = byId[item.id];
          byId[item.id] = previous != null && previous.read && _stillRead(previous.createdAt, item)
              ? item.copyWith(read: true)
              : item;
        }
        merged = byId.values.toList(growable: false)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      }

      if (!_isCurrent(owner, generation) || !(isCurrentSession?.call() ?? true)) return;
      loaded.record['lastFetchAtUtc'] = utc.toIso8601String();
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: loaded.record,
        items: merged,
        lastFetchAtUtc: utc,
      );
    });
  }

  Future<void> upsertAll(List<InAppNotificationEntity> incoming) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (!_isCurrent(owner, generation)) return;
      final loaded = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation)) return;
      final existing = loaded.items;
      final byId = <String, InAppNotificationEntity>{for (final item in existing) item.id: item};
      for (final item in incoming) {
        final previous = byId[item.id];
        byId[item.id] = previous != null && previous.read && _stillRead(previous.createdAt, item)
            ? item.copyWith(read: true)
            : item;
      }
      final merged = byId.values.toList(growable: false)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: loaded.record,
        items: merged,
        lastFetchAtUtc: loaded.lastFetchAtUtc,
      );
    });
  }

  /// A doc the server rewrote with a newer time (the daily tips item) is news again, so it turns unread.
  static bool _stillRead(DateTime? readCreatedAt, InAppNotificationEntity item) =>
      readCreatedAt != null && !item.createdAt.isAfter(readCreatedAt);

  Future<void> markAsRead(String id) => _updateItems(
    (items) => items.map((item) => item.id == id ? item.copyWith(read: true) : item).toList(growable: false),
  );

  Future<void> deleteById(String id) =>
      _updateItems((items) => items.where((item) => item.id != id).toList(growable: false));

  Future<void> removeWhere(bool Function(InAppNotificationEntity item) predicate) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (!_isCurrent(owner, generation)) return;
      final loaded = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation)) return;
      final List<InAppNotificationEntity> filtered = loaded.items
          .where((item) => !predicate(item))
          .toList(growable: false);
      if (filtered.length == loaded.items.length) return;
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: loaded.record,
        items: filtered,
        lastFetchAtUtc: loaded.lastFetchAtUtc,
      );
    });
  }

  Future<void> deleteByIds(List<String> ids) {
    if (ids.isEmpty) return Future<void>.value();
    final Set<String> idSet = ids.toSet();
    return _updateItems((items) => items.where((item) => !idSet.contains(item.id)).toList(growable: false));
  }

  Future<void> _updateItems(List<InAppNotificationEntity> Function(List<InAppNotificationEntity>) update) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (!_isCurrent(owner, generation)) return;
      final loaded = await _loadCurrent(owner, generation, key);
      if (!_isCurrent(owner, generation)) return;
      await _writeBoundedRecord(
        owner: owner,
        generation: generation,
        key: key,
        record: loaded.record,
        items: update(loaded.items),
        lastFetchAtUtc: loaded.lastFetchAtUtc,
      );
    });
  }

  Future<void> clearAll() {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    return _serialize(() async {
      if (_isCurrent(owner, generation)) {
        await _store.delete(key);
        _invalidateCache();
      }
    });
  }

  Future<DateTime?> lastFetchAtUtc() async {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    if (_hasCacheFor(owner, generation)) return _cachedLastFetchAtUtc;
    final record = await _store.read(_keyFor(owner));
    if (!_isCurrent(owner, generation)) return null;
    final raw = record?['lastFetchAtUtc'];
    return raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
  }

  Future<void> setLastFetchAtUtc(DateTime value) {
    final String owner = _ownerId;
    final int generation = _ownerGeneration;
    final String key = _keyFor(owner);
    final DateTime utc = value.toUtc();
    final String iso = utc.toIso8601String();
    return _serialize(() async {
      if (!_isCurrent(owner, generation)) return;
      if (_hasCacheFor(owner, generation)) {
        final List<InAppNotificationEntity> items = List<InAppNotificationEntity>.of(_cachedItems!);
        final List<Map<String, Object?>> encoded = List<Map<String, Object?>>.of(_cachedEncodedItems!);
        final List<int> itemBytes = List<int>.of(_cachedItemByteLengths!);
        final Map<String, Object?> baselineRecord = <String, Object?>{
          'schemaVersion': _schemaVersion,
          'lastFetchAtUtc': iso,
          'items': <Object?>[],
        };
        final int baselineBytes = utf8
            .encode(jsonEncode(<String, Object?>{'key': key, 'value': baselineRecord}))
            .length;
        int totalBytes = baselineBytes;
        for (int i = 0; i < itemBytes.length; i++) {
          totalBytes += itemBytes[i] + (i == 0 ? 0 : 1);
        }
        while (encoded.isNotEmpty && totalBytes > _maxEncodedRecordBytes) {
          final int removedBytes = itemBytes.removeLast();
          encoded.removeLast();
          if (items.length > encoded.length) items.removeLast();
          totalBytes -= removedBytes + (encoded.isEmpty ? 0 : 1);
        }
        final Map<String, Object?> record = <String, Object?>{
          'schemaVersion': _schemaVersion,
          'lastFetchAtUtc': iso,
          'items': encoded,
        };
        await _store.write(key, record);
        _storeCache(
          owner,
          generation,
          items: items,
          encodedItems: encoded,
          itemByteLengths: itemBytes,
          lastFetchAtUtc: utc,
        );
        return;
      }

      final Map<String, Object?>? disk = await _store.read(key);
      if (!_isCurrent(owner, generation)) return;
      final Map<String, Object?> record = disk != null
          ? Map<String, Object?>.of(disk)
          : <String, Object?>{'schemaVersion': _schemaVersion};
      record['lastFetchAtUtc'] = iso;
      final Object? rawItems = record['items'];
      if (rawItems is List) {
        final int encodedBytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': record})).length;
        if (encodedBytes > _maxEncodedRecordBytes) {
          final List<Object?> trimmed = List<Object?>.of(rawItems);
          while (trimmed.isNotEmpty) {
            trimmed.removeLast();
            record['items'] = trimmed;
            if (utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': record})).length <=
                _maxEncodedRecordBytes) {
              break;
            }
          }
        }
      } else {
        record['items'] = <Object?>[];
      }
      await _store.write(key, record);
    });
  }

  bool _isCurrent(String owner, int generation) => owner == _ownerId && generation == _ownerGeneration;

  Future<void> _serialize(Future<void> Function() operation) {
    final Future<void> result = _writeTail.then((_) => operation());
    _writeTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  List<InAppNotificationEntity> _decodeItems(Object? raw) =>
      raw is List ? raw.whereType<Map>().map(_decode).toList(growable: false) : <InAppNotificationEntity>[];

  ({List<InAppNotificationEntity> entities, List<Map<String, Object?>> encoded, List<int> itemBytes}) _boundItems(
    List<InAppNotificationEntity> items,
    String key,
    Map<String, Object?> record,
  ) {
    final List<InAppNotificationEntity> newestFirst = items.toList(growable: false)
      ..sort((left, right) => right.createdAt.compareTo(left.createdAt));
    final Map<String, Object?> baselineRecord = <String, Object?>{...record, 'items': <Object?>[]};
    final int baselineBytes = utf8.encode(jsonEncode(<String, Object?>{'key': key, 'value': baselineRecord})).length;
    var retainedBytes = baselineBytes;
    final List<InAppNotificationEntity> retainedEntities = <InAppNotificationEntity>[];
    final List<Map<String, Object?>> retainedEncoded = <Map<String, Object?>>[];
    final List<int> retainedItemBytes = <int>[];
    for (final InAppNotificationEntity item in newestFirst) {
      if (retainedEncoded.length >= _maxItems) break;
      final Map<String, Object?> encoded = _encode(item);
      final String encodedItem = jsonEncode(encoded);
      final int itemBytes = utf8.encode(encodedItem).length;
      final int candidateBytes = retainedBytes + itemBytes + (retainedEncoded.isEmpty ? 0 : 1);
      if (candidateBytes <= _maxEncodedRecordBytes) {
        retainedEntities.add(item);
        retainedEncoded.add(encoded);
        retainedItemBytes.add(itemBytes);
        retainedBytes = candidateBytes;
      }
    }
    return (entities: retainedEntities, encoded: retainedEncoded, itemBytes: retainedItemBytes);
  }

  Map<String, Object?> _encode(InAppNotificationEntity item) => <String, Object?>{
    'id': item.id,
    'title': item.title,
    'pageName': item.pageName,
    'body': item.body,
    'imageUrl': item.imageUrl,
    'arguments': item.arguments,
    'url': item.url,
    'createdAt': item.createdAt.toUtc().toIso8601String(),
    'read': item.read,
    'route': item.route,
    'wallId': item.wallId,
    'followerUid': item.followerUid,
    'kind': item.kind?.name,
    'copyKind': item.copyKind,
    'copyArgs': item.copyArgs,
  };

  InAppNotificationEntity _decode(Map raw) {
    final map = raw.map<String, dynamic>((key, value) => MapEntry(key.toString(), value));
    final createdAt = DateTime.tryParse((map['createdAt'] as String?) ?? '')?.toUtc() ?? DateTime.now().toUtc();
    return InAppNotificationEntity(
      id:
          (map['id'] as String?) ??
          buildInAppNotificationId(
            title: (map['title'] as String?) ?? '',
            body: (map['body'] as String?) ?? '',
            pageName: (map['pageName'] as String?) ?? '',
            url: (map['url'] as String?) ?? '',
            createdAt: createdAt,
          ),
      title: (map['title'] as String?) ?? '',
      pageName: (map['pageName'] as String?) ?? '',
      body: (map['body'] as String?) ?? '',
      imageUrl: (map['imageUrl'] as String?) ?? '',
      arguments: ((map['arguments'] as List?) ?? const <Object>[]).whereType<Object>().toList(growable: false),
      url: (map['url'] as String?) ?? '',
      createdAt: createdAt,
      read: (map['read'] as bool?) ?? false,
      route: map['route']?.toString(),
      wallId: map['wallId']?.toString(),
      followerUid: map['followerUid']?.toString(),
      kind: InAppNotificationKind.values.where((kind) => kind.name == map['kind']).firstOrNull,
      copyKind: map['copyKind']?.toString(),
      copyArgs: toJsonMap(map['copyArgs']).cast<String, Object?>(),
    );
  }
}
