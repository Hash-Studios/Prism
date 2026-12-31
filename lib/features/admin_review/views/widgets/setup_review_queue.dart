import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/utils/localized_relative_time.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/reject_reasons.dart';
import 'package:Prism/features/admin_review/views/widgets/full_screen_image_view.dart';
import 'package:Prism/features/admin_review/views/widgets/moderation_bits.dart';
import 'package:Prism/features/admin_review/views/widgets/reject_reason_sheet.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

/// The Setups tab of the review page: each waiting setup with its screens, its parts, and Approve or Reject.
class SetupReviewQueue extends StatelessWidget {
  const SetupReviewQueue({super.key, required this.repository, required this.stream, required this.onRetry});

  final SetupsRepository repository;
  final Stream<List<HomeSetup>> stream;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return StreamBuilder<List<HomeSetup>>(
      stream: stream,
      builder: (BuildContext context, AsyncSnapshot<List<HomeSetup>> snapshot) {
        if (snapshot.hasError) {
          return GlintState(
            kind: GlintStateKind.error,
            title: l10n.setupsLoadError,
            body: l10n.adminCheckConnectionRetry,
            actionLabel: l10n.adminTryAgain,
            onAction: onRetry,
          );
        }
        final List<HomeSetup>? setups = snapshot.data;
        if (setups == null) return PrismSkeleton.cards(height: 320);
        if (setups.isEmpty) {
          return GlintState(
            kind: GlintStateKind.nothingNew,
            title: l10n.adminNothingToReview,
            body: l10n.setupsAdminEmpty,
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xxl),
          itemCount: setups.length,
          separatorBuilder: (_, _) => const SizedBox(height: PrismSpace.sm),
          itemBuilder: (_, int index) =>
              _SetupReviewCard(key: ValueKey<String>(setups[index].id), setup: setups[index], repository: repository),
        );
      },
    );
  }
}

class _SetupReviewCard extends StatefulWidget {
  const _SetupReviewCard({super.key, required this.setup, required this.repository});

  final HomeSetup setup;
  final SetupsRepository repository;

  @override
  State<_SetupReviewCard> createState() => _SetupReviewCardState();
}

class _SetupReviewCardState extends State<_SetupReviewCard> {
  bool _busy = false;

  HomeSetup get setup => widget.setup;

  void _track(String action) => unawaited(analytics.track(AdminReviewActionEvent(action: action, mode: 'list')));

  Future<void> _approve() async {
    final AppLocalizations l10n = context.l10n;
    setState(() => _busy = true);
    try {
      await widget.repository.review(setup.id);
      _track('setup_approved');
      toasts.success(l10n.setupsAdminApproved);
    } catch (error, stackTrace) {
      logger.e('Setup approval failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
      toasts.error(l10n.adminApprovalFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() => showRejectReasonSheet(
    context,
    title: context.l10n.setupsAdminReject,
    confirmLabel: context.l10n.adminReject,
    onSubmit: (String reason, RejectReason? _) async {
      await widget.repository.review(setup.id, reason: reason);
      _track('setup_rejected');
    },
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupPart? icons = setup.icons;
    final DateTime? sent = setup.submittedAt;
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: _screen(setup.home, l10n.setupsHomeScreen)),
              const SizedBox(width: PrismSpace.sm),
              Expanded(child: setup.lock == null ? const SizedBox() : _screen(setup.lock!, l10n.setupsLockScreen)),
            ],
          ),
          const SizedBox(height: PrismSpace.sm),
          Text(setup.name, style: PrismTextStyles.cardTitle(context)),
          const SizedBox(height: PrismSpace.xs),
          if (setup.note.isNotEmpty) ModerationFact(label: l10n.setupsNoteFact, value: setup.note),
          ModerationFact(label: l10n.adminBy, value: setup.creatorName),
          ModerationFact(label: l10n.setupsPhone, value: setup.platform.label(l10n)),
          ModerationFact(
            label: l10n.setupsStyle,
            value: setup.styles.map((SetupStyle style) => style.label(l10n)).join(', '),
          ),
          ModerationFact(label: l10n.setupsWallpaper, value: setupWallpaperLabel(setup.wallpaper, l10n)),
          if (setup.launcher.isNotEmpty) ModerationFact(label: l10n.setupsLauncher, value: setup.launcher),
          if (icons != null) ModerationFact(label: l10n.setupsIcons, value: iconLookLabel(icons, l10n)),
          if (setup.widgets.isNotEmpty)
            ModerationFact(
              label: l10n.setupsWidgets,
              value: setup.widgets.map((SetupPart widget) => widget.name).join(', '),
            ),
          if (sent != null)
            ModerationFact(
              label: l10n.adminUploaded,
              value: localizedRelativeTime(l10n, sent, locale: Localizations.localeOf(context)),
            ),
          const SizedBox(height: PrismSpace.sm),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: PrismSpace.xs,
            runSpacing: PrismSpace.xs,
            children: <Widget>[
              ModerationDangerButton(label: l10n.adminReject, onPressed: _busy ? null : _reject),
              PrismButton(label: l10n.adminApprove, size: PrismButtonSize.compact, loading: _busy, onPressed: _approve),
            ],
          ),
        ],
      ),
    );
  }

  /// A tap opens it full size, because names and messages hide in a small picture.
  Widget _screen(SetupScreen screen, String label) => AspectRatio(
    aspectRatio: screen.aspectRatio,
    child: Semantics(
      button: true,
      label: context.l10n.setupsOpenFull(label),
      child: GestureDetector(
        onTap: () {
          PrismHaptics.tap();
          FullScreenImageView.show(context, screen.fullUrl);
        },
        child: SetupPicture(url: screen.thumbUrl, radius: PrismRadius.sm),
      ),
    ),
  );
}
