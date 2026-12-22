import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/data/notifications/notifications.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/notifications/topic_subscription.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

void _trackBlockAction(String action, {required bool success, String? source, String? syncStatus}) {
  unawaited(
    analytics.track(
      UserBlockActionEvent(
        action: action,
        result: success ? 'success' : 'failure',
        source: source,
        syncStatus: syncStatus,
      ),
    ),
  );
}

bool _isPendingSync(Result<void> result) => result.failure?.message.startsWith('Pending sync:') ?? false;

void _showBlockResult(BuildContext context, Result<void> result, {required String successMessage}) {
  if (_isPendingSync(result)) {
    toasts.info(context.l10n.accountBlockActionPendingSync);
  } else if (result.isFailure) {
    toasts.error(context.l10n.accountBlockActionFailed);
  } else {
    toasts.success(successMessage);
  }
}

/// Unblocks a user and tells the viewer how it went. Returns whether it worked.
Future<bool> unblockUserWithFeedback(BuildContext context, String targetUserId, {String source = 'unknown'}) async {
  final AppLocalizations l10n = context.l10n;
  final Result<void> result = await getIt<UserBlockRepository>().unblockUser(targetUserId: targetUserId);
  if (!context.mounted) {
    return false;
  }
  final bool pendingSync = _isPendingSync(result);
  _trackBlockAction(
    'unblock',
    success: result.isSuccess || pendingSync,
    source: source,
    syncStatus: pendingSync ? 'pending_sync' : (result.isSuccess ? 'synced' : null),
  );
  if (result.isFailure) {
    _showBlockResult(context, result, successMessage: l10n.accountUserUnblocked);
    return pendingSync;
  }
  _showBlockResult(context, result, successMessage: l10n.accountUserUnblocked);
  return true;
}

/// Confirms and blocks a user; updates session following, unsubscribes FCM artist topic.
Future<void> confirmAndBlockUser({
  required BuildContext context,
  required String targetUserId,
  String? displayName,
  String source = 'unknown',
}) async {
  final AppLocalizations l10n = context.l10n;
  final String name = displayName == null || displayName.trim().isEmpty
      ? l10n.accountBlockConfirmationUserFallback
      : displayName.trim();
  final bool ok = await showPrismConfirm(
    context,
    title: l10n.accountBlockThisUserTitle(name),
    message: l10n.accountBlockUserMessage(name),
    confirmLabel: l10n.accountBlock,
    destructive: true,
  );
  if (!ok) {
    unawaited(analytics.track(UserBlockActionEvent(action: 'block_cancelled', result: 'cancelled', source: source)));
    return;
  }
  if (!context.mounted) {
    return;
  }

  final UserBlockRepository blocks = getIt<UserBlockRepository>();
  final Result<void> result = await blocks.blockUser(targetUserId: targetUserId);
  if (!context.mounted) {
    return;
  }
  final bool pendingSync = _isPendingSync(result);
  _trackBlockAction(
    'block',
    success: result.isSuccess || pendingSync,
    source: source,
    syncStatus: pendingSync ? 'pending_sync' : (result.isSuccess ? 'synced' : null),
  );
  if (result.isFailure) {
    _showBlockResult(context, result, successMessage: l10n.accountUserBlocked(name));
    return;
  }

  unawaited(syncInAppNotificationsFromRemote(force: true));
  unawaited(
    setCreatorPostsTopicForUid(
      FirebaseMessaging.instance,
      targetUserId,
      subscribed: false,
      sourceTag: 'user_block.unsubscribe_posts',
    ),
  );
  _showBlockResult(context, result, successMessage: l10n.accountUserBlocked(name));
}
