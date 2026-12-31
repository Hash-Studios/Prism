import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/coins/coin_transaction_entry.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/json_utils.dart';
import 'package:flutter/foundation.dart';

/// One page of the coin ledger. [hasMore] is true when the page is full, so a next page may exist.
/// [cursor] is the last row read, including hidden zero rows. Pass it as `startAfterDocId` for the next page.
class CoinHistoryBatch {
  const CoinHistoryBatch({required this.items, required this.hasMore, this.cursor});

  final List<CoinTransactionEntry> items;
  final bool hasMore;
  final String? cursor;
}

class _RecentTransactionsCache {
  const _RecentTransactionsCache({
    required this.user,
    required this.userId,
    required this.balance,
    required this.client,
    required this.items,
  });

  final PrismUsersV2 user;
  final String userId;
  final int balance;
  final FirestoreClient client;
  final List<CoinTransactionEntry> items;
}

/// Reads the signed-in user's coin ledger, newest first, one page at a time.
class CoinHistoryRepository {
  CoinHistoryRepository({
    FirestoreClient? client,
    String Function()? userId,
    @visibleForTesting DurableJsonStore? snapshotStore,
  }) : _client = client,
       _userId = userId ?? (() => app_state.prismUser.id),
       _snapshots = snapshotStore ?? DurableJsonStore(_storeName);

  static const int pageSize = 40;
  static const int _pageDedupeWindowMs = 15000;
  static const String _storeName = 'coin_history';
  static _RecentTransactionsCache? _recentCache;

  /// Goes up when a user's history is cleared, so a read or write in flight cannot save it again.
  static final Map<String, int> _clearCounts = <String, int>{};

  static String _snapshotKey(String userId) => 'v1::$userId::page0';

  /// Stores the most recent non-zero transactions for cached-first display while an authoritative server read runs.
  /// Keyed by exact session user instance, userId, server-confirmed balance, and FirestoreClient instance so account
  /// switches or balance mutations immediately invalidate the cached seed.
  static void cacheRecent(
    List<CoinTransactionEntry> items, {
    required PrismUsersV2 user,
    required int balance,
    FirestoreClient? client,
  }) {
    if (!user.loggedIn || user.id.isEmpty || items.isEmpty) {
      if (_recentCache?.userId == user.id) _recentCache = null;
      return;
    }
    _recentCache = _RecentTransactionsCache(
      user: user,
      userId: user.id,
      balance: balance,
      client: client ?? firestoreClient,
      items: List<CoinTransactionEntry>.unmodifiable(items),
    );
  }

  /// Returns the cached recent transactions when the session user, balance, and client still match, or null.
  static List<CoinTransactionEntry>? cachedRecent({
    required PrismUsersV2 user,
    required int balance,
    FirestoreClient? client,
  }) {
    final _RecentTransactionsCache? entry = _recentCache;
    if (entry == null || !user.loggedIn || user.id.isEmpty) return null;
    final FirestoreClient activeClient = client ?? firestoreClient;
    if (!identical(entry.user, user) ||
        entry.userId != user.id ||
        entry.balance != balance ||
        !identical(entry.client, activeClient)) {
      return null;
    }
    return entry.items;
  }

  /// Clears the saved coin history of [userId] when the account is deleted. Like the other private snapshots, it stays
  /// on the device after a normal sign-out, and only the same account can read it.
  static Future<void> clearForUser(String userId, {@visibleForTesting DurableJsonStore? snapshotStore}) async {
    final String uid = userId.trim();
    if (uid.isEmpty) return;
    _clearCounts[uid] = (_clearCounts[uid] ?? 0) + 1;
    if (_recentCache?.userId == uid) _recentCache = null;
    try {
      await (snapshotStore ?? DurableJsonStore(_storeName)).delete(_snapshotKey(uid));
    } catch (_) {
      // Ignore storage errors (e.g. missing path_provider in unit tests).
    }
  }

