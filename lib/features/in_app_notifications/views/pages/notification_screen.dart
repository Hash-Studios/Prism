import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_toast.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';
import 'package:Prism/features/in_app_notifications/domain/notification_grouping.dart';
import 'package:Prism/features/in_app_notifications/views/widgets/notification_row.dart';
import 'package:Prism/features/in_app_notifications/views/widgets/notification_settings_sheet.dart';
import 'package:Prism/features/in_app_notifications/views/widgets/notification_visuals.dart';
import 'package:Prism/features/theme_mode/views/widgets/diwali_decor.dart';
import 'package:Prism/features/theme_mode/views/widgets/spooky_decor.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shorter expanded-row text: names for followers/wall-live; day label for uniform WOTD bodies.
String? _compactLineForGroupedChild(
  InAppNotificationTitleGroup group,
  InAppNotificationEntity n, {
  required AppLocalizations l10n,
  required Locale locale,
}) {
  switch (group.kind) {
    case InAppNotificationKind.follower:
      final String? name = followerDisplayNameFromBody(n.body);
      if (name != null && name.isNotEmpty) {
        return name;
      }
      final String body = n.body.trim();
      if (body.isNotEmpty) {
        return body;
      }
      final String title = n.title.trim();
      return title.isEmpty ? null : title;
    case InAppNotificationKind.wallLive || InAppNotificationKind.wallApproved:
      final String? creator = wallLiveCreatorNameFromBody(n.body);
      return creator != null && creator.isNotEmpty ? creator : null;
    case InAppNotificationKind.wallOfTheDay when notificationGroupHasUniformBody(group):
      return wallOfTheDayRowDayLabel(n.createdAt, l10n: l10n, locale: locale);
    case InAppNotificationKind.wallOfTheDay || InAppNotificationKind.generic:
      return null;
  }
}

enum _InboxAction { markAllRead, clear }

@RoutePage()
class NotificationScreen extends StatelessWidget {
  const NotificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<InAppNotificationsBloc>.value(
      value: getIt<InAppNotificationsBloc>(),
      child: const _NotificationScreenBody(),
    );
  }
}

class _NotificationScreenBody extends StatefulWidget {
  const _NotificationScreenBody();

  @override
  State<_NotificationScreenBody> createState() => _NotificationScreenBodyState();
}

class _NotificationScreenBodyState extends State<_NotificationScreenBody> {
  /// [InAppNotificationTitleGroup.key] values for expanded summary rows.
  final Set<String> _expandedNotificationGroups = <String>{};
  List<InAppNotificationEntity>? _memoizedItems;
  List<InAppNotificationTitleGroup> _memoizedGroups = const <InAppNotificationTitleGroup>[];
  bool _trackedInboxLoad = false;
  bool _trackedLoadFailure = false;

  List<InAppNotificationTitleGroup> _groupsFor(List<InAppNotificationEntity> items) {
    if (identical(_memoizedItems, items)) return _memoizedGroups;
    _memoizedItems = items;
    return _memoizedGroups = groupInAppNotificationsByTitle(items);
  }

  @override
  void initState() {
    super.initState();
    context.read<InAppNotificationsBloc>().add(const InAppNotificationsEvent.started(syncRemote: true));
  }

  void _refresh() {
    context.read<InAppNotificationsBloc>().add(const InAppNotificationsEvent.refreshRequested());
  }

  void _openPreferences() {
    analytics.track(
      SettingsActionTappedEvent(
        action: AnalyticsActionValue.notificationSettingsOpened,
        isSignedIn: app_state.prismUser.loggedIn,
        sourceContext: 'notification_screen',
      ),
    );
    showNotificationSettingsSheet(context, source: 'inbox');
  }

