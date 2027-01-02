import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/utils/localized_relative_time.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/biz/depth_override.dart';
import 'package:Prism/features/admin_review/biz/drop_reserve.dart';
import 'package:Prism/features/admin_review/biz/optimistic_admin_queue.dart';
import 'package:Prism/features/admin_review/biz/reject_reasons.dart';
import 'package:Prism/features/admin_review/biz/wall_moderation.dart';
import 'package:Prism/features/admin_review/data/admin_moderation_repository.dart';
import 'package:Prism/features/admin_review/views/widgets/desktop_submission_queue.dart';
import 'package:Prism/features/admin_review/views/widgets/moderation_card.dart';
import 'package:Prism/features/admin_review/views/widgets/notification_sender_tab.dart';
import 'package:Prism/features/admin_review/views/widgets/reject_reason_sheet.dart';
import 'package:Prism/features/admin_review/views/widgets/report_cards.dart';
import 'package:Prism/features/admin_review/views/widgets/setup_review_queue.dart';
import 'package:Prism/features/admin_review/views/widgets/wall_resubmission_notice.dart';
import 'package:Prism/features/desktop_submission/desktop_submission.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/wallpaper_upload/biz/wall_release.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rxdart/rxdart.dart';

@RoutePage()
class AdminReviewScreen extends StatefulWidget {
  const AdminReviewScreen({
    super.key,
    this.repository,
    this.desktopRepository,
    this.setupsRepository,
    this.scheduleThumbnailPrecache,
  });

  final AdminModerationRepository? repository;
  final DesktopSubmissionRepository? desktopRepository;
  final SetupsRepository? setupsRepository;
  @visibleForTesting
  final void Function(void Function(Duration))? scheduleThumbnailPrecache;

  @override
  State<AdminReviewScreen> createState() => _AdminReviewScreenState();
}

class _AdminReviewScreenState extends State<AdminReviewScreen> with SingleTickerProviderStateMixin {
  static const int _precacheThumbCount = 10;

  late TabController _controller;
  late final AdminModerationRepository _repository;
  late final DesktopSubmissionRepository _desktopRepository;

  /// Null while setups are off, and then the tab is not there.
  late final SetupsRepository? _setupsRepository = SetupsConfig.enabled
      ? widget.setupsRepository ?? getIt<SetupsRepository>()
      : null;
  late Stream<List<HomeSetup>> _setupsStream;
  final OptimisticAdminQueue _wallQueue = OptimisticAdminQueue();
  final OptimisticAdminQueue _reportQueue = OptimisticAdminQueue();
  final ValueNotifier<Set<String>> _hiddenDesktopIds = ValueNotifier<Set<String>>(const <String>{});
  late final DesktopReviewQueueCubit _desktopQueueCubit;
  late final VoidCallback _detachPendingWallsOverlay;
  late final Listenable _badgeListenable;
  late Stream<List<FirestoreDocument>> _pendingWallsStream;
  late Stream<List<FirestoreDocument>> _openReportsStream;
  late Stream<List<DesktopSubmission>> _desktopQueueStream;
  late Stream<(List<FirestoreDocument>, List<FirestoreDocument>, List<DesktopSubmission>)> _liveListsStream;
  final Map<String, Future<String?>> _requestTexts = <String, Future<String?>>{};
  final Set<String> _precachedUrls = <String>{};
  final Map<String, RejectReasonDraft> _wallRejectionDrafts = {};
  final Map<String, RejectReasonDraft> _desktopRejectionDrafts = {};
  final Map<String, RejectReasonDraft> _reportRejectionDrafts = {};
  EditorsChoiceCubit? _picks;

