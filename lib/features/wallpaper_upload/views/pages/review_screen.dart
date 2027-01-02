import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/creator_stats/views/widgets/stats_entry_button.dart';
import 'package:Prism/features/daily_flow/daily_moment_config.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/setups/views/widgets/my_setups_list.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/wall_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

export 'package:Prism/features/wallpaper_upload/views/widgets/wall_tile.dart' show WallTile;

@RoutePage()
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key, this.earnedCoins = 0, this.earnedCoinsOwnerId, this.showSetups = false});

  final int earnedCoins;
  final String? earnedCoinsOwnerId;

  /// Opens on the Setups tab. The tab is there only while setups are on.
  final bool showSetups;

  @override
  Widget build(BuildContext context) {
    if (SetupsConfig.enabled) {
      return DefaultTabController(
        // The controller reads initialIndex once, so each link to this page while it is open needs a new one. Navigation
        // makes fresh args for each request, and rebuilds keep them.
        key: ObjectKey(context.findAncestorWidgetOfExactType<RouteDataScope>()?.routeData.args ?? showSetups),
        length: 2,
        initialIndex: showSetups ? 1 : 0,
        child: PrismPage(
          title: context.l10n.wallpaperUploadYourUploads,
          onBack: () => Navigator.maybePop(context),
          actions: const <Widget>[StatsEntryButton(source: 'uploads')],
          headerBottom: PrismTabBar(
            onTap: (_) => PrismHaptics.selection(),
            tabs: <Widget>[Text(context.l10n.setupsWallpapers), Text(context.l10n.setupsTitle)],
          ),
          body: TabBarView(children: <Widget>[_walls(context), const MySetupsList()]),
        ),
      );
    }
    return PrismPage(
      title: context.l10n.wallpaperUploadYourUploads,
      onBack: () => Navigator.maybePop(context),
      actions: const <Widget>[StatsEntryButton(source: 'uploads')],
      body: _walls(context),
    );
  }

  Widget _walls(BuildContext context) => Column(
    children: [
      if (DailyMomentConfig.enabled && earnedCoins > 0 && earnedCoinsOwnerId == app_state.prismUser.id)
        Padding(
          padding: const EdgeInsets.all(PrismSpace.md),
          child: Text(
            context.l10n.economyCoinsEarned(earnedCoins),
            style: PrismTextStyles.body(context).copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      const Expanded(child: _WallReview()),
    ],
  );
}

class _WallReview extends StatefulWidget {
  const _WallReview();

  @override
  State<_WallReview> createState() => _WallReviewState();
}

class _WallReviewState extends State<_WallReview> {
  static const int _reviewListLimit = 100;

  late Stream<List<FirestoreDocument>> _rejected = _watchRejected();
  late Stream<List<FirestoreDocument>> _pending = _watchPending();
  bool _trackedLoad = false;

  Stream<List<FirestoreDocument>> _watchRejected() => firestoreClient.watchQuery<FirestoreDocument>(
    FirestoreQuerySpec(
      collection: FirebaseCollections.rejectedWalls,
      sourceTag: 'review.rejectedWalls',
      filters: <FirestoreFilter>[
        FirestoreFilter(field: 'email', op: FirestoreFilterOp.isEqualTo, value: app_state.prismUser.email),
      ],
      orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
      limit: _reviewListLimit,
      isStream: true,
    ),
    (data, docId) => FirestoreDocument(docId, data),
  );

  Stream<List<FirestoreDocument>> _watchPending() => firestoreClient.watchQuery<FirestoreDocument>(
    FirestoreQuerySpec(
      collection: FirebaseCollections.walls,
      sourceTag: 'review.pendingWalls',
      filters: <FirestoreFilter>[
        FirestoreFilter(field: 'email', op: FirestoreFilterOp.isEqualTo, value: app_state.prismUser.email),
        const FirestoreFilter(field: 'review', op: FirestoreFilterOp.isEqualTo, value: false),
      ],
      orderBy: const <FirestoreOrderBy>[FirestoreOrderBy(field: 'createdAt', descending: true)],
      limit: _reviewListLimit,
      isStream: true,
    ),
    (data, docId) => FirestoreDocument(docId, data),
  );

  void _retry() {
    _trackedLoad = false;
    unawaited(analytics.track(const ReviewScreenActionEvent(action: 'retry')));
    setState(() {
      _rejected = _watchRejected();
      _pending = _watchPending();
    });
  }

  void _openUploadSheet() {
    unawaited(analytics.track(const ReviewScreenActionEvent(action: 'empty_upload_cta')));
    showPrismSheet<void>(context, routeName: 'upload_bottom_panel', builder: (_) => const UploadBottomPanel());
  }

  static bool _resolved(AsyncSnapshot<List<FirestoreDocument>> s) => s.hasData || s.hasError;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FirestoreDocument>>(
      stream: _pending,
      builder: (context, pending) => StreamBuilder<List<FirestoreDocument>>(
        stream: _rejected,
        builder: (context, rejected) {
          if (!_resolved(pending) && !_resolved(rejected)) return PrismSkeleton.cards(height: 152);
          if (pending.hasError && rejected.hasError) {
            // After Retry both snapshots show the old error until the new streams answer.
            final bool fresh =
                pending.connectionState != ConnectionState.waiting &&
                rejected.connectionState != ConnectionState.waiting;
            if (!_trackedLoad && fresh) {
              _trackedLoad = true;
              unawaited(analytics.track(const ReviewScreenActionEvent(action: 'load_failed')));
            }
            return GlintState(
              kind: GlintStateKind.error,
              title: context.l10n.wallpaperUploadReviewLoadError,
              body: context.l10n.wallpaperCheckConnection,
              actionLabel: context.l10n.wallpaperTryAgain,
              onAction: _retry,
            );
          }
          final List<FirestoreDocument> pendingDocs = pending.data ?? const <FirestoreDocument>[];
          final List<FirestoreDocument> rejectedDocs = rejected.data ?? const <FirestoreDocument>[];
          if (!_trackedLoad && _resolved(pending) && _resolved(rejected)) {
            _trackedLoad = true;
            unawaited(
              analytics.track(
                ReviewScreenActionEvent(
                  action: 'opened',
                  pendingCount: pendingDocs.length,
                  rejectedCount: rejectedDocs.length,
                ),
              ),
            );
          }
          if (pending.hasData && rejected.hasData && pendingDocs.isEmpty && rejectedDocs.isEmpty) {
            return GlintState(
              kind: GlintStateKind.empty,
              title: context.l10n.wallpaperUploadReviewEmptyTitle,
              body: context.l10n.wallpaperUploadReviewEmptyBody,
              actionLabel: context.l10n.wallpaperUploadTitle,
              onAction: _openUploadSheet,
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.xxl),
            children: <Widget>[
              ..._section(
                title: context.l10n.wallpaperUploadInReview,
                snapshot: pending,
                docs: pendingDocs,
                rejected: false,
                error: context.l10n.wallpaperUploadReviewSectionError,
                first: true,
              ),
              ..._section(
                title: context.l10n.wallpaperUploadRejected,
                snapshot: rejected,
                docs: rejectedDocs,
                rejected: true,
                error: context.l10n.wallpaperUploadRejectedSectionError,
                first: pendingDocs.isEmpty && !pending.hasError,
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _section({
    required String title,
    required AsyncSnapshot<List<FirestoreDocument>> snapshot,
    required List<FirestoreDocument> docs,
    required bool rejected,
    required String error,
    required bool first,
  }) {
    if (snapshot.hasData && docs.isEmpty) return const <Widget>[];
    return <Widget>[
      PrismSectionHeader(
        title: title,
        small: true,
        padding: EdgeInsets.only(top: first ? PrismSpace.xs : PrismSpace.xl, bottom: PrismSpace.sm),
      ),
      // A wall that reports took back to review sends no message when an admin approves it again.
      if (!rejected && docs.any((FirestoreDocument doc) => doc.data()['heldForReview'] != true))
        Padding(
          padding: const EdgeInsets.only(bottom: PrismSpace.sm),
          child: Text(context.l10n.wallpaperUploadReviewPromise, style: PrismTextStyles.body(context)),
        ),
      if (snapshot.hasError)
        Row(
          children: <Widget>[
            Expanded(child: Text(error, style: PrismTextStyles.body(context))),
            PrismButton(
              label: context.l10n.wallpaperTryAgain,
              variant: PrismButtonVariant.ghost,
              size: PrismButtonSize.compact,
              onPressed: _retry,
            ),
          ],
        ),
      if (!snapshot.hasData && !snapshot.hasError)
        const PrismSkeleton(child: PrismBone(height: 152, radius: PrismRadius.lg)),
      for (final FirestoreDocument doc in docs)
        Padding(
          padding: const EdgeInsets.only(bottom: PrismSpace.sm),
          child: WallTile(doc, rejected: rejected),
        ),
    ];
  }
}
