import 'dart:async';

import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/notification_scoreboard_card.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

enum _Audience {
  all('all', Icons.people_rounded),
  premium('premium', Icons.star_rounded),
  free('free', Icons.person_rounded),
  custom('custom', Icons.alternate_email_rounded);

  const _Audience(this.value, this.icon);

  final String value;
  final IconData icon;

  String label(AppLocalizations l10n) => switch (this) {
    _Audience.all => l10n.adminAllUsers,
    _Audience.premium => l10n.adminPremiumUsers,
    _Audience.free => l10n.adminFreeUsers,
    _Audience.custom => l10n.adminSpecificUser,
  };
}

typedef _NotificationDraft = ({
  String title,
  String body,
  String imageUrl,
  String targetEmail,
  _Audience audience,
  String route,
});

/// The Notifications tab: compose a push notification, pick who gets it, and queue it for the Cloud Function.
class NotificationSenderTab extends StatefulWidget {
  const NotificationSenderTab({super.key});

  @override
  State<NotificationSenderTab> createState() => _NotificationSenderTabState();
}

class _NotificationSenderTabState extends State<NotificationSenderTab> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _imageUrlController = TextEditingController();
  final TextEditingController _targetEmailController = TextEditingController();

  _Audience _audience = _Audience.all;
  String _route = 'announcement';
  bool _confirming = false;
  int _draftVersion = 0;

  /// The request ID of a failed send whose text was put back in the form. Sending the same content again reuses the
  /// ID, so a write that saved but lost its reply is overwritten instead of sent twice.
  String? _restoredRequestId;
  _NotificationDraft? _restoredDraft;
  String? _titleError;
  String? _bodyError;
  String? _emailError;

  static const List<String> _routeOptions = <String>['announcement', 'wall_of_the_day', 'follower', 'wall'];

  String _routeLabel(String value, AppLocalizations l10n) => switch (value) {
    'announcement' => l10n.adminAnnouncementInbox,
    'wall_of_the_day' => l10n.adminWallOfTheDay,
    'follower' => l10n.adminFollowersScreen,
    'wall' => l10n.adminWallOrUpload,
    _ => value,
  };

  bool get _isCustomTarget => _audience == _Audience.custom;

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _imageUrlController.dispose();
    _targetEmailController.dispose();
    super.dispose();
  }

  bool _validate() {
    final String email = _targetEmailController.text.trim();
    setState(() {
      _titleError = _titleController.text.trim().isEmpty ? context.l10n.adminTitleRequired : null;
      _bodyError = _bodyController.text.trim().isEmpty ? context.l10n.adminBodyRequired : null;
      _emailError = !_isCustomTarget
          ? null
          : email.isEmpty
          ? context.l10n.adminEmailRequired
          : !email.contains('@')
          ? context.l10n.adminValidEmailRequired
          : null;
    });
    return _titleError == null && _bodyError == null && _emailError == null;
  }

  void _clearForm() {
    _titleController.clear();
    _bodyController.clear();
    _imageUrlController.clear();
    _targetEmailController.clear();
    _draftVersion++;
    setState(() {
      _audience = _Audience.all;
      _titleError = null;
      _bodyError = null;
      _emailError = null;
    });
  }

  _NotificationDraft _currentDraft() => (
    title: _titleController.text.trim(),
    body: _bodyController.text.trim(),
    imageUrl: _imageUrlController.text.trim(),
    targetEmail: _targetEmailController.text.trim(),
    audience: _audience,
    route: _route,
  );

  Future<void> _send() async {
    if (_confirming || !_validate()) return;
    final AppLocalizations l10n = context.l10n;
    // Snapshot before the confirm dialog: a Retry that saves while it is open clears the form.
    final _NotificationDraft draft = _currentDraft();
    final String? restoredId = _restoredRequestId;
    final String requestId = restoredId != null && draft == _restoredDraft ? restoredId : AnalyticsCorrelation.newId();
    if (!_isCustomTarget) {
      _confirming = true;
      final bool ok;
      try {
        ok = await showPrismConfirm(
          context,
          title: l10n.adminSendToAudience(_audience.label(l10n).toLowerCase()),
          message: l10n.adminNotificationIrreversible,
          confirmLabel: l10n.adminSendNotification,
        );
      } finally {
        _confirming = false;
      }
      if (!ok || !mounted) return;
    }

    final String modifier = draft.audience == _Audience.custom ? draft.targetEmail : draft.audience.value;
    final String requestedBy = app_state.prismUser.email;
    _restoredRequestId = null;
    _restoredDraft = null;

    _clearForm();
    toasts.success(l10n.adminNotificationQueued);

    final int clearedVersion = _draftVersion;
    unawaited(
      _queueNotification(
        requestId: requestId,
        draft: draft,
        modifier: modifier,
        requestedBy: requestedBy,
        l10n: l10n,
        clearedVersion: clearedVersion,
      ),
    );
  }

  /// Writes the request under [requestId]. The Cloud Function sends on create only, so writing the same ID again
  /// after a lost reply cannot send the notification twice.
  ///
  /// [clearedVersion] is the form version right after this send cleared it. When the write fails and the form is
  /// still untouched, the draft goes back into the form. A Retry from the error toast resends with the same ID and
  /// leaves whatever the admin is typing alone.
  Future<void> _queueNotification({
    required String requestId,
    required _NotificationDraft draft,
    required String modifier,
    required String requestedBy,
    required AppLocalizations l10n,
    required int clearedVersion,
  }) async {
    try {
      await firestoreClient.setDoc(
        FirebaseCollections.notificationRequests,
        requestId,
        <String, dynamic>{
          'title': draft.title,
          'body': draft.body,
          'modifier': modifier,
          'route': draft.route,
          if (draft.imageUrl.isNotEmpty) 'imageUrl': draft.imageUrl,
          'requestedBy': requestedBy,
          'requestedAt': DateTime.now().millisecondsSinceEpoch,
        },
        merge: true,
        sourceTag: 'admin.send_notification',
      );
      if (mounted && _restoredRequestId == requestId && _currentDraft() == draft) {
        // A retry from the toast saved the draft that is still sitting unchanged in the form: clear it.
        _clearForm();
      }
      if (_restoredRequestId == requestId) {
        _restoredRequestId = null;
        _restoredDraft = null;
      }
    } catch (e, st) {
      logger.e('Admin notification send failed', tag: 'AdminNotif', error: e, stackTrace: st);
      toasts.error(
        l10n.adminNotificationQueueFailed,
        action: (
          label: l10n.adminRetry,
          onPressed: () {
            toasts.success(l10n.adminNotificationQueued);
            unawaited(
              _queueNotification(
                requestId: requestId,
                draft: draft,
                modifier: modifier,
                requestedBy: requestedBy,
                l10n: l10n,
                clearedVersion: -1,
              ),
            );
          },
        ),
      );
      if (mounted && _draftVersion == clearedVersion) {
        _draftVersion++;
        _restoredRequestId = requestId;
        _restoredDraft = draft;
        _titleController.text = draft.title;
        _bodyController.text = draft.body;
        _imageUrlController.text = draft.imageUrl;
        _targetEmailController.text = draft.targetEmail;
        setState(() {
          _audience = draft.audience;
          _route = draft.route;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xxl),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const NotificationScoreboardCard(),
          const SizedBox(height: PrismSpace.md),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrismTextField(
                  controller: _titleController,
                  label: context.l10n.adminTitleLabel,
                  maxLength: 65,
                  error: _titleError,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {
                    _draftVersion++;
                    _titleError = null;
                  }),
                ),
                const SizedBox(height: PrismSpace.sm),
                PrismTextField(
                  controller: _bodyController,
                  label: context.l10n.adminBodyLabel,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  error: _bodyError,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {
                    _draftVersion++;
                    _bodyError = null;
                  }),
                ),
                const SizedBox(height: PrismSpace.sm),
                PrismTextField(
                  controller: _imageUrlController,
                  label: context.l10n.adminImageUrlOptional,
                  hint: 'https://',
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) => _draftVersion++,
                ),
              ],
            ),
          ),
          PrismSectionHeader(title: context.l10n.accountAudience, small: true, padding: _sectionPadding),
          Wrap(
            spacing: PrismSpace.xs,
            runSpacing: PrismSpace.xs,
            children: <Widget>[
              for (final _Audience opt in _Audience.values)
                PrismChip(
                  label: opt.label(context.l10n),
                  icon: opt.icon,
                  selected: opt == _audience,
                  onTap: () => setState(() {
                    if (_audience != opt) _draftVersion++;
                    _audience = opt;
                    _emailError = null;
                  }),
                ),
            ],
          ),
          if (_isCustomTarget) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            PrismTextField(
              controller: _targetEmailController,
              label: context.l10n.adminUserEmail,
              hint: context.l10n.adminEmailExample,
              error: _emailError,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onChanged: (_) => setState(() {
                _draftVersion++;
                _emailError = null;
              }),
            ),
          ],
          PrismSectionHeader(title: context.l10n.accountOpens, small: true, padding: _sectionPadding),
          Wrap(
            spacing: PrismSpace.xs,
            runSpacing: PrismSpace.xs,
            children: <Widget>[
              for (final String opt in _routeOptions)
                PrismChip(
                  label: _routeLabel(opt, context.l10n),
                  selected: opt == _route,
                  onTap: () => setState(() {
                    if (_route != opt) _draftVersion++;
                    _route = opt;
                  }),
                ),
            ],
          ),
          ListenableBuilder(
            listenable: Listenable.merge(<TextEditingController>[
              _titleController,
              _bodyController,
              _imageUrlController,
            ]),
            builder: (BuildContext context, _) => _NotificationPreviewCard(
              title: _titleController.text,
              body: _bodyController.text,
              imageUrl: _imageUrlController.text,
            ),
          ),
          const SizedBox(height: PrismSpace.xl),
          PrismButton(
            label: context.l10n.adminSendNotification,
            icon: Icons.send_rounded,
            expand: true,
            onPressed: _send,
          ),
        ],
      ),
    );
  }

  static const EdgeInsets _sectionPadding = EdgeInsets.only(
    top: PrismSpace.xl,
    bottom: PrismSpace.xs,
    left: PrismSpace.xxs,
  );
}

class _NotificationPreviewCard extends StatelessWidget {
  const _NotificationPreviewCard({required this.title, required this.body, required this.imageUrl});

  final String title;
  final String body;
  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    if (title.isEmpty && body.isEmpty) return const SizedBox.shrink();

    final ColorScheme cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PrismSectionHeader(
          title: context.l10n.accountPreview,
          small: true,
          padding: _NotificationSenderTabState._sectionPadding,
        ),
        PrismCard(
          padding: const EdgeInsets.all(PrismSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(PrismRadius.xs)),
                child: Icon(Icons.notifications_rounded, color: cs.onPrimary, size: 20),
              ),
              const SizedBox(width: PrismSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (title.isNotEmpty)
                      Text(
                        title,
                        style: PrismTextStyles.rowTitle(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (body.isNotEmpty)
                      Text(body, style: PrismTextStyles.body(context), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              if (imageUrl.isNotEmpty) ...<Widget>[
                const SizedBox(width: PrismSpace.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(PrismRadius.xs),
                  child: CachedNetworkImage(
                    imageUrl: imageUrl,
                    cacheManager: PrismImageCache.instance,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