  /// Asks first. The snack bar then offers Undo, which puts every removed notification back.
  Future<void> _clearInbox(int count) async {
    final AppLocalizations l10n = context.l10n;
    final bool confirmed = await showPrismConfirm(
      context,
      title: count == 1 ? l10n.notifClearOneTitle : l10n.notifClearManyTitle(count),
      message: l10n.notifClearDeviceMessage,
      confirmLabel: l10n.notifClearInbox,
      destructive: true,
    );
    if (!confirmed) {
      unawaited(analytics.track(NotificationInboxActionEvent(action: 'clear_cancelled', count: count)));
      return;
    }
    if (!mounted) return;
    // A sync can add rows while the sheet is open, so Undo uses the list as it is now.
    final InAppNotificationsBloc bloc = context.read<InAppNotificationsBloc>();
    final List<InAppNotificationEntity> removed = bloc.state.items;
    if (removed.isEmpty) return;
    PrismHaptics.tap();
    analytics.track(NotificationClearAllConfirmedEvent(count: removed.length));
    bloc.add(const InAppNotificationsEvent.clearRequested());
    _showUndoToast(context, l10n.notifInboxCleared, removed);
  }

  void _showUndoToast(BuildContext context, String message, List<InAppNotificationEntity> removed) {
    final InAppNotificationsBloc bloc = context.read<InAppNotificationsBloc>();
    showPrismToast(
      Overlay.of(context),
      message,
      action: (
        label: context.l10n.notifUndo,
        onPressed: () {
          unawaited(analytics.track(NotificationInboxActionEvent(action: 'undo_restored', count: removed.length)));
          bloc.add(InAppNotificationsEvent.restoreRequested(items: removed));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<InAppNotificationsBloc, InAppNotificationsState>(
      buildWhen: (InAppNotificationsState previous, InAppNotificationsState current) =>
          previous.status != current.status ||
          previous.items != current.items ||
          previous.unreadCount != current.unreadCount ||
          ((previous.status == LoadStatus.failure || current.status == LoadStatus.failure) &&
              previous.failure != current.failure),
      builder: (context, state) {
        final AppLocalizations l10n = context.l10n;
        final notifications = state.items;
        final bool initialLoading =
            (state.status == LoadStatus.initial || state.status == LoadStatus.loading) && notifications.isEmpty;
        return PrismPage(
          title: l10n.notifTitle,
          actions: <Widget>[
            PrismIconButton(icon: Icons.tune_rounded, tooltip: l10n.notifPreferences, onPressed: _openPreferences),
            if (!initialLoading && notifications.isNotEmpty)
              PopupMenuButton<_InboxAction>(
                tooltip: l10n.accountMoreOptions,
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (_InboxAction action) {
                  switch (action) {
                    case _InboxAction.markAllRead:
                      PrismHaptics.tap();
                      unawaited(
                        analytics.track(
                          NotificationInboxActionEvent(
                            action: 'mark_all_read',
                            count: notifications.length,
                            unreadCount: state.unreadCount,
                          ),
                        ),
                      );
                      context.read<InAppNotificationsBloc>().add(const InAppNotificationsEvent.markAllReadRequested());
                    case _InboxAction.clear:
                      unawaited(_clearInbox(notifications.length));
                  }
                },
                itemBuilder: (BuildContext context) => <PopupMenuEntry<_InboxAction>>[
                  if (state.unreadCount > 0)
                    PopupMenuItem<_InboxAction>(value: _InboxAction.markAllRead, child: Text(l10n.notifMarkAllRead)),
                  PopupMenuItem<_InboxAction>(value: _InboxAction.clear, child: Text(l10n.notifClearInboxAction)),
                ],
              ),
          ],
          body: Stack(
            children: <Widget>[
              _body(context, state, initialLoading),
              const Positioned(top: 0, left: 0, child: SpookyWeb()),
              Positioned(
                right: PrismSpace.lg,
                bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[DiwaliDiya(size: 26), DiwaliDiya(size: 34), DiwaliDiya(size: 26)],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, InAppNotificationsState state, bool initialLoading) {
    final notifications = state.items;
    if (initialLoading) return PrismSkeleton.rows();
    if (state.status == LoadStatus.failure && notifications.isEmpty) {
      if (!_trackedLoadFailure) {
        _trackedLoadFailure = true;
        unawaited(analytics.track(const NotificationInboxActionEvent(action: 'load_failed')));
      }
      return GlintState(
        kind: GlintStateKind.error,
        title: context.l10n.notifLoadErrorTitle,
        body: context.l10n.errorNetwork,
        actionLabel: context.l10n.actionRetry,
        onAction: () {
          _trackedLoadFailure = false;
          _refresh();
        },
      );
    }
    if (!_trackedInboxLoad) {
      _trackedInboxLoad = true;
      unawaited(
        analytics.track(
          NotificationInboxActionEvent(action: 'opened', count: notifications.length, unreadCount: state.unreadCount),
        ),
      );
    }
    if (notifications.isEmpty) {
      return GlintState(
        kind: GlintStateKind.nothingNew,
        title: context.l10n.notifEmptyTitle,
        body: context.l10n.notifEmptyBody,
      );
    }
    final List<InAppNotificationTitleGroup> groups = _groupsFor(notifications);
    final List<Object> entries = <Object>[];
    String? lastDay;
    for (final InAppNotificationTitleGroup group in groups) {
      final String day = wallOfTheDayRowDayLabel(
        group.items.first.createdAt,
        l10n: context.l10n,
        locale: Localizations.localeOf(context),
      );
      if (day != lastDay) {
        entries.add(day);
        lastDay = day;
      }
      entries.add(group);
    }
    final bool stale = state.status == LoadStatus.failure && state.failure != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (stale) _StaleBanner(onRetry: _refresh),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: PrismSpace.xxxl),
            itemCount: entries.length,
            itemBuilder: (BuildContext context, int index) {
              final Object entry = entries[index];
              if (entry is String) {
                return PrismSectionHeader(
                  title: entry,
                  small: true,
                  padding: EdgeInsets.fromLTRB(
                    PrismSpace.page,
                    index == 0 ? PrismSpace.xs : PrismSpace.lg,
                    PrismSpace.page,
                    PrismSpace.xxs,
                  ),
                );
              }
              final InAppNotificationTitleGroup group = entry as InAppNotificationTitleGroup;
              return group.isSingle
                  ? _dismissibleNotification(context, group.items.single)
                  : _dismissibleGroup(context, group);
            },
          ),
        ),
      ],
    );
  }

  Widget _dismissBackground(ColorScheme cs, Alignment alignment) {
    return ColoredBox(
      color: cs.error,
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
          child: Icon(Icons.delete_rounded, color: cs.onError),
        ),
      ),
    );
  }

  Widget _dismissibleNotification(
    BuildContext context,
    InAppNotificationEntity notification, {
    bool compactInGroup = false,
    String? compactBodyOverride,
  }) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey<String>(notification.id),
      onDismissed: (_) {
        PrismHaptics.impact();
        analytics.track(
          NotificationItemDismissedEvent(type: notificationTypeFor(notification), dismissMode: DismissModeValue.swipe),
        );
        context.read<InAppNotificationsBloc>().add(InAppNotificationsEvent.deleteRequested(id: notification.id));
        _showUndoToast(context, context.l10n.notifRemoved, <InAppNotificationEntity>[notification]);
      },
      dismissThresholds: const {DismissDirection.startToEnd: 0.5, DismissDirection.endToStart: 0.5},
      secondaryBackground: _dismissBackground(cs, Alignment.centerRight),
      background: _dismissBackground(cs, Alignment.centerLeft),
      child: NotificationRow(
        notification: notification,
        compactInGroup: compactInGroup,
        compactBodyOverride: compactBodyOverride,
        onMarkRead: () {
          context.read<InAppNotificationsBloc>().add(InAppNotificationsEvent.markReadRequested(id: notification.id));
        },
      ),
    );
  }

