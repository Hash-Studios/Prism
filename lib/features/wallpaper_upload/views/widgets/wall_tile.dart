import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_document.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/upload/wallpaper/wall_files.dart';
import 'package:Prism/features/wallpaper_upload/biz/wall_release.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/resubmit_wall_screen.dart';
import 'package:Prism/features/wallpaper_upload/views/pages/wall_metadata_editor.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/rejection_feedback.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/review_photo_preview.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/review_tile_parts.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// One upload in "Your uploads": a thumbnail, its review status, the file facts and the actions. A rejected upload
/// also shows the reviewer's reason.
class WallTile extends StatefulWidget {
  const WallTile(this.wallpaper, {super.key, required this.rejected});

  final FirestoreDocument wallpaper;
  final bool rejected;

  @override
  State<WallTile> createState() => _WallTileState();
}

class _WallTileState extends State<WallTile> {
  FirestoreDocument get wallpaper => widget.wallpaper;
  bool get rejected => widget.rejected;
  bool _deleting = false;

  /// Wall ids whose variant link was already tracked in this app run.
  static final Set<String> _trackedVariantLinks = <String>{};

  /// The server gives a free upload back when the files of a pending wall from this week are deleted. It never counts
  /// AI walls, so only the app has to give those back.
  bool get _givesUploadBack {
    final DateTime? createdAt = wallpaper.createdAt;
    return !rejected &&
        !app_state.prismUser.premium &&
        createdAt != null &&
        UploadQuota.countsThisWeek(createdAt) &&
        (wallpaper.data()['isAiGenerated'] == true || hasWallFiles(wallpaper.data()));
  }

