import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/profile/profile_completeness_evaluator.dart';
import 'package:Prism/core/widgets/coins/prism_coin_icon.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/profile_completeness/views/widgets/profile_completeness_copy.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Own-profile card: how complete the profile is, what is missing, and the way into the editor.
class ProfileCompletenessCard extends StatefulWidget {
  const ProfileCompletenessCard({super.key, required this.status, required this.onCompleteNow});

  final ProfileCompletenessStatus status;
  final Future<void> Function() onCompleteNow;

  @override
  State<ProfileCompletenessCard> createState() => _ProfileCompletenessCardState();
}

class _ProfileCompletenessCardState extends State<ProfileCompletenessCard> {
  bool _isLoading = false;

  String get _missingStepsWire => widget.status.missingSteps.map((step) => step.name).join(',');

  @override
  void initState() {
    super.initState();
    unawaited(
      analytics.track(
        ProfileCompletenessNudgeViewedEvent(
          sourceContext: 'profile_completeness_card',
          progressPercent: widget.status.percent,
          missingStepsCount: widget.status.missingSteps.length,
          missingSteps: _missingStepsWire,
          surface: 'profile_card',
        ),
      ),
    );
  }

  Future<void> _handleComplete() async {
    if (_isLoading) return;
    unawaited(
      analytics.track(
        ProfileCompletenessActionTappedEvent(
          sourceContext: 'profile_completeness_card',
          action: 'complete_now',
          progressPercent: widget.status.percent,
          missingSteps: _missingStepsWire,
          surface: 'profile_card',
        ),
      ),
    );
    setState(() => _isLoading = true);
    SemanticsService.sendAnnouncement(View.of(context), context.l10n.accountOpeningProfileEditor, TextDirection.ltr);
    try {
      await widget.onCompleteNow();
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final ProfileCompletenessStatus status = widget.status;
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(child: Text(context.l10n.accountCompleteYourProfile, style: PrismTextStyles.cardTitle(context))),
              Semantics(
                label: context.l10n.accountProfilePercentComplete(status.percent),
                excludeSemantics: true,
                child: Text(
                  '${formatLocalizedNumber(status.percent, context.l10n)}%',
                  style: PrismTextStyles.cardTitle(
                    context,
                  ).copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.xs),
          Row(
            children: <Widget>[
              const PrismCoinIcon(size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.l10n.accountEarnProfileCompletionCoins(CoinPolicy.profileCompletion),
                  style: PrismTextStyles.caption(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.sm),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: status.progress),
            duration: context.motion(PrismDurations.slow),
            curve: PrismCurves.enter,
            builder: (BuildContext context, double value, Widget? child) => PrismProgressBar(value: value),
          ),
          const SizedBox(height: PrismSpace.xs),
          for (final ProfileCompletenessStep step in status.missingSteps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: PrismSpace.xxs),
              child: Row(
                children: <Widget>[
                  Icon(Icons.radio_button_unchecked_rounded, size: 18, color: cs.onSurface.withValues(alpha: 0.4)),
                  const SizedBox(width: PrismSpace.xs),
                  Expanded(
                    child: Text(
                      profileCompletenessStepLabel(context.l10n, step),
                      style: PrismTextStyles.rowTitle(context).copyWith(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: PrismSpace.xxs),
          PrismButton(
            label: context.l10n.accountCompleteProfile,
            size: PrismButtonSize.compact,
            loading: _isLoading,
            onPressed: () => unawaited(_handleComplete()),
          ),
        ],
      ),
    );
  }
}
