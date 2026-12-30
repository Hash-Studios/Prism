import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_transaction_entry.dart';
import 'package:Prism/core/coins/coin_transaction_label.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/features/rewards/data/coin_history_repository.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum _HistoryFilter { earned, spent, refunds }

extension on _HistoryFilter {
  String label(AppLocalizations l10n) => switch (this) {
    _HistoryFilter.earned => l10n.economyCoinHistoryEarned,
    _HistoryFilter.spent => l10n.economyCoinHistorySpent,
    _HistoryFilter.refunds => l10n.economyCoinHistoryRefunds,
  };

  bool matches(CoinTransactionEntry e) => switch (this) {
    _HistoryFilter.earned => e.delta > 0 && e.action != 'refund',
    _HistoryFilter.spent => e.delta < 0,
    _HistoryFilter.refunds => e.action == 'refund',
  };
}

/// Every coin transaction, newest first. Filters work on the pages already loaded.
@RoutePage()
class CoinHistoryPage extends StatefulWidget {
  const CoinHistoryPage({super.key});

  @override
  State<CoinHistoryPage> createState() => _CoinHistoryPageState();
}

class _CoinHistoryPageState extends State<CoinHistoryPage> {
  /// Pages one pull may read while every row it got is hidden or filtered out.
  static const int _maxPagesPerPull = 5;

  final CoinHistoryRepository _repository = CoinHistoryRepository();
  final List<CoinTransactionEntry> _items = <CoinTransactionEntry>[];
  final Map<String?, Future<CoinHistoryBatch>> _pendingPages = <String?, Future<CoinHistoryBatch>>{};
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;
  bool _hasMore = false;
  String? _cursor;
  _HistoryFilter? _filter;
  int _generation = 0;
  String? _owner;
  bool _refreshPending = false;
  bool _hasLoadedFromNetwork = false;
  StreamSubscription<PrismUsersV2>? _sessionSubscription;

  String? get _currentOwner => app_state.prismUser.loggedIn ? app_state.prismUser.id : null;

  @override
  void initState() {
    super.initState();
    _owner = _currentOwner;
    final List<CoinTransactionEntry>? cached = CoinHistoryRepository.cachedRecent(
      user: app_state.prismUser,
      balance: CoinsService.instance.balanceNotifier.value,
    );
    analytics.track(
      CoinHistoryOpenedEvent(cachedCount: cached?.length ?? 0, balance: CoinsService.instance.balanceNotifier.value),
    );
    if (cached != null && cached.isNotEmpty) {
      _items.addAll(cached);
      _loading = false;
    }
    CoinsService.instance.balanceNotifier.addListener(_onBalanceChanged);
    if (getIt.isRegistered<SessionRepository>()) {
      _sessionSubscription = getIt<SessionRepository>().watchCurrentUser().listen((_) {
        if (_owner != _currentOwner) _refresh(forceNetwork: true);
      });
    }
    _refresh(forceNetwork: false);
    if (_items.isEmpty && _owner != null && _owner!.isNotEmpty) {
      unawaited(_hydrateFromDisk());
    }
  }

  @override
  void dispose() {
    CoinsService.instance.balanceNotifier.removeListener(_onBalanceChanged);
    unawaited(_sessionSubscription?.cancel());
    super.dispose();
  }

  void _onBalanceChanged() => _refresh(forceNetwork: true);

  Future<void> _hydrateFromDisk() async {
    final String? owner = _owner;
    final CoinHistoryBatch? saved = await _repository.readCachedFirstPage();
    if (!mounted || saved == null || saved.items.isEmpty) return;
    if (owner != _currentOwner || _hasLoadedFromNetwork || _items.isNotEmpty) return;
    setState(() {
      _items.addAll(saved.items);
      _hasMore = saved.hasMore;
      _cursor = saved.cursor;
      _loading = false;
    });
  }

  void _refresh({bool forceNetwork = true}) {
    final bool changedOwner = _owner != _currentOwner;
    _owner = _currentOwner;
    _generation++;
    _cursor = null;
    _hasMore = false;
    _refreshPending = true;
    if (changedOwner) {
      _items.clear();
      _hasLoadedFromNetwork = false;
    }
    if (_owner == null || _owner!.isEmpty) {
      setState(() {
        _items.clear();
        _hasLoadedFromNetwork = false;
        _loading = false;
        _loadingMore = false;
        _failed = false;
      });
      return;
    }
    _load(refresh: true, forceNetwork: forceNetwork);
  }

