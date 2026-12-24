import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/user_blocks/user_block_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Shown when the signed-in viewer has blocked this profile’s account.
class BlockedUserProfileShell extends StatefulWidget {
  const BlockedUserProfileShell({super.key, required this.targetUserId, required this.displayName});

  final String targetUserId;
  final String displayName;

  @override
  State<BlockedUserProfileShell> createState() => _BlockedUserProfileShellState();
}

class _BlockedUserProfileShellState extends State<BlockedUserProfileShell> {
  bool _unblocking = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      analytics.track(const UserBlockActionEvent(action: 'blocked_profile_viewed', source: 'blocked_profile_shell')),
    );
  }

  Future<void> _unblock() async {
    setState(() => _unblocking = true);
    await unblockUserWithFeedback(context, widget.targetUserId, source: 'blocked_profile_shell');
    // On success the profile stream swaps this shell out, so only reset when it is still here.
    if (mounted) setState(() => _unblocking = false);
  }

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      title: context.l10n.accountProfile,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(PrismSpace.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Glint(),
                const SizedBox(height: PrismSpace.md),
                Text(
                  context.l10n.accountYouBlockedUser(widget.displayName),
                  textAlign: TextAlign.center,
                  style: PrismTextStyles.cardTitle(context),
                ),
                const SizedBox(height: 6),
                Text(
                  context.l10n.accountBlockedProfileBody,
                  textAlign: TextAlign.center,
                  style: PrismTextStyles.body(context),
                ),
                const SizedBox(height: PrismSpace.md),
                PrismButton(
                  label: context.l10n.accountUnblock,
                  variant: PrismButtonVariant.tonal,
                  size: PrismButtonSize.compact,
                  loading: _unblocking,
                  onPressed: () => unawaited(_unblock()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
