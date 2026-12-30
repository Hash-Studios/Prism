import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/platform/share_service.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/wall_desktop.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/crop_spec.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart';
import 'package:Prism/features/watch_set/data/depth_subject_box.dart';
import 'package:Prism/features/watch_set/data/watch_image_renderer.dart';
import 'package:Prism/features/watch_set/data/watch_type_store.dart';
import 'package:Prism/features/watch_set/domain/entities/matching_set.dart';
import 'package:Prism/features/watch_set/domain/entities/watch_format.dart';
import 'package:Prism/features/watch_set/domain/smart_watch_crop.dart';
import 'package:Prism/features/watch_set/views/watch_crop_page.dart';
import 'package:Prism/features/watch_set/views/watch_guide.dart';
import 'package:Prism/features/watch_set/views/widgets/watch_previews.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The wall a watch set is made from, as the sheet needs it.
@immutable
class WatchSetWall {
  const WatchSetWall({
    required this.id,
    required this.source,
    required this.link,
    required this.previewUrl,
    required this.isPremium,
    this.owned = false,
    this.pixelSize,
    this.desktop,
    this.depthMapUrl,
    this.title,
    this.creatorName,
  });

  final String id;
  final WallpaperSource source;

  /// The download link. For a protected Prism wall the gate swaps it for the granted original.
  final String link;

  /// A picture the user may already see: the display copy or the thumbnail. The crop is made on it.
  final String previewUrl;
  final bool isPremium;

  /// The user bought this creator wall or made it. The save is free.
  final bool owned;
  final Size? pixelSize;
  final WallDesktopVariant? desktop;

  /// The Spatial Scenes depth map, when the wall has one. It gives the subject box of the smart crop.
  final String? depthMapUrl;
  final String? title;
  final String? creatorName;
}

/// Max side the preview decodes at. The crop is scaled to the full file on save.
const int _previewDecodeSide = 1600;

Future<void> showWatchSetSheet(BuildContext context, WatchSetWall wall) => showPrismSheet<void>(
  context,
  routeName: 'watch_set_sheet',
  builder: (_) => WatchSetSheet(wall: wall),
);

enum _Step { pick, set, guide }

class WatchSetSheet extends StatefulWidget {
  const WatchSetSheet({super.key, required this.wall});

  final WatchSetWall wall;

  @override
  State<WatchSetSheet> createState() => _WatchSetSheetState();
}

class _WatchSetSheetState extends State<WatchSetSheet> {
  final LifecycleDwellSession _dwell = LifecycleDwellSession();

  /// The dwell at close. A save can finish after the sheet is gone.
  int? _closedDwellMs;
  late _Step _step;
  WatchFormat? _format;
  ui.Image? _image;
  bool _imageFailed = false;
  bool _saving = false;
  bool _saved = false;
  bool _cropAdjusted = false;
  PixelRect? _subject;
  bool _subjectLoaded = false;
  MatchingSet? _set;
  CropSpec? _smart;
  String? _shareCopy;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _loadGeneration = 0;

