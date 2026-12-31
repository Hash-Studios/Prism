import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/session/session.dart';
import 'package:Prism/features/setups/setups_config.dart';
import 'package:Prism/features/wallpaper_upload/biz/live_upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/biz/upload_batch.dart';
import 'package:Prism/features/wallpaper_upload/data/live_video_preparer.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:Prism/features/wallpaper_upload/views/widgets/upload_limits_note.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

class UploadBottomPanel extends StatefulWidget {
  const UploadBottomPanel({super.key, @visibleForTesting this.draftStoreForTesting});

  @visibleForTesting
  final UploadDraftStore? draftStoreForTesting;

  @override
  State<UploadBottomPanel> createState() => _UploadBottomPanelState();
}

class _UploadBottomPanelState extends State<UploadBottomPanel> {
  final ImagePicker _picker = ImagePicker();
  late final UploadDraftStore _draftStore = widget.draftStoreForTesting ?? UploadDraftStore();
  UploadDraft? _latestDraft;
  List<UploadDraft> _batchDrafts = const <UploadDraft>[];
  late String _latestDraftOwner = _draftOwner;
  int _draftLookupGeneration = 0;
  bool _picking = false;
  UploadLimits? _limits;

  int? get _serverUsed => _limits?.weeklyUsedBy(app_state.prismUser.id);
  int get _remainingFree => UploadQuota.remainingFreeUploadsThisWeek(serverUsed: _serverUsed ?? 0);

  String get _draftOwner => app_state.prismUser.loggedIn && app_state.prismUser.id.trim().isNotEmpty
      ? app_state.prismUser.id
      : UploadDraftStore.guestOwner;
  UploadDraft? get _visibleDraft => _latestDraftOwner == _draftOwner ? _latestDraft : null;
  List<UploadDraft> get _visibleBatch => _latestDraftOwner == _draftOwner ? _batchDrafts : const <UploadDraft>[];

  @override
  void initState() {
    super.initState();
    _loadLatestDraft();
    _loadLimits();
  }

  Future<void> _loadLimits() async {
    if (app_state.prismUser.premium) return;
    final String uid = app_state.prismUser.id;
    final UploadLimits? limits = await UploadLimits.load();
    if (mounted && limits != null && app_state.prismUser.id == uid && !app_state.prismUser.premium) {
      setState(() => _limits = limits);
    }
  }

  Future<void> _loadLatestDraft({String? ownerOverride}) async {
    final String owner = ownerOverride ?? _draftOwner;
    final int generation = ++_draftLookupGeneration;
    try {
      final UploadDraft? draft = await _draftStore.latestForOwner(owner);
      if (!mounted || generation != _draftLookupGeneration || owner != _draftOwner) return;
      setState(() {
        _latestDraftOwner = owner;
        _latestDraft = draft?.owner == owner ? draft : null;
      });
      final List<UploadDraft> batch = await _draftStore.latestBatchForOwner(owner);
      if (!mounted || generation != _draftLookupGeneration || owner != _draftOwner) return;
      if (batch.isNotEmpty || _batchDrafts.isNotEmpty) setState(() => _batchDrafts = batch);
    } catch (error, stackTrace) {
      logger.w('Could not restore upload draft entry', error: error, stackTrace: stackTrace);
    }
  }

  void _resumeLatestDraft() {
    final UploadDraft? draft = _latestDraftOwner == _draftOwner ? _latestDraft : null;
    if (draft == null || draft.owner != _draftOwner) {
      setState(() => _latestDraft = null);
      _loadLatestDraft();
      return;
    }
    final router = context.router;
    Navigator.pop(context);
    router.push(UploadWallRoute(image: draft.file, resumedDraft: draft));
  }

  Future<void> _resumeBatch() async {
    final String owner = _draftOwner;
    final List<UploadDraft> drafts = _visibleBatch;
    if (_picking || drafts.isEmpty || drafts.first.owner != owner) return;
    _picking = true;
    try {
      final UploadBatch batch = await UploadBatch.resume(drafts, _draftStore);
      if (!mounted || owner != _draftOwner) return batch.close();
      final router = context.router;
      Navigator.pop(context);
      router.push(EditWallRoute(image: batch.current, batch: batch));
    } on FileSystemException catch (error, stackTrace) {
      logger.w('Could not reopen the saved batch', error: error, stackTrace: stackTrace);
      if (mounted) await _loadLatestDraft();
    } finally {
      _picking = false;
    }
  }

