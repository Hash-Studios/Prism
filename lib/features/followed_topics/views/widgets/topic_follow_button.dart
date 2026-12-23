import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/followed_topics/data/followed_topics_store.dart';
import 'package:Prism/features/followed_topics/domain/entities/followed_topic.dart';
import 'package:Prism/features/followed_topics/views/topic_copy.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

/// Follow or Following on a category or mood page. A guest gets the sign-in prompt first.
///
/// The button sits on every topic page, so it also clears the topic's new-wall dot on Home when the page opens.
class TopicFollowButton extends StatelessWidget {
  const TopicFollowButton({super.key, required this.topic});

  final FollowedTopic topic;

  @override
  Widget build(BuildContext context) =>
      getIt.isRegistered<FollowedTopicsStore>() ? _FollowButton(topic: topic) : const SizedBox.shrink();
}

class _FollowButton extends StatefulWidget {
  const _FollowButton({required this.topic});

  final FollowedTopic topic;

  @override
  State<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<_FollowButton> {
  final FollowedTopicsStore _store = getIt<FollowedTopicsStore>();
  bool _signingIn = false;
  String? _hintUserId;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTopic());
  }

  Future<void> _loadTopic() async {
    final String userId = app_state.prismUser.id;
    await _store.ensureLoaded();
    if (mounted && app_state.prismUser.id == userId) {
      setState(() => _hintUserId = userId);
    }
    await _store.markSeen(widget.topic);
  }

  Future<void> _toggle({required bool wantFollow}) async {
    if (_signingIn) return;
    final AppLocalizations l10n = context.l10n;
    final FollowedTopic topic = widget.topic;
    final String name = topic.title(l10n);
    if (!app_state.prismUser.loggedIn) {
      setState(() => _signingIn = true);
      try {
        if (!await requireSignedInAction(context)) {
          if (!app_state.prismUser.loggedIn) {
            unawaited(
              analytics.track(
                TopicFollowFailedEvent(
                  kind: topic.kind.name,
                  topicId: topic.id,
                  action: wantFollow ? 'follow' : 'unfollow',
                  outcome: TopicFollowOutcomeValue.signInCancelled,
                  source: TopicFollowSourceValue.topicPage,
                ),
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        await _store.ensureLoaded();
      } finally {
        if (mounted) setState(() => _signingIn = false);
      }
      if (!mounted) return;
    }
    if (!wantFollow) {
      if (!_store.isFollowed(topic)) return;
      if (await _store.unfollow(topic)) {
        unawaited(
          analytics.track(
            TopicUnfollowedEvent(
              kind: topic.kind.name,
              topicId: topic.id,
              source: TopicFollowSourceValue.topicPage,
              followedCount: _store.topics.length,
            ),
          ),
        );
      } else {
        unawaited(
          analytics.track(
            TopicFollowFailedEvent(
              kind: topic.kind.name,
              topicId: topic.id,
              action: 'unfollow',
              outcome: TopicFollowOutcomeValue.failed,
              source: TopicFollowSourceValue.topicPage,
              followedCount: _store.topics.length,
            ),
          ),
        );
        toasts.error(l10n.topicFollowFailed);
      }
      return;
    }
    if (_store.isFollowed(topic)) return;
    switch (await _store.follow(topic)) {
      case TopicFollowResult.done:
        unawaited(
          analytics.track(
            TopicFollowedEvent(
              kind: topic.kind.name,
              topicId: topic.id,
              source: TopicFollowSourceValue.topicPage,
              followedCount: _store.topics.length,
            ),
          ),
        );
        toasts.success(l10n.topicFollowedToast(name));
      case TopicFollowResult.limit:
        unawaited(
          analytics.track(
            TopicFollowFailedEvent(
              kind: topic.kind.name,
              topicId: topic.id,
              action: 'follow',
              outcome: TopicFollowOutcomeValue.limit,
              source: TopicFollowSourceValue.topicPage,
              followedCount: _store.topics.length,
            ),
          ),
        );
        toasts.error(l10n.topicFollowLimit(FollowedTopic.maxFollowed));
      case TopicFollowResult.failed:
        unawaited(
          analytics.track(
            TopicFollowFailedEvent(
              kind: topic.kind.name,
              topicId: topic.id,
              action: 'follow',
              outcome: TopicFollowOutcomeValue.failed,
              source: TopicFollowSourceValue.topicPage,
              followedCount: _store.topics.length,
            ),
          ),
        );
        toasts.error(l10n.topicFollowFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final bool following = _store.isFollowed(widget.topic);
        final String name = widget.topic.title(l10n);
        final bool wantFollow = !following;
        return FeatureHint(
          id: HintId.followCategory,
          enabled:
              _hintUserId == app_state.prismUser.id &&
              widget.topic.kind == TopicKind.category &&
              !following &&
              !_signingIn,
          child: Semantics(
            container: true,
            button: true,
            enabled: !_signingIn,
            toggled: following,
            label: following ? l10n.topicUnfollowHint(name) : l10n.topicFollowHint(name),
            onTap: _signingIn ? null : () => unawaited(_toggle(wantFollow: wantFollow)),
            excludeSemantics: true,
            child: AnimatedSwitcher(
              duration: context.motion(PrismDurations.fast),
              child: PrismButton(
                key: ValueKey<bool>(following),
                label: following ? l10n.topicFollowing : l10n.topicFollow,
                icon: following ? Icons.check_rounded : Icons.add_rounded,
                variant: following ? PrismButtonVariant.tonal : PrismButtonVariant.primary,
                size: PrismButtonSize.compact,
                onPressed: _signingIn ? null : () => unawaited(_toggle(wantFollow: wantFollow)),
              ),
            ),
          ),
        );
      },
    );
  }
}