  Widget _dismissibleGroup(BuildContext context, InAppNotificationTitleGroup group) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool expanded = _expandedNotificationGroups.contains(group.key);
    final AppLocalizations l10n = context.l10n;
    final Locale locale = Localizations.localeOf(context);
    final String groupTitle = group.displayTitle(l10n);
    final String title = cleanNotificationTitle(groupTitle);
    final InAppNotificationEntity first = group.items.first;
    final List<String> groupThumbs = group.items
        .map((InAppNotificationEntity e) => e.imageUrl)
        .where((String u) => u.isNotEmpty)
        .toSet()
        .take(3)
        .toList(growable: false);
    return Dismissible(
      key: ValueKey<String>('grp:${group.items.map((InAppNotificationEntity e) => e.id).join('|')}'),
      onDismissed: (_) {
        PrismHaptics.impact();
        unawaited(
          analytics.track(
            NotificationInboxActionEvent(action: 'group_dismissed', count: group.items.length, detail: group.kind.name),
          ),
        );
        context.read<InAppNotificationsBloc>().add(
          InAppNotificationsEvent.deleteManyRequested(
            ids: group.items.map((InAppNotificationEntity e) => e.id).toList(),
          ),
        );
        _showUndoToast(context, l10n.notifGroupNotificationsRemoved(group.items.length), group.items);
      },
      dismissThresholds: const {DismissDirection.startToEnd: 0.5, DismissDirection.endToStart: 0.5},
      secondaryBackground: _dismissBackground(cs, Alignment.centerRight),
      background: _dismissBackground(cs, Alignment.centerLeft),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            button: true,
            expanded: expanded,
            label: l10n.notifGroupSemantics(
              title,
              groupedListCountActionLine(group, expanded: expanded, l10n: l10n),
              expanded ? l10n.notifExpanded : l10n.notifCollapsed,
              group.unreadCount > 0 ? l10n.notifHasUnread : '',
              expanded ? l10n.notifActivateToCollapse : l10n.notifActivateToExpand,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () {
                  PrismHaptics.tap();
                  final bool nextExpanded = !expanded;
                  unawaited(
                    analytics.track(
                      NotificationInboxActionEvent(
                        action: 'group_toggled',
                        count: group.items.length,
                        detail: group.kind.name,
                        value: nextExpanded,
                      ),
                    ),
                  );
                  setState(() {
                    if (expanded) {
                      _expandedNotificationGroups.remove(group.key);
                    } else {
                      _expandedNotificationGroups.add(group.key);
                    }
                  });
                },
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page, vertical: PrismSpace.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        NotificationIconTile(title: groupTitle, body: first.body, unread: group.unreadCount > 0),
                        const SizedBox(width: PrismSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              NotificationTitleLine(
                                title: title,
                                time: notificationTimeLabel(first.createdAt, l10n: l10n, locale: locale),
                                unread: group.unreadCount > 0,
                                trailing: AnimatedRotation(
                                  turns: expanded ? 0.5 : 0,
                                  duration: context.motion(PrismDurations.fast),
                                  curve: PrismCurves.move,
                                  child: Icon(Icons.expand_more_rounded, size: 20, color: cs.onSurfaceVariant),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                groupedListCountActionLine(group, expanded: expanded, l10n: l10n),
                                style: PrismTextStyles.caption(context),
                              ),
                              if (!expanded) ...<Widget>[
                                const SizedBox(height: PrismSpace.xxs),
                                Text(
                                  glueTrailingEmoji(collapsedGroupSummaryLine(group, l10n)),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTextStyles.body(context),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (!expanded && groupThumbs.isNotEmpty) ...<Widget>[
                          const SizedBox(width: PrismSpace.sm),
                          NotificationThumbs(urls: groupThumbs),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: context.motion(PrismDurations.fast),
            layoutBuilder: (Widget? current, List<Widget> previous) => current ?? const SizedBox.shrink(),
            child: expanded
                ? Column(
                    key: ValueKey<String>('open:${group.key}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: group.items
                        .map(
                          (InAppNotificationEntity n) => _dismissibleNotification(
                            context,
                            n,
                            compactInGroup: true,
                            compactBodyOverride: _compactLineForGroupedChild(group, n, l10n: l10n, locale: locale),
                          ),
                        )
                        .toList(growable: false),
                  )
                : SizedBox.shrink(key: ValueKey<String>('closed:${group.key}')),
          ),
        ],
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xs),
      padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.xs, PrismSpace.xs, PrismSpace.xs),
      decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(PrismRadius.md)),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              context.l10n.notifOfflineSaved,
              style: PrismTextStyles.body(context).copyWith(color: cs.onErrorContainer),
            ),
          ),
          const SizedBox(width: PrismSpace.xs),
          PrismButton(
            label: context.l10n.actionRetry,
            variant: PrismButtonVariant.ghost,
            size: PrismButtonSize.compact,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