  Future<void> _pickWallpaperImage() async {
    final int limit = uploadPickLimit(isPremium: app_state.prismUser.premium, remainingFree: _remainingFree);
    final List<XFile> picked = await _picker.pickMultiImage(limit: limit);
    if (!mounted || picked.isEmpty) {
      return;
    }
    final List<File> wallpapers = picked.take(limit).map((file) => File(file.path)).toList();
    final router = context.router;
    Navigator.pop(context);
    final UploadBatch? batch = wallpapers.length > 1 ? UploadBatch(wallpapers) : null;
    batch?.keepUnsent(_draftStore, _draftOwner);
    router.push(EditWallRoute(image: wallpapers.first, batch: batch));
  }

  Future<void> _pickLiveVideo() async {
    analytics.track(const LiveWallUploadStartedEvent());
    final XFile? picked = await _picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(seconds: 15),
    );
    if (!mounted || picked == null) return;
    final NavigatorState navigator = Navigator.of(context);
    final router = context.router;
    unawaited(
      showPrismSheet<void>(
        context,
        routeName: 'live_upload_checking_sheet',
        detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
        barrierDismissible: false,
        swipeDismissible: false,
        builder: (_) => PrismSheetBody(
          title: context.l10n.liveUploadChecking,
          showHandle: false,
          showCloseButton: false,
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: PrismSpace.lg),
            child: Center(child: PrismSpinner()),
          ),
        ),
      ),
    );
    final LivePrepResult result = await _checkLiveVideo(File(picked.path));
    navigator.pop();
    if (!mounted) return;
    switch (result) {
      case LivePrepReady(:final poster, :final input):
        Navigator.pop(context);
        router.push(UploadWallRoute(image: poster, live: input));
      case LivePrepRefused(:final error):
        if (await _showLiveRefusal(error)) await _pickLiveVideo();
    }
  }

  Future<LivePrepResult> _checkLiveVideo(File video) async {
    try {
      return await prepareLiveVideo(video);
    } catch (error, stackTrace) {
      logger.w('Live video check failed', error: error, stackTrace: stackTrace);
      return const LivePrepRefused(LiveVideoError.malformed);
    }
  }

  /// Returns true when the user picks another video.
  Future<bool> _showLiveRefusal(LiveVideoError error) async {
    final AppLocalizations l10n = context.l10n;
    final bool? pickAnother = await showPrismSheet<bool>(
      context,
      routeName: 'live_upload_refusal_sheet',
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      builder: (sheetContext) => PrismSheetBody(
        title: l10n.uploadKindLive,
        message: liveVideoErrorMessage(l10n, error),
        actions: <Widget>[
          PrismButton(
            label: l10n.liveUploadPickAnother,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          PrismButton(
            label: l10n.actionCancel,
            expand: true,
            variant: PrismButtonVariant.ghost,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    return pickAnother ?? false;
  }

  Future<void> _onWallpaperTap(WallKind kind) async {
    if (_picking) return;
    final bool wasSignedIn = app_state.prismUser.loggedIn;
    if (!await requireSignedInAction(context, triggerSource: 'upload_panel') || !mounted) return;
    _picking = true;
    try {
      if (!wasSignedIn && !app_state.prismUser.premium) {
        await _loadLimits();
        if (!mounted) return;
      }
      analytics.track(
        const UploadActionSelectedEvent(
          action: AnalyticsActionValue.uploadWallpaperSelected,
          entrypoint: EntryPointValue.bottomNav,
        ),
      );
      if (!app_state.prismUser.premium && _remainingFree == 0) {
        toasts.error(context.l10n.wallpaperUploadFreeQuotaMessage(UploadQuota.freeUploadsPerWeek));
        if (mounted) {
          Navigator.of(context).pop();
          await PaywallOrchestrator.instance.present(
            placement: PaywallPlacement.uploadLimitReached,
            source: 'upload_wallpaper_limit_reached',
          );
        }
        return;
      }
      PrismHaptics.tap();
      if (kind == WallKind.live) {
        await _pickLiveVideo();
      } else {
        await _pickWallpaperImage();
      }
    } on PlatformException catch (error) {
      // already_active means another screen has the gallery open, and the user is choosing there.
      if (error.code != 'already_active') rethrow;
    } finally {
      _picking = false;
    }
  }

  Future<void> _onSetupTap() async {
    if (!await requireSignedInAction(context, triggerSource: 'setup_share') || !mounted) return;
    PrismHaptics.tap();
    final router = context.router;
    Navigator.pop(context);
    router.push(ShareSetupRoute());
  }

  void _onAiTap() {
    PrismHaptics.tap();
    analytics.track(
      const UploadActionSelectedEvent(
        action: AnalyticsActionValue.uploadAiSelected,
        entrypoint: EntryPointValue.bottomNav,
      ),
    );
    final router = context.router;
    Navigator.pop(context);
    router.push(AiTabRoute());
  }

  @override
  Widget build(BuildContext context) {
    final bool isPremium = app_state.prismUser.premium;
    final TextStyle caption = PrismTextStyles.caption(context);
    final Color chevron = Theme.of(context).colorScheme.onSurface.withValues(alpha: PrismInk.iconAlpha);

    final Widget content = PrismSheetBody(
      title: context.l10n.wallpaperUploadCreateTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismGroup(
            children: <Widget>[
              if (SetupsConfig.enabled)
                PrismRow(
                  icon: PrismIcons.widgets,
                  title: context.l10n.setupsCreate,
                  subtitle: context.l10n.setupsCreateBody,
                  onTap: _onSetupTap,
                ),
              PrismRow(
                icon: PrismIcons.photoLibrary,
                title: context.l10n.uploadKindPhoto,
                subtitle: context.l10n.uploadKindPhotoBody,
                onTap: () => _onWallpaperTap(WallKind.still),
              ),
              PrismRow(
                icon: PrismIcons.motionPhotosOn,
                title: context.l10n.uploadKindLive,
                subtitle: context.l10n.uploadKindLiveBody,
                onTap: () => _onWallpaperTap(WallKind.live),
              ),
              if (_visibleDraft case final draft?)
                PrismRow(
                  icon: PrismIcons.drafts,
                  title: context.l10n.wallpaperUploadResumeDraft,
                  subtitle: draft.metadata.title.isEmpty
                      ? context.l10n.wallpaperUploadContinueDraft
                      : draft.metadata.title,
                  onTap: _resumeLatestDraft,
                ),
              if (_visibleBatch case final batch when batch.isNotEmpty)
                PrismRow(
                  icon: PrismIcons.photoLibrary,
                  title: context.l10n.wallpaperUploadResumeBatch,
                  subtitle: context.l10n.wallpaperUploadBatchWaiting(batch.length),
                  onTap: _resumeBatch,
                ),
              PrismRow(
                icon: PrismIcons.autoAwesome,
                title: context.l10n.economyAiWallpaper,
                subtitle: context.l10n.wallpaperUploadAiSubtitle,
                onTap: _onAiTap,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PrismTag(label: context.l10n.wallpaperNew, tone: PrismTone.accent),
                    const SizedBox(width: PrismSpace.xxs),
                    Icon(PrismIcons.chevronRight, size: 20, color: chevron),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          UploadLimitsNote(remainingFree: isPremium ? null : _remainingFree, isExact: _serverUsed != null),
          Text(context.l10n.wallpaperUploadOriginalContentGuideline, style: caption),
        ],
      ),
    );
    final SessionBloc? sessionBloc = context.read<SessionBloc?>();
    if (sessionBloc == null) return content;
    return BlocListener<SessionBloc, SessionState>(
      bloc: sessionBloc,
      listenWhen: (previous, current) => _ownerForSession(previous) != _ownerForSession(current),
      listener: (_, state) {
        final String owner = _ownerForSession(state);
        _draftLookupGeneration++;
        setState(() {
          _latestDraftOwner = owner;
          _latestDraft = null;
          _batchDrafts = const <UploadDraft>[];
          _limits = null;
        });
        if (owner == _draftOwner) {
          _loadLatestDraft(ownerOverride: owner);
          _loadLimits();
        }
      },
      child: content,
    );
  }

  String _ownerForSession(SessionState state) => state.session.loggedIn && state.session.userId.trim().isNotEmpty
      ? state.session.userId
      : UploadDraftStore.guestOwner;
}