  Future<void> _load({bool refresh = false, bool forceNetwork = false}) async {
    if (!refresh && (_loading || _loadingMore)) return;
    final int generation = ++_generation;
    final String? owner = _owner;
    bool isCurrent() => mounted && generation == _generation && owner == _currentOwner;
    final bool first = _refreshPending || _cursor == null;
    setState(() {
      _failed = false;
      _loadingMore = false;
      if (first) {
        _loading = _items.isEmpty;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final Future<CoinHistoryBatch>? pending = _pendingPages[owner];
      if (pending != null) {
        try {
          await pending;
        } catch (_) {
          if (!isCurrent()) return;
        }
        if (!isCurrent()) return;
      }
      final List<CoinTransactionEntry> fetched = <CoinTransactionEntry>[];
      String? cursor = first ? null : _cursor;
      CoinHistoryBatch batch;
      int pages = 0;
      do {
        final Future<CoinHistoryBatch> request = _repository.fetchPage(
          startAfterDocId: cursor,
          forceNetwork: forceNetwork,
        );
        _pendingPages[owner] = request;
        try {
          batch = await request;
        } finally {
          if (identical(_pendingPages[owner], request)) _pendingPages.remove(owner);
        }
        if (!isCurrent()) return;
        fetched.addAll(batch.items);
        cursor = batch.cursor ?? cursor;
        pages++;
      } while (batch.hasMore && pages < _maxPagesPerPull && _visible(fetched).isEmpty);
      if (!isCurrent()) return;
      if (first) {
        CoinHistoryRepository.cacheRecent(
          _visible(fetched),
          user: app_state.prismUser,
          balance: CoinsService.instance.balanceNotifier.value,
        );
      }
      setState(() {
        if (first) _items.clear();
        _items.addAll(fetched);
        _hasLoadedFromNetwork = true;
        _refreshPending = false;
        _hasMore = batch.hasMore;
        _cursor = cursor;
      });
    } catch (_) {
      if (!isCurrent()) return;
      unawaited(analytics.track(CoinHistoryActionEvent(action: 'load_failed', filter: _filter?.name ?? 'all')));
      setState(() => _failed = true);
    } finally {
      if (isCurrent()) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  List<CoinTransactionEntry> _visible(List<CoinTransactionEntry> rows) {
    final _HistoryFilter? filter = _filter;
    return filter == null ? rows : rows.where(filter.matches).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final _HistoryFilter? filter = _filter;
    final List<CoinTransactionEntry> shown = _visible(_items);
    void select(_HistoryFilter? next) {
      unawaited(analytics.track(CoinHistoryActionEvent(action: 'filter_changed', filter: next?.name ?? 'all')));
      setState(() => _filter = next);
    }

    return PrismPage(
      title: l10n.economyCoinHistoryTitle,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xxs, PrismSpace.page, PrismSpace.sm),
              child: Wrap(
                spacing: PrismSpace.xs,
                children: <Widget>[
                  PrismChip(label: l10n.wallpaperAll, selected: filter == null, onTap: () => select(null)),
                  for (final _HistoryFilter option in _HistoryFilter.values)
                    PrismChip(
                      label: option.label(l10n),
                      selected: filter == option,
                      onTap: () => select(filter == option ? null : option),
                    ),
                ],
              ),
            ),
          ),
          if (_loading)
            SliverToBoxAdapter(child: SizedBox(height: 480, child: PrismSkeleton.rows()))
          else if (_failed && _items.isEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 360,
                child: GlintState(
                  kind: GlintStateKind.error,
                  title: l10n.economyCoinHistoryLoadFailed,
                  body: l10n.errorNetwork,
                  actionLabel: l10n.economyAiTryAgain,
                  onAction: () {
                    unawaited(analytics.track(CoinHistoryActionEvent(action: 'retry', filter: filter?.name ?? 'all')));
                    _load(forceNetwork: true);
                  },
                ),
              ),
            )
          else if (_items.isEmpty && !_hasMore)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 360,
                child: GlintState(kind: GlintStateKind.empty, title: l10n.economyCoinHistoryEmpty),
              ),
            )
          else ...<Widget>[
            if (shown.isEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 300,
                  child: GlintState(
                    kind: GlintStateKind.empty,
                    title: _hasMore ? l10n.economyCoinHistoryNoLoadedRows : l10n.economyCoinHistoryNothingHere,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
                sliver: SliverList.separated(
                  itemCount: shown.length,
                  separatorBuilder: (context, _) =>
                      Divider(height: 1, thickness: 1, color: scheme.onSurface.withValues(alpha: 0.08)),
                  itemBuilder: (context, index) => _HistoryRow(entry: shown[index]),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: PrismSpace.md),
                child: Center(
                  child: _failed
                      ? PrismButton(
                          label: l10n.economyAiTryAgain,
                          onPressed: () {
                            unawaited(
                              analytics.track(CoinHistoryActionEvent(action: 'retry', filter: filter?.name ?? 'all')),
                            );
                            _load(forceNetwork: true);
                          },
                          variant: PrismButtonVariant.ghost,
                          size: PrismButtonSize.compact,
                        )
                      : _loadingMore
                      ? const PrismLoader(size: 20)
                      : _hasMore
                      ? PrismButton(
                          label: l10n.economyShowMore,
                          onPressed: () {
                            unawaited(
                              analytics.track(
                                CoinHistoryActionEvent(action: 'load_more', filter: filter?.name ?? 'all'),
                              ),
                            );
                            _load();
                          },
                          variant: PrismButtonVariant.ghost,
                          size: PrismButtonSize.compact,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + PrismSpace.xl)),
        ],
      ),
    );
  }
}