  static WatchSetStepValue _stepValue(_Step step) => switch (step) {
    _Step.pick => WatchSetStepValue.pick,
    _Step.set => WatchSetStepValue.set,
    _Step.guide => WatchSetStepValue.guide,
  };

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _dwell.start();
    _format = rememberedWatchFormat();
    _step = _format == null ? _Step.pick : _Step.set;
    unawaited(
      analytics.track(
        WatchSetOpenedEvent(
          itemId: widget.wall.id,
          initialStep: _stepValue(_step),
          hasDesktop: widget.wall.desktop != null,
          hasDepthMap: widget.wall.depthMapUrl != null,
          isPremium: widget.wall.isPremium,
        ),
      ),
    );
    _loadImage();
  }

  @override
  void dispose() {
    final int durationMs = _closedDwellMs = _dwell.finish();
    _dwell.dispose();
    if (!_saved) {
      unawaited(
        analytics.track(
          WatchSetDismissedEvent(itemId: widget.wall.id, step: _stepValue(_step), durationMs: durationMs, saved: false),
        ),
      );
    }
    _stopListening();
    _image?.dispose();
    final String? copy = _shareCopy;
    if (copy != null) unawaited(deleteWatchImage(copy));
    super.dispose();
  }

  ImageProvider _providerFor(File? cachedFile) {
    final String url = widget.wall.previewUrl;
    final ImageProvider base = cachedFile != null
        ? FileImage(cachedFile)
        : isValidNetworkUrl(url)
        ? CachedNetworkImageProvider(
            url,
            cacheManager: isPrismWallpaperPreviewUrl(url) ? PrismFullImageCache.instance : PrismImageCache.instance,
          )
        : FileImage(File(url));
    return ResizeImage(base, width: _previewDecodeSide, height: _previewDecodeSide, policy: ResizeImagePolicy.fit);
  }

  void _stopListening() {
    final ImageStreamListener? listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _retry() {
    setState(() => _imageFailed = false);
    _loadImage();
  }

  void _loadImage() {
    _stopListening();
    final int generation = ++_loadGeneration;
    final String url = widget.wall.previewUrl;
    if (!isValidNetworkUrl(url)) {
      _resolveProvider(_providerFor(null));
      return;
    }
    final File? syncCached = PrismFullImageCache.getCachedFileSync(url);
    if (syncCached != null && syncCached.existsSync()) {
      _resolveProvider(_providerFor(syncCached));
      return;
    }
    final BaseCacheManager cache = isPrismWallpaperPreviewUrl(url)
        ? PrismFullImageCache.instance
        : PrismImageCache.instance;
    final Future<FileInfo?> lookup;
    try {
      lookup = cache.getFileFromCache(url);
    } catch (_) {
      _resolveProvider(_providerFor(null));
      return;
    }
    unawaited(
      lookup.then<File?>((FileInfo? info) => info?.file).catchError((Object _) => null).then((File? cached) {
        if (!mounted || generation != _loadGeneration) return;
        final File? existing = cached != null && cached.existsSync() ? cached : null;
        _resolveProvider(_providerFor(existing));
      }),
    );
  }

  void _resolveProvider(ImageProvider provider) {
    final ImageStream stream = provider.resolve(ImageConfiguration.empty);
    final ImageStreamListener listener = ImageStreamListener(
      (ImageInfo info, _) {
        _stopListening();
        if (!mounted) {
          info.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = info.image.clone();
        });
        info.dispose();
        unawaited(_loadSubject());
      },
      onError: (Object error, StackTrace? stackTrace) {
        _stopListening();
        logger.w('Watch set preview did not load', error: error, stackTrace: stackTrace);
        if (mounted) setState(() => _imageFailed = true);
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _loadSubject() async {
    final ui.Image? image = _image;
    final String? map = widget.wall.depthMapUrl;
    if (image == null) return;
    if (map != null && !_subjectLoaded) {
      _subject = await loadDepthSubjectBox(
        map,
        sourceWidth: image.width,
        sourceHeight: image.height,
        onComplete: ({required bool timedOut, required int durationMs, required bool found}) {
          unawaited(
            analytics.track(
              WatchDepthDetectionResultEvent(
                itemId: widget.wall.id,
                found: found,
                durationMs: durationMs,
                timedOut: timedOut,
              ),
            ),
          );
        },
      );
    }
    _subjectLoaded = true;
    if (mounted) setState(_resetCrop);
  }

  void _resetCrop() {
    final ui.Image? image = _image;
    final WatchFormat? format = _format;
    if (image == null || format == null || !_subjectLoaded) return;
    final CropSpec smart = smartWatchCrop(
      sourceWidth: image.width,
      sourceHeight: image.height,
      format: format,
      subject: _subject,
    );
    _smart = smart;
    _cropAdjusted = false;
    _set = MatchingSet(watch: format, watchCrop: smart, desktop: widget.wall.desktop);
  }

  void _pick(WatchFormat format) {
    final bool isFirstPick = _format == null;
    PrismHaptics.selection();
    unawaited(rememberWatchFormat(format));
    unawaited(analytics.track(WatchFormatChangedEvent(watchType: format, isFirstPick: isFirstPick)));
    setState(() {
      _format = format;
      _step = _Step.set;
      _resetCrop();
    });
  }

  Future<void> _adjust() async {
    final MatchingSet? set = _set;
    final ui.Image? image = _image;
    final CropSpec? smart = _smart;
    if (set == null || image == null || smart == null) return;
    final CropSpec? kept = await Navigator.of(context).push<CropSpec>(
      MaterialPageRoute<CropSpec>(
        settings: const RouteSettings(name: 'watch_crop_page'),
        builder: (_) => WatchCropPage(image: image, initial: set.watchCrop, smart: smart, format: set.watch),
      ),
    );
    if (kept == null || !mounted || _set?.watch != set.watch) return;
    _cropAdjusted = !kept.hasSameOutput(smart);
    if (_cropAdjusted) {
      analytics.track(WatchCropAdjustedEvent(watchType: set.watch));
    }
    setState(() => _set = set.copyWith(watchCrop: kept));
  }

  void _openGuide(WatchGuideSourceValue source) {
    final WatchFormat? format = _format;
    if (format == null) return;
    analytics.track(WatchGuideOpenedEvent(watchType: format, source: source));
    setState(() => _step = _Step.guide);
  }

  void _onSaved(
    MatchingSet set,
    AppLocalizations l10n, {
    required bool desktopSaved,
    required Map<String, String> files,
  }) {
    final String? watchFile = files[set.watchKey];
    if (watchFile == null) return;
    _saved = true;
    analytics.track(
      WatchSetSavedEvent(
        watchType: set.watch,
        withDesktop: desktopSaved,
        desktopRequested: set.withDesktop,
        desktopFailed: set.withDesktop && !desktopSaved,
        usedSmartDepthCrop: _subject != null,
        cropAdjusted: _cropAdjusted,
        durationMs: _closedDwellMs ?? _dwell.elapsedMs,
        itemId: widget.wall.id,
      ),
    );
    if (set.withDesktop && !desktopSaved) {
      toasts.error(l10n.watchSetDesktopNotSaved);
    } else {
      toasts.success(l10n.watchSetSaved);
    }
    if (!mounted) return;
    final String? previous = _shareCopy;
    _shareCopy = null;
    if (previous != null) unawaited(deleteWatchImage(previous));
    try {
      final String copy = '${File(watchFile).parent.path}/share_${DateTime.now().microsecondsSinceEpoch}.png';
      File(watchFile).copySync(copy);
      _shareCopy = copy;
    } catch (error, stackTrace) {
      logger.w('Could not keep the watch image to share', error: error, stackTrace: stackTrace);
    }
    _openGuide(WatchGuideSourceValue.afterSave);
  }

  Future<void> _share() async {
    final String? copy = _shareCopy;
    if (copy == null) return;
    bool ok = false;
    try {
      // Ask here: a refused sign-in and a dismissed share sheet give the same share result.
      if (await requireSignedInAction(context) && mounted) {
        await ShareService.shareFile(file: File(copy), text: '', context: context);
        ok = true;
      }
    } catch (error, stackTrace) {
      logger.w('Could not share the watch image', error: error, stackTrace: stackTrace);
    }
    final WatchFormat? format = _format;
    if (format != null) {
      unawaited(analytics.track(WatchGuideCtaTappedEvent(watchType: format, action: 'share', opened: ok)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final WatchFormat? format = _format;
    return switch (_step) {
      _Step.pick => _WatchPicker(selected: format, onPicked: _pick),
      _Step.guide when format != null => WatchGuide(
        format: format,
        onShare: _shareCopy == null || !hideSetWallpaperUi ? null : _share,
      ),
      _ => _buildSet(context),
    };
  }

  Widget _buildSet(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final WatchSetWall wall = widget.wall;
    final MatchingSet? set = _set;
    final WallDesktopVariant? desktop = wall.desktop;
    return PrismSheetBody(
      title: l10n.watchSetSheetTitle,
      message: desktop == null ? l10n.watchSetSheetMessage : l10n.watchSetSheetMessageDesktop,
      actions: <Widget>[
        if (set == null)
          PrismButton(
            label: l10n.watchSetSave,
            loading: !_imageFailed,
            expand: true,
            onPressed: _imageFailed ? _retry : null,
          )
        else ...<Widget>[
          DownloadButton(
            key: ValueKey<String>('watch-set-save-${set.watchKey}'),
            primary: true,
            expand: true,
            label: l10n.watchSetSave,
            link: wall.link,
            contentId: wall.id,
            wallpaperSource: wall.source,
            isPremiumContent: wall.isPremium,
            owned: wall.owned,
            wallpaperTitle: wall.title,
            creatorName: wall.creatorName,
            sourceContext: 'watch_set',
            set: DownloadSet(
              key: set.watchKey,
              desktop: desktop,
              onBusyChanged: (bool saving) {
                if (mounted) setState(() => _saving = saving);
              },
              prepare: (String phoneSource) async {
                final Stopwatch renderTimer = Stopwatch()..start();
                try {
                  final String outputPath = await renderWatchImage(
                    source: phoneSource,
                    crop: set.watchCrop,
                    format: set.watch,
                    wallpaperId: wall.id,
                    wallpaperSource: wall.source,
                  );
                  renderTimer.stop();
                  unawaited(
                    analytics.track(
                      WatchRenderResultEvent(
                        itemId: wall.id,
                        watchType: set.watch,
                        result: BinaryResultValue.success,
                        durationMs: renderTimer.elapsedMilliseconds,
                        timedOut: false,
                      ),
                    ),
                  );
                  return <String, String>{set.watchKey: outputPath};
                } on EditExportTimedOut {
                  renderTimer.stop();
                  unawaited(
                    analytics.track(
                      WatchRenderResultEvent(
                        itemId: wall.id,
                        watchType: set.watch,
                        result: BinaryResultValue.failure,
                        durationMs: renderTimer.elapsedMilliseconds,
                        timedOut: true,
                      ),
                    ),
                  );
                  rethrow;
                } catch (_) {
                  renderTimer.stop();
                  unawaited(
                    analytics.track(
                      WatchRenderResultEvent(
                        itemId: wall.id,
                        watchType: set.watch,
                        result: BinaryResultValue.failure,
                        durationMs: renderTimer.elapsedMilliseconds,
                        timedOut: false,
                      ),
                    ),
                  );
                  rethrow;
                }
              },
              onSaved: ({required bool desktopSaved, required Map<String, String> files}) =>
                  _onSaved(set, l10n, desktopSaved: desktopSaved, files: files),
            ),
          ),
          PrismButton(
            label: l10n.watchSetAdjustCrop,
            icon: Icons.crop_rounded,
            variant: PrismButtonVariant.tonal,
            expand: true,
            maxLines: 3,
            onPressed: _saving ? null : _adjust,
          ),
          PrismButton(
            label: l10n.watchSetHowTo,
            variant: PrismButtonVariant.ghost,
            expand: true,
            maxLines: 3,
            onPressed: _saving ? null : () => _openGuide(WatchGuideSourceValue.sheet),
          ),
        ],
      ],
      child: _imageFailed
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: PrismSpace.md),
              child: Text(l10n.watchSetPreviewFailed, style: PrismTextStyles.body(context)),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SetPreview(wall: wall, image: _image, set: set),
                if (_format case final WatchFormat format)
                  PrismGroup(
                    children: <Widget>[
                      PrismRow(
                        key: const ValueKey<String>('watch-set-change'),
                        icon: Icons.watch_rounded,
                        title: watchFormatLabel(l10n, format),
                        subtitle: l10n.watchSetChangeWatch,
                        onTap: _saving
                            ? null
                            : () {
                                PrismHaptics.tap();
                                setState(() => _step = _Step.pick);
                              },
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _SetPreview extends StatelessWidget {
  const _SetPreview({required this.wall, required this.image, required this.set});

  final WatchSetWall wall;
  final ui.Image? image;
  final MatchingSet? set;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final ui.Image? image = this.image;
    final MatchingSet? set = this.set;
    final WallDesktopVariant? desktop = wall.desktop;
    final Size? phonePixels = wall.pixelSize;
    final Widget placeholder = ColoredBox(color: scheme.surfaceContainer);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PrismSpace.md),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: PrismSpace.lg,
        runSpacing: PrismSpace.lg,
        children: <Widget>[
          SetItemTile(
            name: l10n.watchSetItemPhone,
            size: phonePixels == null
                ? l10n.watchSetItemFullSize
                : l10n.wallpaperCropSize(phonePixels.width.round(), phonePixels.height.round()),
            preview: DeviceFramePreview(
              width: 76,
              aspectRatio: 9 / 19.5,
              radius: 12,
              semanticLabel: l10n.watchSetPhonePreviewSemantic,
              child: image == null ? placeholder : RawImage(image: image, fit: BoxFit.cover),
            ),
          ),
          SetItemTile(
            name: l10n.watchSetItemWatch,
            size: set == null ? '' : l10n.wallpaperCropSize(set.watch.width, set.watch.height),
            preview: image == null || set == null
                ? const PrismBone(width: 96, height: 112, radius: PrismRadius.lg)
                : WatchFacePreview(
                    image: image,
                    crop: set.watchCrop,
                    format: set.watch,
                    width: 96,
                    semanticLabel: l10n.watchSetWatchPreviewSemantic(watchFormatLabel(l10n, set.watch)),
                  ),
          ),
          if (desktop != null)
            SetItemTile(
              name: l10n.watchSetItemDesktop,
              size: l10n.wallpaperCropSize(desktop.width, desktop.height),
              preview: DeviceFramePreview(
                width: 152,
                aspectRatio: 16 / 10,
                radius: 6,
                semanticLabel: l10n.watchSetDesktopPreviewSemantic,
                child: CachedNetworkImage(
                  imageUrl: desktop.thumbnailUrl,
                  cacheManager: PrismImageCache.instance,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => placeholder,
                  errorWidget: (_, _, _) => placeholder,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String watchFormatLabel(AppLocalizations l10n, WatchFormat format) => switch (format) {
  WatchFormat.apple40 => l10n.watchFormatApple40,
  WatchFormat.apple44 => l10n.watchFormatApple44,
  WatchFormat.apple41 => l10n.watchFormatApple41,
  WatchFormat.apple45 => l10n.watchFormatApple45,
  WatchFormat.apple42 => l10n.watchFormatApple42,
  WatchFormat.apple46 => l10n.watchFormatApple46,
  WatchFormat.appleUltra => l10n.watchFormatAppleUltra,
  WatchFormat.appleUltra3 => l10n.watchFormatAppleUltra3,
  WatchFormat.pixelWatch => l10n.watchFormatPixelWatch,
  WatchFormat.galaxySmall => l10n.watchFormatGalaxySmall,
  WatchFormat.galaxyLarge => l10n.watchFormatGalaxyLarge,
};

/// The watch list, with this phone's platform first.
class _WatchPicker extends StatelessWidget {
  const _WatchPicker({required this.selected, required this.onPicked});

  final WatchFormat? selected;
  final ValueChanged<WatchFormat> onPicked;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<WatchPlatform> order = hideSetWallpaperUi
        ? const <WatchPlatform>[WatchPlatform.appleWatch, WatchPlatform.wearOs]
        : const <WatchPlatform>[WatchPlatform.wearOs, WatchPlatform.appleWatch];
    return PrismSheetBody(
      title: l10n.watchSetPickerTitle,
      message: l10n.watchSetPickerMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final WatchPlatform platform in order) ...<Widget>[
            PrismSectionHeader(
              title: platform == WatchPlatform.appleWatch ? l10n.watchSetPlatformApple : l10n.watchSetPlatformWearOs,
              small: true,
            ),
            PrismGroup(
              children: <Widget>[
                for (final WatchFormat format in WatchFormat.values.where((f) => f.platform == platform))
                  Semantics(
                    selected: format == selected,
                    child: PrismRow(
                      key: ValueKey<String>('watch-format-${format.id}'),
                      title: watchFormatLabel(l10n, format),
                      subtitle: l10n.wallpaperCropSize(format.width, format.height),
                      icon: format.shape == WatchShape.round ? Icons.circle_outlined : Icons.watch_rounded,
                      trailing: format == selected ? Icon(Icons.check_rounded, color: scheme.primary) : null,
                      showChevron: false,
                      onTap: () => onPicked(format),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: PrismSpace.xs),
              child: Text(
                platform == WatchPlatform.appleWatch ? l10n.watchSetPickerHintApple : l10n.watchSetPickerHintWearOs,
                style: PrismTextStyles.body(context).copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