  static Future<void> _writeSnapshot(
    DurableJsonStore store,
    String userId,
    CoinHistoryBatch batch, {
    required int clearCount,
  }) async {
    final String uid = userId.trim();
    if (uid.isEmpty || clearCount != (_clearCounts[uid] ?? 0)) return;
    try {
      if (batch.items.isEmpty) {
        if (!batch.hasMore) await store.delete(_snapshotKey(uid));
        return;
      }
      await store.write(_snapshotKey(uid), <String, Object?>{
        'items': batch.items
            .take(pageSize)
            .map((CoinTransactionEntry e) => toJsonSafe(e.toJson()))
            .toList(growable: false),
        'hasMore': batch.hasMore,
        'cursor': batch.cursor,
        'cachedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
      if (clearCount != (_clearCounts[uid] ?? 0)) await store.delete(_snapshotKey(uid));
    } catch (_) {
      // Best-effort offline snapshot: never fail coin history reads on disk errors.
    }
  }

  final FirestoreClient? _client;
  final String Function() _userId;
  final DurableJsonStore _snapshots;

  /// Reads the persisted first page from disk for instant offline/cold-start display, or null when absent/empty.
  Future<CoinHistoryBatch?> readCachedFirstPage() async {
    final String uid = _userId().trim();
    if (uid.isEmpty) return null;
    try {
      final Map<String, Object?>? saved = await _snapshots.read(_snapshotKey(uid));
      if (saved == null) return null;
      final Object? rawItems = saved['items'];
      if (rawItems is! List || rawItems.isEmpty) return null;
      final List<CoinTransactionEntry> items = <CoinTransactionEntry>[
        for (final Object? raw in rawItems)
          if (raw is Map) CoinTransactionEntry.fromJson(toJsonMap(raw)),
      ].where((CoinTransactionEntry e) => e.delta != 0).toList(growable: false);
      if (items.isEmpty) return null;
      final Object? rawCursor = saved['cursor'];
      return CoinHistoryBatch(
        items: items,
        hasMore: saved['hasMore'] == true,
        cursor: rawCursor is String && rawCursor.isNotEmpty ? rawCursor : items.last.id,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads a page after the ledger row [startAfterDocId]. A null cursor reads the newest page.
  /// Free outcomes (grace, pass, premium bypass) leave `delta: 0` receipts. They are hidden.
  Future<CoinHistoryBatch> fetchPage({String? startAfterDocId, bool forceNetwork = false}) async {
    final String uid = _userId();
    final int clearCount = _clearCounts[uid.trim()] ?? 0;
    Future<List<CoinTransactionEntry>> read(FirestoreCachePolicy cachePolicy, int dedupeWindowMs) =>
        (_client ?? firestoreClient).query<CoinTransactionEntry>(
          FirestoreQuerySpec(
            collection: FirebaseCollections.coinTransactions,
            sourceTag: 'coin_history.page',
            filters: <FirestoreFilter>[FirestoreFilter(field: 'userId', op: FirestoreFilterOp.isEqualTo, value: uid)],
            orderBy: <FirestoreOrderBy>[const FirestoreOrderBy(field: 'createdAt', descending: true)],
            limit: pageSize,
            startAfterDocId: startAfterDocId,
            cachePolicy: cachePolicy,
            dedupeWindowMs: dedupeWindowMs,
          ),
          (data, docId) => CoinTransactionEntry.fromJson(data, fallbackId: docId),
        );
    CoinHistoryBatch batchOf(List<CoinTransactionEntry> items) => CoinHistoryBatch(
      items: items.where((CoinTransactionEntry e) => e.delta != 0).toList(growable: false),
      hasMore: items.length >= pageSize,
      cursor: items.isEmpty ? null : items.last.id,
    );
    if (startAfterDocId != null) {
      return batchOf(
        await read(
          forceNetwork ? FirestoreCachePolicy.networkOnly : FirestoreCachePolicy.memoryFirst,
          forceNetwork ? 0 : _pageDedupeWindowMs,
        ),
      );
    }
    // Offline, the SDK cache can answer with a part of the history. The first page replaces the rows on screen and the
    // saved page, so it must come from the server.
    final List<CoinTransactionEntry> items = await read(FirestoreCachePolicy.serverOnly, 0);
    final CoinHistoryBatch batch = batchOf(items);
    unawaited(_writeSnapshot(_snapshots, uid, batch, clearCount: clearCount));
    return batch;
  }
}
