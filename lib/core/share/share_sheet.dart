import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/share_service.dart';
import 'package:Prism/core/share/instagram_stories.dart';
import 'package:Prism/core/share/open_on_computer.dart';
import 'package:Prism/core/share/share_card.dart';
import 'package:Prism/core/share/share_card_renderer.dart';
import 'package:Prism/core/share/share_text.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/jam_icons_icons.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:share_plus/share_plus.dart';

/// Everything the sheet reaches outside Flutter. Tests swap these out.
class ShareSheetServices {
  const ShareSheetServices({
    this.render = renderShareCardFile,
    this.instagramAvailable = InstagramStories.available,
    this.shareToInstagram = InstagramStories.share,
    this.saveImage = _saveImage,
    this.shareFile = _shareFile,
    this.shareText = _shareText,
    this.copyText = _copyText,
    this.thumbnail = _thumbnail,
  });

  final ShareCardRender render;
  final Future<bool> Function() instagramAvailable;
  final Future<bool> Function(String imagePath) shareToInstagram;
  final Future<OperationResult> Function(File file) saveImage;
  final Future<ShareResult> Function({required String text, required File file, required BuildContext context})
  shareFile;
  final Future<ShareResult> Function({required String text, required BuildContext context}) shareText;
  final Future<void> Function(String text) copyText;

  /// The wall's own image, shown inside the card frame until the card is drawn. Null shows the wall colour.
  final ImageProvider? Function(String imageUrl) thumbnail;
}

ImageProvider? _thumbnail(String imageUrl) {
  if (imageUrl.isEmpty) return null;
  if (imageUrl.startsWith('http')) {
    final File? syncCached = PrismFullImageCache.getCachedFileSync(imageUrl);
    if (syncCached != null && syncCached.existsSync()) return FileImage(syncCached);
    return CachedNetworkImageProvider(
      imageUrl,
      cacheManager: isPrismWallpaperPreviewUrl(imageUrl) ? PrismFullImageCache.instance : PrismImageCache.instance,
    );
  }
  return FileImage(File(imageUrl));
}

Future<OperationResult> _saveImage(File file) =>
    PrismMediaHostApi().saveMedia(SaveMediaRequest(link: file.path, isLocalFile: true, kind: SaveMediaKind.wallpaper));

Future<ShareResult> _shareFile({required String text, required File file, required BuildContext context}) =>
    ShareService.shareFile(file: file, text: text, context: context);

Future<ShareResult> _shareText({required String text, required BuildContext context}) =>
    ShareService.shareText(text: text, context: context);

Future<void> _copyText(String text) => Clipboard.setData(ClipboardData(text: text));

typedef ShareSheetOpen = Future<void> Function(BuildContext context, ShareCardContent content, String sourceContext);

/// Opens the sheet at once with [draft] while [ready] still loads the final content (the short link). Null from
/// [ready] closes the sheet.
typedef PendingShareSheetOpen =
    Future<void> Function(
      BuildContext context,
      ShareCardContent draft,
      Future<ShareCardContent?> ready,
      String sourceContext,
    );

ShareCardContent _shareSafe(ShareCardContent content) => ShareCardContent(
  imageUrl: content.imageUrl,
  link: content.link,
  brandName: content.brandName,
  contextLine: shareSafeText(content.contextLine),
  creator: shareSafeText(content.creator),
  creatorLine: shareSafeText(content.creatorLine),
  palette: content.palette,
  duoReveal: content.duoReveal,
  contentId: content.contentId,
  foldedLabel: shareSafeText(content.foldedLabel),
  unfoldedLabel: shareSafeText(content.unfoldedLabel),
  cta: shareSafeText(content.cta),
  computerLink: content.computerLink,
  computerLinkReady: content.computerLinkReady,
);

