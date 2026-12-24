import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/user_blocks/user_block_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

@RoutePage()
class BlockedAccountsScreen extends StatefulWidget {
  const BlockedAccountsScreen({super.key});

  @override
  State<BlockedAccountsScreen> createState() => _BlockedAccountsScreenState();
}

class _BlockedAccountsScreenState extends State<BlockedAccountsScreen> {
  final UserBlockRepository _repo = getIt<UserBlockRepository>();
  List<BlockedUserListRow>? _rows;
  bool _loading = true;
  bool _failed = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(analytics.track(const UserBlockActionEvent(action: 'open_blocked_list')));
    unawaited(_load());
  }

  Future<void> _load({bool showSkeleton = false}) async {
    final int generation = ++_loadGeneration;
    if (showSkeleton && mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    final Result<List<BlockedUserListRow>> result = await _repo.fetchBlockedUsersList();
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _loading = false;
      if (result.isFailure) {
        _failed = true;
      } else {
        _failed = false;
        _rows = List<BlockedUserListRow>.of(result.data ?? const <BlockedUserListRow>[]);
      }
    });
    if (result.isFailure) {
      unawaited(
        analytics.track(
          const UserBlockActionEvent(action: 'blocked_list_load_failed', result: 'failure', source: 'blocked_list'),
        ),
      );
    } else {
      unawaited(
        analytics.track(
          UserBlockActionEvent(
            action: 'blocked_list_loaded',
            result: 'success',
            source: 'blocked_list',
            blockedCount: _rows?.length ?? 0,
          ),
        ),
      );
    }
  }

  Future<void> _refresh() => _load(showSkeleton: _rows == null);

  /// The list never shows an email address, only the username.
  static String _displayName(BuildContext context, BlockedUserListRow row) {
    final String? username = row.blockedUsername?.trim();
    return username == null || username.isEmpty ? context.l10n.accountBlockedListUserFallback : username;
  }

  Future<void> _unblock(BlockedUserListRow row, String name) async {
    final bool confirmed = await showPrismConfirm(
      context,
      title: context.l10n.accountUnblockUserTitle(name),
      message: context.l10n.accountUnblockUserMessage,
      confirmLabel: context.l10n.accountUnblock,
    );
    if (!confirmed) {
      unawaited(
        analytics.track(
          const UserBlockActionEvent(action: 'unblock_cancelled', result: 'cancelled', source: 'blocked_list'),
        ),
      );
      return;
    }
    if (!mounted) return;
    final List<BlockedUserListRow>? currentRows = _rows;
    if (currentRows == null) return;
    final int index = currentRows.indexWhere((BlockedUserListRow item) => item.blockedUid == row.blockedUid);
    if (index == -1) return;
    setState(() {
      currentRows.removeAt(index);
    });
    final bool done = await unblockUserWithFeedback(context, row.blockedUid, source: 'blocked_list');
    if (!done && mounted) {
      final List<BlockedUserListRow>? rows = _rows;
      if (rows != null && !rows.any((BlockedUserListRow item) => item.blockedUid == row.blockedUid)) {
        setState(() {
          rows.insert(index.clamp(0, rows.length), row);
        });
      }
    }
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _rows == null) {
      return PrismSkeleton.rows();
    }
    if (_failed && _rows == null) {
      return _Message(
        onRefresh: _refresh,
        child: GlintState(
          kind: GlintStateKind.error,
          title: context.l10n.accountBlockedAccountsLoadError,
          body: context.l10n.accountCheckConnectionTryAgain,
          actionLabel: context.l10n.accountRetry,
          onAction: _refresh,
        ),
      );
    }
    final List<BlockedUserListRow> rows = _rows ?? const <BlockedUserListRow>[];
    if (rows.isEmpty) {
      return _Message(
        onRefresh: _refresh,
        child: GlintState(
          kind: GlintStateKind.empty,
          title: context.l10n.accountNoBlockedAccounts,
          body: context.l10n.accountBlockedAccountsEmptyBody,
        ),
      );
    }
    return PrismRefresh(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          PrismSpace.page,
          PrismSpace.xs,
          PrismSpace.page,
          PrismSpace.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: rows.length,
        separatorBuilder: (BuildContext context, int index) => const SizedBox(height: PrismSpace.xxs),
        itemBuilder: (BuildContext context, int i) {
          final BlockedUserListRow row = rows[i];
          final String name = _displayName(context, row);
          final bool hasUsername = row.blockedUsername?.trim().isNotEmpty ?? false;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: <Widget>[
                PrismAvatar(name: name),
                const SizedBox(width: PrismSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        hasUsername ? '@$name' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTextStyles.rowTitle(context),
                      ),
                      if (row.syncStatus == 'pending' || row.syncStatus == 'rejected')
                        Text(
                          row.syncStatus == 'pending'
                              ? context.l10n.accountWaitingToSync
                              : context.l10n.accountNotSynced,
                          style: PrismTextStyles.caption(context),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: PrismSpace.sm),
                PrismButton(
                  label: context.l10n.accountUnblock,
                  variant: PrismButtonVariant.tonal,
                  size: PrismButtonSize.compact,
                  onPressed: () => unawaited(_unblock(row, name)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PrismPage(title: context.l10n.accountBlockedAccounts, body: _buildBody(context));
  }
}

/// Puts a centred state in a list that still supports pull to refresh.
class _Message extends StatelessWidget {
  const _Message({required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PrismRefresh(
      onRefresh: () {
        return onRefresh();
      },
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(height: constraints.maxHeight, child: child),
        ),
      ),
    );
  }
}
