import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/coins/coin_transaction_entry.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;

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
  CoinHistoryRepository({FirestoreClient? client, String Function()? userId})
    : _client = client,
      _userId = userId ?? (() => app_state.prismUser.id);

  static const int pageSize = 40;
  static _RecentTransactionsCache? _recentCache;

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

  final FirestoreClient? _client;
  final String Function() _userId;

  /// Reads a page after the ledger row [startAfterDocId]. A null cursor reads the newest page.
  /// Free outcomes (grace, pass, premium bypass) leave `delta: 0` receipts. They are hidden.
  Future<CoinHistoryBatch> fetchPage({String? startAfterDocId}) async {
    final List<CoinTransactionEntry> items = await (_client ?? firestoreClient).query<CoinTransactionEntry>(
      FirestoreQuerySpec(
        collection: FirebaseCollections.coinTransactions,
        sourceTag: 'coin_history.page',
        filters: <FirestoreFilter>[FirestoreFilter(field: 'userId', op: FirestoreFilterOp.isEqualTo, value: _userId())],
        orderBy: <FirestoreOrderBy>[const FirestoreOrderBy(field: 'createdAt', descending: true)],
        limit: pageSize,
        startAfterDocId: startAfterDocId,
      ),
      (data, docId) => CoinTransactionEntry.fromJson(data, fallbackId: docId),
    );
    return CoinHistoryBatch(
      items: items.where((CoinTransactionEntry e) => e.delta != 0).toList(growable: false),
      hasMore: items.length >= pageSize,
      cursor: items.isEmpty ? null : items.last.id,
    );
  }
}