  Future<void> _confirmDelete() async {
    if (_deleting) return;
    final l10n = context.l10n;
    final bool givesUploadBack = _givesUploadBack;
    final confirmed = await showPrismConfirm(
      context,
      title: rejected ? l10n.wallpaperUploadDeleteConfirmTitle : l10n.wallUploadWithdrawTitle,
      message: rejected
          ? l10n.corePopupCannotUndo
          : givesUploadBack
          ? '${l10n.wallUploadWithdrawBody} ${l10n.wallUploadWithdrawSlotBack}'
          : l10n.wallUploadWithdrawBody,
      confirmLabel: rejected ? l10n.wallUploadDeleteHistory : l10n.wallUploadWithdraw,
      destructive: true,
    );
    if (!confirmed || !mounted || _deleting) return;
    setState(() => _deleting = true);
    try {
      await _deleteDoc(
        collection: rejected ? FirebaseCollections.rejectedWalls : FirebaseCollections.walls,
        id: wallpaper.id,
        sourceTag: rejected ? 'review.rejectedWall.delete' : 'review.wall.delete',
        successToast: rejected ? l10n.wallpaperUploadDeleted : l10n.wallUploadWithdrawn,
        l10n: l10n,
        pendingWallData: rejected ? null : wallpaper.data(),
        releaseUploadFrom: givesUploadBack ? wallpaper.createdAt : null,
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget? _variantStatus(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextStyle style = PrismTextStyles.caption(context);
    final Object? rawLink = wallpaper.data()['variantLink'];
    final VariantLinkResultValue? result = VariantLinkResultValue.fromWire(rawLink is String ? rawLink : null);
    if (result == null) {
      final Object? variantOf = wallpaper.data()['variantOf'];
      if (variantOf is! String || variantOf.isEmpty) return null;
      return Text(l10n.wallVariantPending, style: style);
    }
    if (_trackedVariantLinks.add(wallpaper.id)) {
      analytics.track(WallpaperVariantLinkResolvedEvent(wallId: wallpaper.id, result: result));
    }
    final String? reason = switch (result) {
      VariantLinkResultValue.linked => null,
      VariantLinkResultValue.notFound => l10n.wallVariantDroppedNotFound,
      VariantLinkResultValue.notOwner => l10n.wallVariantDroppedNotOwner,
      VariantLinkResultValue.notApproved => l10n.wallVariantDroppedNotApproved,
      VariantLinkResultValue.groupFull => l10n.wallVariantDroppedFull,
      VariantLinkResultValue.aspectRatio => l10n.wallVariantDroppedAspect,
    };
    if (reason == null) return Text(l10n.wallVariantLinked, style: style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(l10n.wallVariantDroppedTitle, style: style),
        Text(reason, style: style),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final DateTime? createdAt = wallpaper.createdAt;
    final String facts = _formatFacts(wallpaper.resolution, wallpaper.size);
    final Widget? variantStatus = _variantStatus(context);
    final WallRelease release = WallRelease.of(wallpaper);
    final String? releaseWhen = release.releaseAt == null
        ? null
        : releaseWhenText(
            release.releaseAt!,
            now: DateTime.now(),
            locale: context.l10n.localeName,
            use24h: MediaQuery.alwaysUse24HourFormatOf(context),
          );
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _Thumbnail(wallpaper: wallpaper),
              const SizedBox(width: PrismSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (!rejected && release.state == WallReleaseState.scheduled && releaseWhen != null)
                      PrismTag(
                        label: context.l10n.wallReleaseLabel(releaseWhen),
                        tone: PrismTone.accent,
                        icon: Icons.event_available_rounded,
                        maxLines: null,
                      )
                    else ...<Widget>[
                      PrismTag(
                        label: rejected ? context.l10n.wallpaperUploadRejected : context.l10n.wallpaperUploadInReview,
                        tone: rejected ? PrismTone.danger : PrismTone.warning,
                        icon: rejected ? Icons.close_rounded : Icons.schedule_rounded,
                      ),
                      if (!rejected && releaseWhen != null) ...<Widget>[
                        const SizedBox(height: PrismSpace.xxs),
                        Text(
                          context.l10n.wallReleaseLabel(releaseWhen),
                          style: PrismTextStyles.caption(context).copyWith(color: cs.onSurface),
                        ),
                      ],
                    ],
                    if (createdAt != null) ...<Widget>[
                      const SizedBox(height: PrismSpace.xs),
                      Text(
                        '${DateFormat.yMMMd(context.l10n.localeName).format(createdAt.toLocal())} '
                        '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(createdAt.toLocal()), alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat)}',
                        style: PrismTextStyles.caption(context),
                      ),
                    ],
                    if (facts.isNotEmpty) ...<Widget>[
                      const SizedBox(height: PrismSpace.xxs),
                      Text(facts, style: PrismTextStyles.caption(context)),
                    ],
                    if (variantStatus != null) ...<Widget>[const SizedBox(height: PrismSpace.xxs), variantStatus],
                    const SizedBox(height: PrismSpace.xs),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          ReviewDownloadButton(
                            link: wallpaper.wallpaperUrl,
                            kind: SaveMediaKind.wallpaper,
                            event: DownloadOwnWallEvent(link: wallpaper.wallpaperUrl),
                            successMessage: context.l10n.wallpaperUploadSavedToPictures,
                            failLogSuffix: rejected ? 'rejected wall download' : 'review wall download',
                            showNotification: true,
                          ),
                          PrismIconButton(
                            icon: Icons.delete_outline_rounded,
                            tooltip: rejected ? context.l10n.wallUploadDeleteHistory : context.l10n.wallUploadWithdraw,
                            color: cs.error,
                            // The confirm sheet's own button plays the tap.
                            onPressed: _deleting ? null : _confirmDelete,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (rejected) RejectionFeedback(reason: wallpaper.data()['rejectionReason']?.toString()),
          const SizedBox(height: PrismSpace.sm),
          PrismButton(
            label: rejected ? context.l10n.wallResubmitAction : context.l10n.wallMetadataEdit,
            variant: PrismButtonVariant.tonal,
            expand: true,
            onPressed: _deleting
                ? null
                : () {
                    Navigator.of(context).push<Object?>(
                      MaterialPageRoute(
                        builder: (_) => rejected
                            ? ResubmitWallScreen(rejectedDocId: wallpaper.id)
                            : WallMetadataEditor(wall: wallpaper, approved: false),
                      ),
                    );
                  },
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.wallpaper});

  final FirestoreDocument wallpaper;

  static const double _width = 72;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final BorderRadius radius = BorderRadius.circular(PrismRadius.sm);
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final Widget fallback = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(child: Icon(Icons.broken_image_rounded, color: cs.onSurface.withValues(alpha: 0.3))),
    );
    return Semantics(
      button: true,
      label: context.l10n.wallpaperUploadViewWallpaper,
      excludeSemantics: true,
      onTap: () => _open(context),
      child: PressScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context),
          child: SizedBox(
            width: _width,
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: CachedNetworkImage(
                    imageUrl: wallpaper.wallpaperThumb,
                    cacheManager: PrismImageCache.instance,
                    fit: BoxFit.cover,
                    memCacheWidth: (_width * dpr).round(),
                    placeholder: (_, _) => const PrismSkeleton(child: PrismBone(height: _width * 16 / 9, radius: 0)),
                    errorWidget: (_, _, _) => fallback,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    PrismHaptics.tap();
    showReviewPhotoPreview(context, url: wallpaper.wallpaperUrl, thumbUrl: wallpaper.wallpaperThumb);
  }
}

/// "1440x3200" and "2MB" become "1440 x 3200 · 2 MB". A part that is empty is left out.
String _formatFacts(String resolution, String size) {
  final String res = resolution.replaceFirstMapped(RegExp(r'^(\d+)x(\d+)$'), (m) => '${m[1]} x ${m[2]}');
  final String file = size.replaceFirstMapped(RegExp(r'^([\d.]+)\s*([KMG]B)$'), (m) => '${m[1]} ${m[2]}');
  return <String>[res, file].where((String part) => part.isNotEmpty).join(' · ');
}

Future<void> _deleteDoc({
  required String collection,
  required String id,
  required String sourceTag,
  required String successToast,
  required AppLocalizations l10n,
  Map<String, dynamic>? pendingWallData,
  DateTime? releaseUploadFrom,
}) async {
  Future<void> releaseUpload() async {
    if (releaseUploadFrom == null) return;
    try {
      await UploadQuota.releaseWeeklyUpload(releaseUploadFrom);
    } catch (error, stackTrace) {
      logger.w('Could not give the weekly upload back', tag: 'Upload', error: error, stackTrace: stackTrace);
    }
  }

  try {
    if (pendingWallData?['kind'] == 'live') {
      // Live asset deletion is blocked while the wall still references those assets.
      await firestoreClient.deleteDoc(collection, id, sourceTag: sourceTag);
      analytics.track(UploadWithdrawnEvent(assetId: id));
      try {
        await deleteWallFiles(pendingWallData!, throwOnFailure: true);
      } catch (error, stackTrace) {
        logger.e('live wall was withdrawn, but file cleanup failed ($sourceTag)', error: error, stackTrace: stackTrace);
        toasts.error('$successToast. ${l10n.wallpaperUploadDeleteError}');
        return;
      }
      await releaseUpload();
      toasts.success(successToast);
      return;
    }

    // A pending wall still holds a weekly upload slot. Deleting its files gives the slot back.
    if (pendingWallData != null) await deleteWallFiles(pendingWallData, throwOnFailure: true);
    await firestoreClient.deleteDoc(collection, id, sourceTag: sourceTag);
    // Last, so a withdraw that failed half way and was tried again gives one upload back, not two.
    await releaseUpload();
    if (pendingWallData != null) analytics.track(UploadWithdrawnEvent(assetId: id));
    toasts.success(successToast);
  } on FirestoreError catch (e, st) {
    logger.e('review delete failed ($sourceTag)', error: e, stackTrace: st);
    toasts.error(
      e.code == 'permission-denied' ? l10n.wallpaperUploadDeletePermissionError : l10n.wallpaperUploadDeleteError,
    );
  } catch (error, stackTrace) {
    logger.e('review file cleanup failed ($sourceTag)', error: error, stackTrace: stackTrace);
    toasts.error(l10n.wallpaperUploadDeleteError);
  } finally {
    // Also after a failure: the server gives the upload back as soon as the files are gone.
    if (pendingWallData != null) UploadLimits.invalidate();
  }
}