/// The Prism share sheet: a carousel of card formats on top, one row of targets below.
///
/// With [ready], the sheet opens at once on [content] (formats and the wall colour) and makes no card until [ready]
/// gives the final content. A target tapped before then waits for it.
Future<void> showShareSheet(
  BuildContext context,
  ShareCardContent content,
  String sourceContext, {
  Future<ShareCardContent?>? ready,
  ShareSheetServices services = const ShareSheetServices(),
  VoidCallback? onShared,
  List<ShareCardFormat>? formats,
  ValueChanged<ShareTargetValue>? onTargetDone,
  String? ownerUserId,
  Stream<String>? ownerChanges,
}) {
  return showPrismSheet<void>(
    context,
    routeName: 'share_sheet',
    builder: (_) => ShareSheet(
      content: _shareSafe(content),
      ready: ready?.then((ShareCardContent? content) => content == null ? null : _shareSafe(content)),
      sourceContext: sourceContext,
      services: services,
      onShared: onShared,
      formats: formats,
      onTargetDone: onTargetDone,
      ownerUserId: ownerUserId,
      ownerChanges: ownerChanges,
    ),
  );
}

class ShareSheet extends StatefulWidget {
  const ShareSheet({
    required this.content,
    required this.sourceContext,
    this.ready,
    this.services = const ShareSheetServices(),
    this.onShared,
    this.formats,
    this.onTargetDone,
    this.ownerUserId,
    this.ownerChanges,
    super.key,
  });

  final ShareCardContent content;

  /// The final content, when [content] is a draft still waiting for its link. Null closes the sheet.
  final Future<ShareCardContent?>? ready;
  final String sourceContext;
  final ShareSheetServices services;
  final VoidCallback? onShared;

  /// The card formats to offer. Defaults to every wallpaper format.
  final List<ShareCardFormat>? formats;

  /// Called with the target after a share action succeeds.
  final ValueChanged<ShareTargetValue>? onTargetDone;

  /// Binds a private share to the account that owns the content. Public shares leave this unset.
  final String? ownerUserId;

  /// Business-level identity changes for a private share.
  final Stream<String>? ownerChanges;