final RegExp _filterReasonPattern = RegExp(r'^filter_[A-Z0-9][A-Za-z0-9-]*(?:[ +][A-Z0-9][A-Za-z0-9-]*)*$');
final RegExp _contentReasonPattern = RegExp(r'^content_[A-Za-z0-9_-]+$');

const int _maxHistoryDateFormatCacheEntries = 32;
final Map<String, DateFormat> _historyDateFormats = <String, DateFormat>{};

DateFormat _historyDateFormat(String locale) {
  final DateFormat? cached = _historyDateFormats[locale];
  if (cached != null) return cached;
  if (_historyDateFormats.length >= _maxHistoryDateFormatCacheEntries) {
    _historyDateFormats.remove(_historyDateFormats.keys.first);
  }
  final DateFormat created = DateFormat.yMMMd(locale).add_jm();
  _historyDateFormats[locale] = created;
  return created;
}

String _historyDescription(CoinTransactionEntry entry) {
  final String description = entry.description.trim();
  final bool isInternalReason = switch (entry.action) {
    'aiGeneration' => description == 'ai_generation_reserved' || description == 'ai_generation',
    'premiumPreview24h' => description == 'premium_preview_unlock_24h',
    'premiumFilter' => description == entry.action || _filterReasonPattern.hasMatch(description),
    'wallpaperDownload' ||
    'premiumWallpaperDownload' => description == entry.action || _contentReasonPattern.hasMatch(description),
    _ => false,
  };
  return isInternalReason ? '' : description;
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final CoinTransactionEntry entry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color amountColor = entry.isCredit ? scheme.tertiary : scheme.onSurface.withValues(alpha: 0.6);
    final String formattedDelta = formatLocalizedNumber(entry.delta.abs(), l10n);
    final String amount = entry.delta > 0 ? '+$formattedDelta' : '-$formattedDelta';
    final String label = coinTransactionLabel(entry, l10n);
    final String date = _historyDateFormat(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(entry.createdAt.toLocal());
    final String description = _historyDescription(entry);
    final String lowered = description.toLowerCase();
    final bool showDescription =
        description.isNotEmpty &&
        lowered != label.toLowerCase() &&
        description != amount &&
        description != formattedDelta;
    final String balance = l10n.economyCoinBalance(entry.balanceAfter);
    return Semantics(
      container: true,
      label: l10n.economyCoinHistoryRowSemantics(
        label,
        showDescription.toString(),
        description,
        date,
        amount,
        entry.delta.abs(),
        balance,
      ),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: PrismSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: PrismTextStyles.rowTitle(context)),
                  if (showDescription) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTextStyles.body(context),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(date, style: PrismTextStyles.caption(context)),
                ],
              ),
            ),
            const SizedBox(width: PrismSpace.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  amount,
                  style: PrismTextStyles.rowTitle(context).copyWith(color: amountColor, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(balance, style: PrismTextStyles.caption(context)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
