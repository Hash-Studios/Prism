import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/public_profile/domain/creator_label.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:flutter/material.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// One person in a list: avatar, name, username and a Follow or Following button.
class UserSummaryTile extends StatelessWidget {
  const UserSummaryTile({super.key, required this.user, required this.onTap, this.source = 'user_search'});

  final UserSummaryEntity user;

  /// Called when the person (not the follow button) is tapped.
  final VoidCallback onTap;

  /// Where this tile is shown, for follow analytics.
  final String source;

  @override
  Widget build(BuildContext context) {
    final String name = creatorLabel(
      name: user.name,
      username: user.username,
      fallback: context.l10n.accountCreatorFallback,
    );
    void openProfile() {
      PrismHaptics.tap();
      onTap();
    }

    final bool isOwnAccount = user.id == app_state.prismUser.id;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PrismSpace.page),
      child: Row(
        children: <Widget>[
          Expanded(
            child: PressScale(
              scale: 0.98,
              child: Semantics(
                button: true,
                label: user.username.isEmpty ? name : context.l10n.accountProfilePersonSemantics(name, user.username),
                excludeSemantics: true,
                onTap: openProfile,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: openProfile,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Row(
                      children: <Widget>[
                        PrismAvatar(url: user.profilePhoto, name: name),
                        const SizedBox(width: PrismSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTextStyles.rowTitle(context),
                              ),
                              if (user.username.isNotEmpty)
                                Text(
                                  '@${user.username}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTextStyles.caption(context).copyWith(fontSize: 13),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Hidden for the viewer's own account and when signed out.
          if (!isOwnAccount && app_state.prismUser.hasAccount) ...<Widget>[
            const SizedBox(width: PrismSpace.sm),
            _FollowPill(user: user, source: source),
          ],
        ],
      ),
    );
  }
}

/// "Follow" tinted with the accent, "Following" neutral. The fill and label change in [PrismDurations.fast].
class _FollowPill extends StatelessWidget {
  const _FollowPill({required this.user, required this.source});

  final UserSummaryEntity user;
  final String source;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool following = user.isFollowedByCurrentUser;
    final Color bg = following ? cs.onSurface.withValues(alpha: 0.08) : cs.primary.withValues(alpha: 0.16);
    final Color fg = following ? cs.onSurface : cs.primary;
    return PressScale(
      child: Semantics(
        button: true,
        label: following ? context.l10n.accountUnfollowPerson(user.name) : context.l10n.accountFollowPerson(user.name),
        excludeSemantics: true,
        onTap: () => _onPressed(context),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onPressed(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Center(
              child: AnimatedContainer(
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(PrismRadius.pill)),
                child: AnimatedDefaultTextStyle(
                  duration: context.motion(PrismDurations.fast),
                  style: PrismTextStyles.button.copyWith(fontSize: 14, color: fg),
                  child: AnimatedSwitcher(
                    duration: context.motion(PrismDurations.fast),
                    child: Text(
                      following ? context.l10n.accountFollowing : context.l10n.accountFollow,
                      key: ValueKey<bool>(following),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onPressed(BuildContext context) {
    PrismHaptics.tap();
    context.read<PublicProfileBloc>().add(
      PublicProfileEvent.followChangeRequested(
        follow: !user.isFollowedByCurrentUser,
        currentUserId: app_state.prismUser.id,
        currentUserEmail: app_state.prismUser.email,
        targetUserId: user.id,
        targetUserEmail: '',
        targetName: user.name,
        source: source,
      ),
    );
  }
}