  @override
  State<ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheet> {
  final PageController _pages = PageController(viewportFraction: 0.62);
  final Map<ShareCardFormat, Future<File>> _renders = <ShareCardFormat, Future<File>>{};
  final Set<ShareCardFormat> _failedRenders = <ShareCardFormat>{};
  late ShareCardContent _content = widget.content;
  late bool _ready = widget.ready == null;
  late final Future<bool> _whenReady = widget.ready == null
      ? Future<bool>.value(true)
      : widget.ready!.then(
          _arrive,
          onError: (Object error, StackTrace stackTrace) {
            logger.w('Share content failed to load', error: error, stackTrace: stackTrace);
            return _arrive(null);
          },
        );
  late ShareCardFormat _format = _formats.first;
  List<ShareCardFormat> get _formats =>
      widget.formats ??
      <ShareCardFormat>[
        if (_content.duoReveal) ShareCardFormat.duoReveal,
        ShareCardFormat.story,
        ShareCardFormat.post,
        ShareCardFormat.clean,
      ];
  bool _instagram = false;
  ShareTargetValue? _busy;
  String? _actionUserId;
  StreamSubscription<String>? _ownerSessionSubscription;
  bool _ownerInvalidated = false;
  Uri? _resolvedComputerLink;
  Future<Uri?>? _watchedComputerLink;
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  bool _openedTracked = false;

  /// The user can change the format before the opening event goes out.
  late final ShareFormatValue _openedFormat;
  bool _acted = false;

  /// Held when the sheet closes during an action, and sent only if that action fails.
  ShareSheetDismissedEvent? _pendingDismissal;
  File? _cachedThumbnailFile;
  bool _resolvingCachedThumbnail = false;
  int _thumbnailLookupGeneration = 0;

  bool get _ownerSessionValid =>
      !_ownerInvalidated &&
      (widget.ownerUserId == null || (app_state.prismUser.loggedIn && app_state.prismUser.id == widget.ownerUserId));
  bool get _actionSessionValid =>
      mounted &&
      _ownerSessionValid &&
      app_state.prismUser.id == _actionUserId &&
      (widget.ownerUserId == null || _actionUserId == widget.ownerUserId);

  @override
  void initState() {
    super.initState();
    _openedFormat = _format.analytics;
    _dwell
      ..attach()
      ..start();
    final String? ownerUserId = widget.ownerUserId;
    if (ownerUserId != null) {
      _ownerInvalidated = !app_state.prismUser.loggedIn || app_state.prismUser.id != ownerUserId;
      _ownerSessionSubscription = widget.ownerChanges?.listen((uid) {
        if (uid == ownerUserId) return;
        _invalidateOwnerSession();
      });
    }
    unawaited(_checkInstagram());
    unawaited(_whenReady);
    _watchComputerLink(_content.computerLinkReady);
    _resolveCachedThumbnail(_content.imageUrl);
  }

  void _resolveCachedThumbnail(String imageUrl) {
    final int generation = ++_thumbnailLookupGeneration;
    _cachedThumbnailFile = null;
    _resolvingCachedThumbnail = false;
    if (!identical(widget.services.thumbnail, _thumbnail) || !imageUrl.startsWith('http')) return;
    final File? syncCached = PrismFullImageCache.getCachedFileSync(imageUrl);
    if (syncCached != null && syncCached.existsSync()) {
      _cachedThumbnailFile = syncCached;
      return;
    }
    final BaseCacheManager cache = isPrismWallpaperPreviewUrl(imageUrl)
        ? PrismFullImageCache.instance
        : PrismImageCache.instance;
    final Future<FileInfo?> lookup;
    try {
      lookup = cache.getFileFromCache(imageUrl);
    } catch (_) {
      return;
    }
    _resolvingCachedThumbnail = true;
    unawaited(
      lookup.then<File?>((FileInfo? info) => info?.file).catchError((Object _) => null).then((File? file) {
        if (!mounted || generation != _thumbnailLookupGeneration) return;
        final File? existing = file != null && file.existsSync() ? file : null;
        setState(() {
          _cachedThumbnailFile = existing;
          _resolvingCachedThumbnail = false;
        });
      }),
    );
  }

  void _watchComputerLink(Future<Uri?>? future) {
    if (future == null || identical(future, _watchedComputerLink)) return;
    _watchedComputerLink = future;
    unawaited(
      future.then<void>((Uri? uri) {
        if (!mounted || !identical(_watchedComputerLink, future) || uri == null || uri == _resolvedComputerLink) {
          return;
        }
        setState(() => _resolvedComputerLink = uri);
      }, onError: (Object _, StackTrace _) {}),
    );
  }

  bool _arrive(ShareCardContent? content) {
    if (!mounted) return false;
    if (content == null) {
      Navigator.of(context).maybePop();
      return false;
    }
    setState(() {
      _content = content;
      _ready = true;
    });
    _resolveCachedThumbnail(content.imageUrl);
    _watchComputerLink(content.computerLinkReady);
    return true;
  }

  Future<void> _checkInstagram() async {
    bool available = false;
    try {
      available = await widget.services.instagramAvailable();
    } catch (error, stackTrace) {
      logger.w('Instagram availability check failed', error: error, stackTrace: stackTrace);
    }
    if (!mounted) return;
    if (available) setState(() => _instagram = true);
    _trackSheetOpened();
  }

  void _trackSheetOpened() {
    if (_openedTracked) return;
    _openedTracked = true;
    unawaited(
      analytics.track(
        ShareSheetOpenedEvent(
          sourceContext: widget.sourceContext,
          format: _openedFormat,
          hasInstagram: _instagram,
          hasComputerLink: (_content.computerLink ?? _resolvedComputerLink) != null,
        ),
      ),
    );
  }

  @override
  void dispose() {
    // The Instagram check can still be pending. A dismissal always follows an opening.
    _trackSheetOpened();
    if (!_acted) {
      final ShareSheetDismissedEvent dismissed = ShareSheetDismissedEvent(
        sourceContext: widget.sourceContext,
        format: _format.analytics,
        durationMs: _dwell.finish(),
      );
      // An action that still runs can succeed, and then the visit was not a dismissal.
      if (_busy == null) {
        unawaited(analytics.track(dismissed));
      } else {
        _pendingDismissal = dismissed;
      }
    }
    _dwell.dispose();
    unawaited(_ownerSessionSubscription?.cancel());
    _pages.dispose();
    if (_busy == null) _deleteRenders();
    super.dispose();
  }

  void _invalidateOwnerSession() {
    if (_ownerInvalidated) return;
    _ownerInvalidated = true;
    if (_busy == null) {
      _deleteRenders();
      _renders.clear();
    }
    if (mounted) {
      setState(() {
        _failedRenders.clear();
      });
    }
  }

  void _deleteRenders() {
    for (final Future<File> render in _renders.values) {
      unawaited(
        render.then((File file) => file.delete()).then<void>((_) {}, onError: (Object error, StackTrace stackTrace) {}),
      );
    }
  }

  /// Keeps successful renders, but lets an explicit target action retry a failed preview.
  Future<File> _render(ShareCardFormat format, {bool retry = false}) {
    if (!_ownerSessionValid) return Future<File>.error(StateError('share owner session changed'));
    if (retry && _failedRenders.remove(format)) _renders.remove(format);
    return _renders.putIfAbsent(
      format,
      () => widget.services
          .render(format, _content)
          .then((file) {
            if (format == ShareCardFormat.duoReveal) {
              analytics.track(DuoShareCardMadeEvent(contentId: _content.contentId));
            }
            return file;
          })
          .onError((Object error, StackTrace stackTrace) {
            _failedRenders.add(format);
            unawaited(
              analytics.track(
                ShareCardRenderFailedEvent(
                  sourceContext: widget.sourceContext,
                  format: format.analytics,
                  errorType: analyticsErrorCode(error),
                ),
              ),
            );
            Error.throwWithStackTrace(error, stackTrace);
          }),
    );
  }

  String get _text => context.l10n.coreShareCardClipboard(_content.link);

  void _track(ShareTargetValue target, EventResultValue result, {ShareFormatValue? format}) {
    analytics.track(
      InviteShareResultEvent(
        channel: target == ShareTargetValue.copyLink ? ShareChannelValue.link : ShareChannelValue.shareSheet,
        result: result,
        reason: switch (result) {
          EventResultValue.failure => AnalyticsReasonValue.error,
          EventResultValue.cancelled => AnalyticsReasonValue.userCancelled,
          _ => null,
        },
        sourceContext: widget.sourceContext,
        format: format,
        target: target,
      ),
    );
  }

  Future<void> _run(ShareTargetValue target, Future<bool> Function() action) async {
    if (!_ownerSessionValid) return;
    // Sharing works without an account. Saving the image needs one, like every other save.
    if (target == ShareTargetValue.saveImage &&
        !await requireSignedInAction(context, triggerSource: 'share_sheet.${widget.sourceContext}')) {
      return;
    }
    if (!mounted || !_ownerSessionValid) return;
    if (_busy != null) return;
    _actionUserId = app_state.prismUser.id;
    PrismHaptics.tap();
    setState(() => _busy = target);
    bool done = false;
    try {
      done = await _whenReady && mounted && await action();
    } finally {
      final ShareSheetDismissedEvent? dismissed = _pendingDismissal;
      if (dismissed != null && !done) unawaited(analytics.track(dismissed));
      _actionUserId = null;
      if (mounted) {
        setState(() => _busy = null);
        if (_ownerInvalidated) {
          _deleteRenders();
          _renders.clear();
        }
      } else {
        _deleteRenders();
      }
    }
    if (done) _acted = true;
    if (done && _ownerSessionValid) widget.onTargetDone?.call(target);
    if (done && mounted) Navigator.of(context).maybePop();
  }

  Future<bool> _copyLink() async {
    if (!mounted || !_actionSessionValid) return false;
    final AppLocalizations l10n = context.l10n;
    try {
      await widget.services.copyText(_content.link);
      _track(ShareTargetValue.copyLink, EventResultValue.success, format: ShareFormatValue.text);
      if (mounted) toasts.success(l10n.coreShareLinkCopied);
      return true;
    } catch (error, stackTrace) {
      logger.w('Share link copy failed', error: error, stackTrace: stackTrace);
      _track(ShareTargetValue.copyLink, EventResultValue.failure, format: ShareFormatValue.text);
      if (mounted) toasts.error(l10n.coreWallpaperLinkCopyFailed);
      return false;
    }
  }

  Future<bool> _saveImage() async {
    final ShareCardFormat format = _format;
    final AppLocalizations l10n = context.l10n;
    try {
      final File file = await _render(format, retry: true);
      if (!_actionSessionValid) return false;
      final OperationResult result = await widget.services.saveImage(file);
      if (result.success) {
        _track(ShareTargetValue.saveImage, EventResultValue.success, format: format.analytics);
        if (mounted) toasts.success(l10n.coreShareImageSaved);
        return true;
      }
      _track(ShareTargetValue.saveImage, EventResultValue.failure, format: format.analytics);
      if (!mounted) return false;
      if (isPhotosPermissionDenied(result.errorCode)) {
        showPhotosPermissionDenied(context);
      } else {
        toasts.error(l10n.coreShareImageFailed);
      }
    } catch (error, stackTrace) {
      logger.w('Share card save failed', error: error, stackTrace: stackTrace);
      _track(ShareTargetValue.saveImage, EventResultValue.failure, format: format.analytics);
      if (mounted) toasts.error(l10n.coreShareImageFailed);
    }
    return false;
  }

  Future<bool> _shareInstagram() async {
    final ShareCardFormat format = _format;
    final AppLocalizations l10n = context.l10n;
    bool opened = false;
    try {
      final File file = await _render(format, retry: true);
      if (!_actionSessionValid) return false;
      opened = await widget.services.shareToInstagram(file.path);
    } catch (error, stackTrace) {
      logger.w('Instagram story share failed', error: error, stackTrace: stackTrace);
    }
    _track(
      ShareTargetValue.instagramStories,
      opened ? EventResultValue.success : EventResultValue.failure,
      format: format.analytics,
    );
    if (!opened && mounted) toasts.error(l10n.coreShareInstagramFailed);
    return opened;
  }

  /// The system sheet with the selected card, or with the text link when the card cannot be made.
  Future<bool> _more() async {
    final ShareCardFormat format = _format;
    final String text = _text;
    File? file;
    try {
      file = await _render(format, retry: true);
    } catch (error, stackTrace) {
      logger.w('Share card failed; sharing text', error: error, stackTrace: stackTrace);
    }
    if (!mounted || !_actionSessionValid) return false;
    try {
      ShareResult sent;
      if (file == null) {
        sent = await widget.services.shareText(text: text, context: context);
      } else {
        try {
          sent = await widget.services.shareFile(text: text, file: file, context: context);
        } catch (error, stackTrace) {
          logger.w('Share card send failed; sharing text', error: error, stackTrace: stackTrace);
          if (!mounted) rethrow;
          if (!_actionSessionValid) return false;
          file = null;
          sent = await widget.services.shareText(text: text, context: context);
        }
      }
      final bool dismissed = sent.status == ShareResultStatus.dismissed;
      if (sent.status == ShareResultStatus.success) widget.onShared?.call();
      _track(
        ShareTargetValue.more,
        dismissed ? EventResultValue.cancelled : EventResultValue.success,
        format: file == null ? ShareFormatValue.text : format.analytics,
      );
      return !dismissed;
    } catch (error, stackTrace) {
      logger.w('System share failed', error: error, stackTrace: stackTrace);
      _track(
        ShareTargetValue.more,
        EventResultValue.failure,
        format: file == null ? ShareFormatValue.text : format.analytics,
      );
      if (mounted) toasts.error(context.l10n.coreWallpaperShareRetryFailed);
      return false;
    }
  }

  String _formatLabel(AppLocalizations l10n, ShareCardFormat format) => switch (format) {
    ShareCardFormat.story => l10n.coreShareFormatStory,
    ShareCardFormat.post => l10n.coreShareFormatPost,
    ShareCardFormat.clean => l10n.coreShareFormatClean,
    ShareCardFormat.duoReveal => l10n.duoTitle,
  };

  @override
  Widget build(BuildContext context) {
    if (widget.ownerUserId != null && !_ownerSessionValid) return const SizedBox.shrink();
    final AppLocalizations l10n = context.l10n;
    final Uri? computerLink = _content.computerLink ?? _resolvedComputerLink;
    final double height = (MediaQuery.sizeOf(context).height * 0.46).clamp(240.0, 440.0);
    final ImageProvider? thumbnail = _cachedThumbnailFile != null
        ? FileImage(_cachedThumbnailFile!)
        : _resolvingCachedThumbnail
        ? null
        : widget.services.thumbnail(_content.imageUrl);
    return PrismSheetBody(
      title: l10n.coreShare,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: height,
            child: PageView.builder(
              key: const ValueKey<String>('share-formats'),
              controller: _pages,
              itemCount: _formats.length,
              onPageChanged: (int index) {
                final ShareCardFormat previous = _format;
                final ShareCardFormat next = _formats[index];
                PrismHaptics.selection();
                setState(() => _format = next);
                if (next != previous) {
                  unawaited(
                    analytics.track(
                      ShareFormatChangedEvent(
                        sourceContext: widget.sourceContext,
                        fromFormat: previous.analytics,
                        toFormat: next.analytics,
                      ),
                    ),
                  );
                }
              },
              itemBuilder: (BuildContext context, int index) {
                final ShareCardFormat format = _formats[index];
                final bool selected = format == _format;
                return _FormatPreview(
                  key: ValueKey<ShareCardFormat>(format),
                  format: format,
                  label: _formatLabel(l10n, format),
                  selected: selected,
                  content: _content,
                  placeholder: _content.palette.firstOrNull,
                  thumbnail: thumbnail,
                  showCard: _ready && _ownerSessionValid,
                  onTap: selected
                      ? null
                      : () => _pages.animateOrJumpToPage(
                          index,
                          duration: context.motion(PrismDurations.base),
                          curve: PrismCurves.move,
                        ),
                );
              },
            ),
          ),
          const SizedBox(height: PrismSpace.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xs),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (_instagram)
                  _ShareTarget(
                    key: const ValueKey<ShareTargetValue>(ShareTargetValue.instagramStories),
                    icon: JamIcons.instagram,
                    label: l10n.coreShareTargetInstagram,
                    busy: _busy == ShareTargetValue.instagramStories,
                    onTap: () => _run(ShareTargetValue.instagramStories, _shareInstagram),
                  ),
                _ShareTarget(
                  key: const ValueKey<ShareTargetValue>(ShareTargetValue.copyLink),
                  icon: Icons.link_rounded,
                  label: l10n.coreShareTargetCopyLink,
                  busy: _busy == ShareTargetValue.copyLink,
                  onTap: () => _run(ShareTargetValue.copyLink, _copyLink),
                ),
                if (computerLink != null)
                  _ShareTarget(
                    key: const ValueKey<ShareTargetValue>(ShareTargetValue.openOnComputer),
                    icon: Icons.computer_rounded,
                    label: l10n.coreShareOpenOnComputer,
                    busy: false,
                    onTap: () {
                      _acted = true;
                      showOpenOnComputerSheet(
                        context,
                        link: computerLink,
                        sourceContext: widget.sourceContext,
                        copyText: widget.services.copyText,
                      );
                    },
                  ),
                _ShareTarget(
                  key: const ValueKey<ShareTargetValue>(ShareTargetValue.saveImage),
                  icon: Icons.download_rounded,
                  label: l10n.coreShareTargetSaveImage,
                  busy: _busy == ShareTargetValue.saveImage,
                  onTap: () => _run(ShareTargetValue.saveImage, _saveImage),
                ),
                _ShareTarget(
                  key: const ValueKey<ShareTargetValue>(ShareTargetValue.more),
                  icon: Icons.more_horiz_rounded,
                  label: l10n.coreShareTargetMore,
                  busy: _busy == ShareTargetValue.more,
                  onTap: () => _run(ShareTargetValue.more, _more),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpace.md),
        ],
      ),
    );
  }
}