  static const List<String> _tabNames = <String>['walls', 'reports', 'desktop', 'notifications', 'setups'];
  int _lastTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? getIt<AdminModerationRepository>();
    _desktopRepository = widget.desktopRepository ?? getIt<DesktopSubmissionRepository>();
    _detachPendingWallsOverlay = _repository.attachPendingWallsOverlay(_wallQueue.applyToWalls);
    _badgeListenable = Listenable.merge(<Listenable>[_wallQueue, _reportQueue, _hiddenDesktopIds]);
    _controller = TabController(length: _setupsRepository == null ? 4 : 5, vsync: this)
      ..addListener(() {
        if (!_controller.indexIsChanging && _controller.index != _lastTabIndex) {
          _lastTabIndex = _controller.index;
          unawaited(
            analytics.track(
              AdminReviewActionEvent(action: 'tab_switched', mode: 'list', detail: _tabNames[_controller.index]),
            ),
          );
        }
        setState(() {});
      });
    _subscribeStreams();
    _desktopQueueCubit = DesktopReviewQueueCubit(
      _desktopRepository,
      queueStream: _desktopQueueStream,
      onHiddenIdsChanged: _onHiddenDesktopIdsChanged,
    )..start();
  }

  void _subscribeStreams() {
    _pendingWallsStream = _repository.watchPendingWalls().doOnData(_wallQueue.reconcileWalls).shareReplay(maxSize: 1);
    _openReportsStream = _repository
        .watchOpenContentReports()
        .doOnData((List<FirestoreDocument> docs) {
          _reportQueue.reconcileIds(docs.map((FirestoreDocument r) => r.id).toSet());
          final List<String> wallReportTargetIds = docs
              .where((FirestoreDocument r) => r.payload['contentType']?.toString() == 'wall')
              .map((FirestoreDocument r) => r.payload['targetFirestoreDocId']?.toString() ?? '')
              .where((String id) => id.isNotEmpty)
              .toList(growable: false);
          if (wallReportTargetIds.isNotEmpty) {
            unawaited(_repository.prewarmReviewContexts(wallReportTargetIds));
          }
        })
        .shareReplay(maxSize: 1);
    _desktopQueueStream = _desktopRepository.watchReviewQueue().shareReplay(maxSize: 1);
    _setupsStream = (_setupsRepository?.watchReviewQueue() ?? const Stream<List<HomeSetup>>.empty()).shareReplay(
      maxSize: 1,
    );
    _liveListsStream =
        Rx.combineLatest3<
          List<FirestoreDocument>,
          List<FirestoreDocument>,
          List<DesktopSubmission>,
          (List<FirestoreDocument>, List<FirestoreDocument>, List<DesktopSubmission>)
        >(
          _pendingWallsStream,
          _openReportsStream,
          _desktopQueueStream,
          (List<FirestoreDocument> walls, List<FirestoreDocument> reports, List<DesktopSubmission> desktop) =>
              (walls, reports, desktop),
        );
  }

  void _onHiddenDesktopIdsChanged(Set<String> hiddenIds) {
    if (!mounted) return;
    if (!setEquals(_hiddenDesktopIds.value, hiddenIds)) {
      _hiddenDesktopIds.value = Set<String>.unmodifiable(hiddenIds);
    }
  }

  void _precacheThumbnails(List<FirestoreDocument> walls) {
    final List<String> toPrecache = <String>[];
    for (final FirestoreDocument wall in walls.take(_precacheThumbCount)) {
      final String url = wall.wallpaperThumb;
      if (url.isNotEmpty && _precachedUrls.add(url)) {
        toPrecache.add(url);
      }
    }
    if (toPrecache.isEmpty) return;
    final schedule = widget.scheduleThumbnailPrecache ?? WidgetsBinding.instance.addPostFrameCallback;
    schedule((_) {
      if (!mounted) return;
      for (final String url in toPrecache) {
        unawaited(
          precacheImage(
            CachedNetworkImageProvider(url, cacheManager: PrismImageCache.instance),
            context,
            onError: (Object _, StackTrace? _) {},
          ).catchError((Object _, StackTrace _) {}),
        );
      }
    });
  }

  void _retryStreams() {
    PrismHaptics.tap();
    _requestTexts.clear();
    _precachedUrls.clear();
    setState(() {
      _subscribeStreams();
      _desktopQueueCubit.updateStream(_desktopQueueStream);
    });
  }

  Future<String?> _requestText(String requestId) {
    final Future<String?>? cached = _requestTexts[requestId];
    if (cached != null) return cached;

    late final Future<String?> request;
    request = _repository
        .requestText(requestId)
        .then(
          (String? text) => text,
          onError: (Object error, StackTrace stackTrace) {
            if (identical(_requestTexts[requestId], request)) _requestTexts.remove(requestId);
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    _requestTexts[requestId] = request;
    return request;
  }

  @override
  void dispose() {
    _detachPendingWallsOverlay();
    unawaited(_desktopQueueCubit.close());
    _wallQueue.dispose();
    _reportQueue.dispose();
    _hiddenDesktopIds.dispose();
    unawaited(_picks?.close());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<(List<FirestoreDocument>, List<FirestoreDocument>, List<DesktopSubmission>)>(
      stream: _liveListsStream,
      builder:
          (
            BuildContext context,
            AsyncSnapshot<(List<FirestoreDocument>, List<FirestoreDocument>, List<DesktopSubmission>)> countSnapshot,
          ) {
            final (List<FirestoreDocument>, List<FirestoreDocument>, List<DesktopSubmission>)? data =
                countSnapshot.hasError || countSnapshot.connectionState == ConnectionState.waiting
                ? null
                : countSnapshot.data;
            return ListenableBuilder(
              listenable: _badgeListenable,
              builder: (BuildContext context, Widget? child) {
                final (int, int, int)? counts = data == null
                    ? null
                    : (
                        _wallQueue
                            .applyToWalls(data.$1)
                            .where((FirestoreDocument wall) => !AdminModerationRepository.awaitsRelease(wall))
                            .length,
                        _reportQueue.filterHidden(data.$2, (FirestoreDocument r) => r.id).length,
                        data.$3.where((DesktopSubmission s) => !_hiddenDesktopIds.value.contains(s.id)).length,
                      );
                String withCount(String name, int? n) => n == null ? name : '$name ($n)';
                final List<String> labels = <String>[
                  withCount(context.l10n.adminWalls, counts?.$1),
                  withCount(context.l10n.adminReports, counts?.$2),
                  withCount(context.l10n.adminDesktop, counts?.$3),
                  context.l10n.adminNotifications,
                  context.l10n.setupsTitle,
                ];
                return PrismPage(
                  title: context.l10n.adminTitle,
                  actions: <Widget>[
                    PrismIconButton(
                      icon: PrismIcons.swipe,
                      tooltip: context.l10n.adminSwipeReview,
                      onPressed: () {
                        PrismHaptics.tap();
                        unawaited(context.router.push(const SwipeReviewRoute()));
                      },
                    ),
                    PrismIconButton(
                      icon: PrismIcons.redeem,
                      tooltip: context.l10n.promoAdminEntry,
                      onPressed: () {
                        PrismHaptics.tap();
                        unawaited(context.router.push(PromoCodesAdminRoute()));
                      },
                    ),
                    if (PlaceConfig.enabled)
                      PrismIconButton(
                        icon: PrismIcons.gridView,
                        tooltip: context.l10n.placeTitle,
                        onPressed: () {
                          PrismHaptics.tap();
                          unawaited(context.router.push(PlaceRoute(source: 'admin')));
                        },
                      ),
                  ],
                  headerBottom: Padding(
                    padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xxs, PrismSpace.page, PrismSpace.sm),
                    // Five labels do not fit side by side on a phone, so they scroll.
                    child: _controller.length > 4
                        ? PrismTabBar(controller: _controller, tabs: <Widget>[for (final String l in labels) Text(l)])
                        : PrismSegmented<int>(
                            values: const <int>[0, 1, 2, 3],
                            selected: _controller.index,
                            labelOf: (int i) => labels[i],
                            onChanged: _controller.animateTo,
                          ),
                  ),
                  body: child!,
                );
              },
              child: TabBarView(
                controller: _controller,
                children: <Widget>[
                  _buildWallTab(),
                  _buildReportsTab(),
                  DesktopSubmissionQueue(
                    repository: _desktopRepository,
                    cubit: _desktopQueueCubit,
                    onRetry: _retryStreams,
                    rejectionDrafts: _desktopRejectionDrafts,
                  ),
                  const NotificationSenderTab(),
                  if (_setupsRepository case final SetupsRepository setups)
                    SetupReviewQueue(repository: setups, stream: _setupsStream, onRetry: _retryStreams),
                ],
              ),
            );
          },
    );
  }

  Widget _buildWallTab() {
    return _buildPendingTab(
      stream: _pendingWallsStream,
      queue: _wallQueue,
      applyQueue: _wallQueue.applyToWalls,
      keyPrefix: 'wall',
      emptyLabel: context.l10n.adminNothingToReview,
      emptyBody: context.l10n.adminNewWallpapersPending,
      errorLabel: context.l10n.adminPendingWallsLoadError,
      loadingHeight: 240,
      onVisibleDocs: _precacheThumbnails,
      itemBuilder: (BuildContext context, FirestoreDocument wall) {
        final AppLocalizations l10n = context.l10n;
        final String previewUrl = wall.wallpaperThumb;
        final DateTime? createdAt = wall.createdAt;
        final bool reserved = wall.payload['dropReserved'] == true;
        final Object? rawRequestId = wall.payload['requestId'];
        final String requestId = rawRequestId is String ? rawRequestId : '';
        if (requestId.isEmpty) return _wallCard(context, wall, previewUrl, createdAt, reserved, null);
        return FutureBuilder<String?>(
          future: _requestText(requestId),
          builder: (BuildContext context, AsyncSnapshot<String?> snapshot) => _wallCard(
            context,
            wall,
            previewUrl,
            createdAt,
            reserved,
            snapshot.connectionState == ConnectionState.done ? snapshot.data ?? l10n.adminUnknown : '…',
          ),
        );
      },
    );
  }

  /// "Fri 18:00 · Fri 14 Nov, 12:30 UTC": the admin's local time and UTC, since creators pick in their own zone.
  String? _releaseWhen(BuildContext context, FirestoreDocument wall) {
    final DateTime? releaseAt = WallRelease.of(wall).releaseAt;
    if (releaseAt == null) return null;
    final String local = releaseWhenText(
      releaseAt,
      now: DateTime.now(),
      locale: context.l10n.localeName,
      use24h: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$local · ${releaseUtcText(releaseAt)}';
  }

  String? _releaseFact(BuildContext context, FirestoreDocument wall) {
    final String? when = _releaseWhen(context, wall);
    if (when == null) return null;
    return AdminModerationRepository.awaitsRelease(wall)
        ? context.l10n.adminReleaseApproved(when)
        : context.l10n.adminReleaseRequested(when);
  }

  Widget _wallCard(
    BuildContext context,
    FirestoreDocument wall,
    String previewUrl,
    DateTime? createdAt,
    bool reserved,
    String? requestText,
  ) {
    final AppLocalizations l10n = context.l10n;
    final DateTime? releaseAt = WallRelease.of(wall).releaseAt;
    final bool hasFutureRelease = releaseAt != null && releaseAt.isAfter(DateTime.now());
    final String? release = _releaseWhen(context, wall);
    return ModerationCard(
      previewUrl: previewUrl,
      fullUrl: wall.wallpaperUrl.isNotEmpty ? wall.wallpaperUrl : previewUrl,
      facts: <(String, String)>[
        (context.l10n.adminWallId, wall.id),
        (context.l10n.adminBy, wall.by.isNotEmpty ? wall.by : context.l10n.adminUnknown),
        (context.l10n.adminEmail, wall.email.isNotEmpty ? wall.email : context.l10n.adminUnknown),
        (
          context.l10n.adminUploaded,
          createdAt != null
              ? localizedRelativeTime(context.l10n, createdAt, locale: Localizations.localeOf(context))
              : context.l10n.adminUnknown,
        ),
        (context.l10n.adminDepth, depthTierLabel(context.l10n, wallDepthTier(wall))),
        if (reserved) (context.l10n.adminDrop, context.l10n.adminReservedForNextDrop),
        if (requestText != null) (context.l10n.adminFillsRequest, requestText),
        if (_releaseFact(context, wall) case final String releaseFact) (context.l10n.wallReleaseTitle, releaseFact),
      ],
      reserved: reserved,
      approved: AdminModerationRepository.awaitsRelease(wall),
      moderation: wallModeration(wall),
      details: WallResubmissionNotice(wallDocId: wall.id),
      liveData: wall.data(),
      onToggleReserve: canReserveForDrop(wall)
          ? () {
              toasts.success(reserved ? l10n.adminRemovedFromNextDrop : l10n.adminReservedForNextDrop);
              unawaited(
                _wallQueue.runOptimisticPatch(
                  id: wall.id,
                  patch: <String, Object?>{'dropReserved': !reserved},
                  commit: () async {
                    if (reserved) {
                      await _repository.undoReserveWallForDrop(wall);
                    } else {
                      await _repository.reserveWallForDrop(wall);
                    }
                    unawaited(
                      analytics.track(
                        AdminReviewActionEvent(action: reserved ? 'wall_unreserved' : 'wall_reserved', mode: 'list'),
                      ),
                    );
                  },
                  onError: (Object error, StackTrace stackTrace) {
                    logger.e('Admin drop reserve failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
                    unawaited(
                      analytics.track(
                        const AdminReviewActionEvent(action: 'action_failed', mode: 'list', detail: 'reserve'),
                      ),
                    );
                    toasts.error(l10n.adminReserveUpdateFailed);
                  },
                ),
              );
              return Future<void>.value();
            }
          : null,
      onApprove: () {
        void onApproveError(Object error, StackTrace stackTrace) {
          logger.e('Admin approval failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
          unawaited(
            analytics.track(const AdminReviewActionEvent(action: 'action_failed', mode: 'list', detail: 'approve')),
          );
          toasts.error(l10n.adminApprovalFailed);
        }

        if (hasFutureRelease) {
          toasts.success(release != null ? l10n.adminReleaseApproved(release) : l10n.adminWallpaperApproved);
          unawaited(
            _wallQueue.runOptimisticPatch(
              id: wall.id,
              patch: <String, Object?>{'releaseApprovedAt': DateTime.now().toUtc(), 'dropReserved': null},
              commit: () async {
                // The release time can pass while the card is open, so the reply decides.
                final bool scheduled = await _repository.approveWall(wall);
                unawaited(
                  analytics.track(
                    AdminReviewActionEvent(
                      action: 'wall_approved',
                      mode: 'list',
                      detail: scheduled ? 'scheduled' : 'live',
                    ),
                  ),
                );
              },
              onError: onApproveError,
            ),
          );
        } else {
          toasts.success(l10n.adminWallpaperApproved);
          unawaited(
            _wallQueue.runOptimisticHide(
              id: wall.id,
              commit: () async {
                final bool scheduled = await _repository.approveWall(wall);
                unawaited(
                  analytics.track(
                    AdminReviewActionEvent(
                      action: 'wall_approved',
                      mode: 'list',
                      detail: scheduled ? 'scheduled' : 'live',
                    ),
                  ),
                );
                if (scheduled) {
                  _wallQueue.promoteHiddenToPatch(wall.id, <String, Object?>{
                    'releaseApprovedAt': DateTime.now().toUtc(),
                    'dropReserved': null,
                  });
                }
              },
              onError: onApproveError,
            ),
          );
        }
        return Future<void>.value();
      },
      onApproveAndPick: reserved
          ? null
          : () {
              Future<void> commitApproveAndPick() async {
                final bool scheduled = await _repository.approveWall(wall);
                if (!hasFutureRelease && scheduled) {
                  _wallQueue.promoteHiddenToPatch(wall.id, <String, Object?>{
                    'releaseApprovedAt': DateTime.now().toUtc(),
                    'dropReserved': null,
                  });
                }
                try {
                  if (_picks == null && !mounted) {
                    final EditorsChoiceCubit tempPicks = getIt<EditorsChoiceCubit>();
                    try {
                      await tempPicks.setPick(wallDocId: wall.id, picked: true);
                      unawaited(analytics.track(const EditorsChoicePickChangedEvent(picked: true, surface: 'review')));
                    } finally {
                      unawaited(tempPicks.close());
                    }
                  } else {
                    await (_picks ??= getIt<EditorsChoiceCubit>()).setPick(wallDocId: wall.id, picked: true);
                    unawaited(analytics.track(const EditorsChoicePickChangedEvent(picked: true, surface: 'review')));
                  }
                } on EditorsChoiceNotEligible {
                  toasts.success(l10n.adminApprovedPickLater);
                } catch (error, stackTrace) {
                  logger.e(
                    'Admin approve-and-pick setPick failed',
                    tag: 'AdminReview',
                    error: error,
                    stackTrace: stackTrace,
                  );
                  toasts.error(l10n.coreSomethingWentWrong);
                }
              }

              void onApproveError(Object error, StackTrace stackTrace) {
                logger.e('Admin approval failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
                toasts.error(l10n.adminApprovalFailed);
              }

              if (hasFutureRelease) {
                toasts.success(release != null ? l10n.adminReleaseApproved(release) : l10n.editorsChoicePicked);
                unawaited(
                  _wallQueue.runOptimisticPatch(
                    id: wall.id,
                    patch: <String, Object?>{'releaseApprovedAt': DateTime.now().toUtc(), 'dropReserved': null},
                    commit: commitApproveAndPick,
                    onError: onApproveError,
                  ),
                );
              } else {
                toasts.success(l10n.editorsChoicePicked);
                unawaited(
                  _wallQueue.runOptimisticHide(id: wall.id, commit: commitApproveAndPick, onError: onApproveError),
                );
              }
              return Future<void>.value();
            },
      onReject: () => _confirmReject(
        context,
        draft: _wallRejectionDrafts[wall.id],
        onSubmit: (String reason, RejectReason? picked) {
          _wallRejectionDrafts[wall.id] = (reason: reason, picked: picked);
          toasts.success(l10n.adminWallpaperRejected);
          unawaited(
            _wallQueue.runOptimisticHide(
              id: wall.id,
              commit: () async {
                await _repository.rejectWall(wall, reason: reason);
                _wallRejectionDrafts.remove(wall.id);
                unawaited(
                  analytics.track(
                    AdminReviewActionEvent(action: 'wall_rejected', mode: 'list', detail: picked?.name ?? 'custom'),
                  ),
                );
              },
              onError: (Object error, StackTrace stackTrace) {
                logger.e('Admin reject failed', tag: 'AdminReview', error: error, stackTrace: stackTrace);
                unawaited(
                  analytics.track(
                    const AdminReviewActionEvent(action: 'action_failed', mode: 'list', detail: 'reject'),
                  ),
                );
                toasts.error(l10n.adminRejectSaveFailed);
              },
            ),
          );
          return Future<void>.value();
        },
      ),
    );
  }

  Widget _buildReportsTab() {
    return _buildPendingTab(
      stream: _openReportsStream,
      queue: _reportQueue,
      applyQueue: (List<FirestoreDocument> docs) => _reportQueue.filterHidden(docs, (FirestoreDocument r) => r.id),
      keyPrefix: 'report',
      emptyLabel: context.l10n.adminNoOpenReports,
      emptyBody: context.l10n.adminUserReportsShowHere,
      errorLabel: context.l10n.adminOpenReportsLoadError,
      loadingHeight: 200,
      itemBuilder: (BuildContext context, FirestoreDocument r) {
        final Map<String, dynamic> m = r.data();
        final String ct = m['contentType']?.toString() ?? '';
        final String tid = m['targetFirestoreDocId']?.toString() ?? '';
        final String reason = m['reason']?.toString() ?? '';
        final String uid = m['reporterUid']?.toString() ?? '';
        final DateTime? created = r.createdAt;
        final String timeStr = created == null
            ? ''
            : localizedRelativeTime(context.l10n, created, locale: Localizations.localeOf(context));
        if (ct == 'wall' && tid.isNotEmpty) {
          return WallContentReportCard(
            report: r,
            targetDocId: tid,
            reason: reason,
            reporterUid: uid,
            timeStr: timeStr,
            repository: _repository,
            optimisticQueue: _reportQueue,
            rejectionDrafts: _reportRejectionDrafts,
            onConfirmRemoveWithReason:
                ({required Future<void> Function(String reason, RejectReason? picked) onSubmit}) => _confirmReject(
                  context,
                  dialogTitle: context.l10n.adminRemoveWallpaper,
                  confirmButtonLabel: context.l10n.adminRemoveWallpaper,
                  draft: _reportRejectionDrafts[r.id],
                  onSubmit: onSubmit,
                ),
          );
        }
        final int colon = tid.lastIndexOf(':');
        if (ct == 'comment' && colon > 0 && colon < tid.length - 1) {
          return CommentReportCard(
            report: r,
            wallId: tid.substring(0, colon),
            commentId: tid.substring(colon + 1),
            reason: reason,
            reporterUid: uid,
            timeStr: timeStr,
            repository: _repository,
            optimisticQueue: _reportQueue,
          );
        }
        if (ct == 'folder' && tid.isNotEmpty) {
          return FolderReportCard(
            report: r,
            folderId: tid,
            reason: reason,
            reporterUid: uid,
            timeStr: timeStr,
            repository: _repository,
            optimisticQueue: _reportQueue,
          );
        }
        return GenericReportCard(
          report: r,
          contentType: ct,
          targetDocId: tid,
          reason: reason,
          reporterUid: uid,
          timeStr: timeStr,
          repository: _repository,
          optimisticQueue: _reportQueue,
        );
      },
    );
  }

  Widget _buildPendingTab({
    required Stream<List<FirestoreDocument>> stream,
    required OptimisticAdminQueue queue,
    required List<FirestoreDocument> Function(List<FirestoreDocument> docs) applyQueue,
    required String keyPrefix,
    required String emptyLabel,
    required String emptyBody,
    required String errorLabel,
    required double loadingHeight,
    required Widget Function(BuildContext context, FirestoreDocument doc) itemBuilder,
    void Function(List<FirestoreDocument> visibleDocs)? onVisibleDocs,
  }) {
    return StreamBuilder<List<FirestoreDocument>>(
      stream: stream,
      builder: (BuildContext context, AsyncSnapshot<List<FirestoreDocument>> snapshot) {
        if (snapshot.hasError) {
          return GlintState(
            kind: GlintStateKind.error,
            title: errorLabel,
            body: context.l10n.adminCheckConnectionRetry,
            actionLabel: context.l10n.adminTryAgain,
            onAction: _retryStreams,
          );
        }
        if (!snapshot.hasData) {
          return PrismSkeleton.cards(height: loadingHeight);
        }
        final List<FirestoreDocument> liveDocs = snapshot.data!;
        final Widget content = ListenableBuilder(
          listenable: queue,
          builder: (BuildContext context, Widget? _) {
            final List<FirestoreDocument> docs = applyQueue(liveDocs);
            if (docs.isEmpty) {
              return GlintState(kind: GlintStateKind.nothingNew, title: emptyLabel, body: emptyBody);
            }
            onVisibleDocs?.call(docs);
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.xxl),
              itemCount: docs.length,
              separatorBuilder: (_, _) => const SizedBox(height: PrismSpace.sm),
              findItemIndexCallback: (Key key) {
                final int index = docs.indexWhere(
                  (FirestoreDocument doc) => '$keyPrefix-${doc.id}' == (key as ValueKey<String>).value,
                );
                return index < 0 ? null : index;
              },
              itemBuilder: (BuildContext context, int index) => KeyedSubtree(
                key: ValueKey<String>('$keyPrefix-${docs[index].id}'),
                child: itemBuilder(context, docs[index]),
              ),
            );
          },
        );
        return keyPrefix == 'wall' && liveDocs.isNotEmpty
            ? WallResubmissionScope(walls: liveDocs, actions: _repository.metadataActions, child: content)
            : content;
      },
    );
  }

  Future<void> _confirmReject(
    BuildContext context, {
    required Future<void> Function(String reason, RejectReason? picked) onSubmit,
    String? dialogTitle,
    String? confirmButtonLabel,
    RejectReasonDraft? draft,
  }) {
    return showRejectReasonSheet(
      context,
      title: dialogTitle,
      confirmLabel: confirmButtonLabel,
      onSubmit: onSubmit,
      draft: draft,
    );
  }
}