class _FormatPreview extends StatelessWidget {
  const _FormatPreview({
    required this.format,
    required this.label,
    required this.selected,
    required this.content,
    required this.placeholder,
    required this.thumbnail,
    required this.showCard,
    required this.onTap,
    super.key,
  });

  final ShareCardFormat format;
  final String label;
  final bool selected;
  final ShareCardContent content;

  /// The wall's main colour, shown under the card and while pending. Null shows a loading skeleton.
  final Color? placeholder;

  /// The wall's own image, reused directly in the live widget preview without offscreen PNG encoding.
  final ImageProvider? thumbnail;
  final bool showCard;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Duration duration = context.motion(PrismDurations.fast);
    final Widget wallpaperLayer = thumbnail != null
        ? Image(
            key: ValueKey<String>('share-preview-thumb-${format.name}'),
            image: thumbnail!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.expand(),
            frameBuilder: (BuildContext context, Widget child, int? frame, bool sync) => sync
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: context.motion(PrismDurations.fast),
                    curve: PrismCurves.enter,
                    child: child,
                  ),
          )
        : const SizedBox.expand();
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          scale: selected ? 1 : 0.9,
          duration: duration,
          curve: PrismCurves.enter,
          child: AnimatedOpacity(
            opacity: selected ? 1 : 0.6,
            duration: duration,
            curve: PrismCurves.enter,
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: format.size.aspectRatio,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(PrismRadius.md),
                        child: ColoredBox(
                          key: ValueKey<String>('share-preview-placeholder-${format.name}'),
                          color: placeholder ?? cs.surfaceContainerHigh,
                          child: showCard
                              ? FittedBox(
                                  key: ValueKey<String>('share-preview-${format.name}'),
                                  fit: BoxFit.cover,
                                  child: ShareCard.preview(
                                    wallpaper: wallpaperLayer,
                                    logo: Image.asset(
                                      ShareCardStyle.logoAsset,
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.high,
                                      excludeFromSemantics: true,
                                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                    ),
                                    content: content,
                                    format: format,
                                  ),
                                )
                              : thumbnail != null
                              ? wallpaperLayer
                              : placeholder != null
                              ? const SizedBox.expand()
                              : const PrismSkeleton(
                                  child: PrismBone(width: double.infinity, height: double.infinity, radius: 0),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: PrismSpace.xs),
                Text(
                  label,
                  style: PrismTextStyles.rowTitle(
                    context,
                  ).copyWith(color: selected ? cs.onSurface : cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareTarget extends StatelessWidget {
  const _ShareTarget({required this.icon, required this.label, required this.busy, required this.onTap, super.key});

  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: PressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              children: <Widget>[
                SizedBox.square(
                  dimension: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                    child: Center(child: busy ? const PrismLoader(size: 22) : Icon(icon, color: cs.onSurface)),
                  ),
                ),
                const SizedBox(height: PrismSpace.xs),
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final TextStyle style = PrismTextStyles.caption(context).copyWith(color: cs.onSurface);
                    return Text(
                      label,
                      textAlign: TextAlign.center,
                      style: style,
                      textScaler: _wordsFit(context, style, constraints.maxWidth),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The text scale, lowered only as far as needed so that no word of the label breaks across lines.
  TextScaler _wordsFit(BuildContext context, TextStyle ownStyle, double maxWidth) {
    TextStyle style = DefaultTextStyle.of(context).style.merge(ownStyle);
    if (MediaQuery.boldTextOf(context)) style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    style = style.merge(
      TextStyle(
        letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
        wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
      ),
    );
    final TextDirection direction = Directionality.of(context);
    TextScaler scaler = MediaQuery.textScalerOf(context);
    if (!maxWidth.isFinite) return scaler;
    final double fontSize = style.fontSize ?? 14;
    // Letter spacing does not scale with the text, so measure again after each step.
    for (int step = 0; step < 4; step++) {
      final double widest = _widestWord(style, scaler, direction);
      if (widest <= maxWidth) break;
      scaler = TextScaler.linear(scaler.scale(fontSize) / fontSize * maxWidth / widest * 0.98);
    }
    return scaler;
  }

  double _widestWord(TextStyle style, TextScaler scaler, TextDirection direction) {
    double widest = 0;
    for (final String word in label.split(RegExp(r'\s+'))) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return widest;
  }
}
