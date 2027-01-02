import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/core/wallpaper/duo_reveal_geometry.dart';
import 'package:Prism/core/wallpaper/duo_reveal_spec.g.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_glass.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/home_fit/views/home_fit_views.dart';
import 'package:Prism/features/lock_screen_composer/biz/bloc/lock_screen_composer_bloc.j.dart';
import 'package:Prism/features/lock_screen_composer/data/composer_buffers.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/lock_screen_composer/domain/composed_save.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/features/lock_screen_composer/views/lock_screen_composer_pill.dart';
import 'package:Prism/features/lock_screen_composer/views/lock_screen_composer_tray.dart';
import 'package:Prism/features/readability/data/readability_render.dart';
import 'package:Prism/features/readability/data/readability_tips.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/readability/views/readability_views.dart';
import 'package:Prism/features/wallpaper_detail/biz/top_third_text_color.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_scheme.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_edit_pipeline.dart'
    show exportSize, maxExportLongSide;
import 'package:Prism/features/wallpaper_detail/views/widgets/duo_reveal_view.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/spatial_tilt_view.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/placement_geometry.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:intl/intl.dart';

export 'package:Prism/core/platform/wallpaper_service.dart' show WallpaperTarget;

enum ClockPreviewMode { lock, home }

/// Width of the decode used to pick the clock text colour.
const int _sampleWidth = 32;

/// What the Set screen shows and offers. [SetWallpaperFlow] builds it.
class SetScreenRequest {
  const SetScreenRequest({
    required this.url,
    this.thumbnailUrl,
    this.wallpaperId,
    this.wallpaperSource,
    this.depthTier,
    this.spatial,
    this.tint,
    this.notes = const <String>[],
    this.onAdjust,
    this.onApplyFixes,
    this.duoReveal = false,
    this.allowDuo = false,
  });

  /// The wall to set. A Prism wall previews its display derivative, because its original may need the user's consent.
  final String url;
  final String? thumbnailUrl;
  final String? wallpaperId;
  final WallpaperSource? wallpaperSource;
  final WallDepthTier? depthTier;
  final WallSpatial? spatial;
  final bool duoReveal;
  final bool allowDuo;

  /// A colour variation the flow applies after consent. The preview shows it now.
  final Color? tint;

  /// Short warnings about this wall, for example low resolution.
  final List<String> notes;

  /// Opens the position studio. Null hides Adjust and More.
  final Future<StudioResult?> Function(BuildContext context)? onAdjust;

  /// Renders the wall as [WallpaperPlacement] says, readability fixes included, for Set to use. Null hides the
  /// readability tips. It returns null when the user cancels, for example at the consent step.
  final Future<PlacedWallpaper?> Function(BuildContext context, WallpaperPlacement placement)? onApplyFixes;
}

/// What the Set screen shows for [request]: a file on the device as is, a Prism wall's display derivative (never its
/// original), and otherwise the wall's own URL, or its thumbnail when there is none.
WallpaperDisplaySource setScreenDisplaySource(SetScreenRequest request) {
  final String thumbnail = request.thumbnailUrl?.trim() ?? '';
  final String url = request.url.trim();
  final bool local = url.startsWith('/') || url.startsWith('file:');
  final bool localThumbnail = thumbnail.startsWith('/') || thumbnail.startsWith('file:');
  final String id = request.wallpaperId ?? '';
  final WallpaperSource? source = request.wallpaperSource;
  if (local && (source == null || source == WallpaperSource.downloaded)) {
    return WallpaperDisplaySource(thumbnail: '', full: url);
  }
  if (url.isEmpty && localThumbnail && source == WallpaperSource.downloaded) {
    return WallpaperDisplaySource(thumbnail: '', full: thumbnail);
  }
  if (source == WallpaperSource.prism) {
    return WallpaperDisplaySource.forWall(id: id, source: WallpaperSource.prism, thumbnail: thumbnail, fullUrl: url);
  }
  final String full = isValidNetworkUrl(url) ? url : '';
  final String safeThumbnail = isValidNetworkUrl(thumbnail) ? thumbnail : '';
  return WallpaperDisplaySource(thumbnail: safeThumbnail, full: full);
}

/// Opens the Set screen over the current page. Returns what the user picked, or null when they closed it.
Future<SetWallpaperChoice?> showSetScreen(BuildContext context, SetScreenRequest request) {
  final WallpaperDisplaySource display = setScreenDisplaySource(request);
  final String link = display.bestLink;
  final SetScreenRequest safeRequest = SetScreenRequest(
    url: link,
    thumbnailUrl: display.thumbnail,
    wallpaperId: request.wallpaperId,
    wallpaperSource: request.wallpaperSource,
    depthTier: request.depthTier,
    spatial: request.spatial,
    tint: request.tint,
    notes: request.notes,
    onAdjust: request.onAdjust,
    onApplyFixes: request.onApplyFixes,
    duoReveal: request.duoReveal,
    allowDuo: request.allowDuo,
  );
  return Navigator.of(context, rootNavigator: true).push<SetWallpaperChoice>(
    _previewRoute<SetWallpaperChoice>(
      context,
      ClockOverlay(
        link: link,
        file: link.startsWith('/') || link.startsWith('file:'),
        wallpaperId: request.wallpaperId,
        wallpaperSource: request.wallpaperSource,
        thumbnailUrl: display.thumbnail,
        tint: request.tint,
        request: safeRequest,
        depthTier: request.depthTier,
        spatial: request.spatial,
        duoReveal: request.duoReveal,
        allowDuo: request.allowDuo,
      ),
    ),
  );
}

/// The Set screen: the wall full-bleed on a mock lock screen or home screen, where to set it, and one Set button.
///
/// With a [request] the screen belongs to [SetWallpaperFlow]: Set pops a [SetWallpaperChoice]. Without one it is a
/// preview, and a local [file] can still be set from here. On iOS, where apps cannot set a wallpaper, [saveAction]
/// builds Save to Photos instead.
/// The clock text is black or white, whichever reads on the top third. A tap hides the controls, so the whole mock
/// shows.
@RoutePage(name: 'ClockPreviewRoute')
class ClockOverlay extends StatefulWidget {
  const ClockOverlay({
    super.key,
    required this.link,
    required this.file,
    this.wallpaperId,
    this.wallpaperSource,
    this.thumbnailUrl,
    this.tint,
    this.saveAction,
    this.request,
    this.spatialMapUrl,
    this.depthTier,
    this.spatial,
    this.livePhotoAction,
    this.duoReveal = false,
    this.allowDuo = false,
    this.paywallSource,
  });

  final String link;
  final bool file;
  final String? wallpaperId;
  final WallpaperSource? wallpaperSource;

  /// Shown while the full image loads.
  final String? thumbnailUrl;

  /// The colour variation the user picked. When set, the image is shown with this hue.
  final Color? tint;

  /// iOS only: builds Save to Photos with [label]. It saves the wall with the readability fixes and the composer
  /// edits the user applied.
  final PreviewSaveAction? saveAction;

  /// Makes this the flow's Set screen.
  final SetScreenRequest? request;

  /// The wall's depth map. When set, a 3D toggle shows the wall with a tilt parallax.
  final String? spatialMapUrl;

  /// Optional iOS Depth Effect tier attached to the wall document.
  final WallDepthTier? depthTier;

  /// Optional Spatial Scene metadata (tier, map URL, clock profile) attached to the wall document.
  final WallSpatial? spatial;

  /// iOS only: opens the Live Photo sheet with the image this screen shows. Null hides the Live Photo button.
  final void Function(BuildContext context, ImageProvider? preview)? livePhotoAction;
  final bool duoReveal;
  final bool allowDuo;

  /// Opens the paywall after a first wallpaper set from this preview, see [SetWallpaperFlow.run].
  final String? paywallSource;

  @override
  State<ClockOverlay> createState() => _ClockOverlayState();
}

class _ClockOverlayState extends State<ClockOverlay> {
  late WallpaperTarget _target = _initialTarget;
  late final WallpaperTarget _initialTarget = widget.request == null
      ? WallpaperTarget.home
      : SetWallpaperFlow.defaultTarget() ?? SetWallpaperFlow.lastTarget() ?? WallpaperTarget.home;
  late ClockPreviewMode _mode = hideSetWallpaperUi || _target == WallpaperTarget.lock
      ? ClockPreviewMode.lock
      : ClockPreviewMode.home;
  Color? _textColor;
  ColorScheme? _scheme;
  bool _schemeRead = false;
  PreviewIconStyle _iconStyle = _savedIconStyle();

  bool _myIcons = false;
  bool _controls = true;
  bool _spatial = false;
  late bool _duo = widget.duoReveal;
  bool _unfolded = false;
  bool _wideObserved = false;
  Size? _decodeBox;

  /// Unknown capabilities count as supported, so the targets do not jump in once they load.
  aw.WallpaperCapabilities? _capabilities;
  late bool _remember = widget.request != null && SetWallpaperFlow.defaultTarget() != null;
  bool _busy = false;
  bool _completed = false;

  /// The wall as placed in the studio. The screen deletes it unless it hands it to the flow.
  PlacedWallpaper? _placed;
  bool _placedHandedOff = false;
  int _inputGeneration = 0;
  int _adjustGeneration = 0;

  /// Readability tips: the fixes the user applied, the analysis, and the zones whose tip was tracked.
  List<ReadabilityFix> _fixes = const <ReadabilityFix>[];
  Map<ReadabilityZone, ReadabilityResult>? _readability;
  final Set<ReadabilityZone> _tipsTracked = <ReadabilityZone>{};
  late bool _tipsOn = ReadabilityTips.instance.enabled && !ReadabilityTips.instance.shownFor(_wallKey);

  /// iOS only: the wall with the fixes, as Save will store it. Android sets a rendered file instead.
  ui.Image? _fixedPreview;
  ImageStream? _sampleStream;
  ImageStreamListener? _sampleListener;
  Future<File?>? _localFileFuture;
  File? _localFile;
  LockScreenComposerBloc? _composerBloc;

  /// Counts the pictures handed to the composer, so a late check of an older one is dropped.
  int _composerRun = 0;

  /// Size of the picture the composer works on. Null until it is checked, and nothing is composed before that.
  Size? _composerSource;
  DepthMapGrid? _composerDepth;
  ui.Image? _composerDepthMask;

  /// The depth map has no subject, so there is nothing to show in 3D.
  bool _composerFlat = false;

  /// The depth map is of the uncropped wall, so a placed or fixed wall and a saved copy of one have none. With the
  /// composer off a fixed wall and a saved copy keep the 3D view they always had.
  String? get _effectiveSpatialMapUrl {
    if (_placed != null) return null;
    if (_composerBloc == null) return widget.spatialMapUrl;
    if (_composerFlat || _isCroppedCopy || _fixedPreview != null) return null;
    return widget.spatialMapUrl ?? widget.spatial?.mapUrl;
  }

  bool get _isCroppedCopy => _file && isCroppedCopy(_link);

  /// True once the composer state is about the picture on screen, and not about an earlier one.
  bool get _composerReady => _composerSource != null && _composerBloc?.state.picture == _composerRun;
  bool get _composerEnabled => _composerBloc != null && !_duo;

  /// True when the composer edits go into the wall that Set or Save makes, so every mock of that wall shows them.
  bool get _composes {
    if (!_composerEnabled || !_composerReady) return false;
    if (hideSetWallpaperUi) return true;
    if (widget.request != null) return widget.request!.onApplyFixes != null && _target != WallpaperTarget.home;
    return widget.file ? _target != WallpaperTarget.home : _mode == ClockPreviewMode.lock;
  }

  String get _link => _placed?.path ?? widget.link;
  bool get _file => _placed != null || (widget.file && _isLocalFileLink(_link));

  bool _isLocalFileLink(String link) {
    final Uri? uri = Uri.tryParse(link);
    return uri?.scheme == 'file' || uri?.scheme.isEmpty == true;
  }

  WallpaperDisplaySource get _displaySource {
    final String thumbnail = widget.thumbnailUrl?.trim() ?? '';
    if (_file) {
      return WallpaperDisplaySource(thumbnail: '', full: _link);
    }
    if (widget.wallpaperSource == WallpaperSource.prism) {
      return WallpaperDisplaySource.forWall(
        id: widget.wallpaperId ?? '',
        source: WallpaperSource.prism,
        thumbnail: thumbnail,
      );
    }
    if (isValidNetworkUrl(_link)) {
      return WallpaperDisplaySource(
        thumbnail: thumbnail,
        full: _link,
        id: widget.wallpaperId,
        source: widget.wallpaperSource,
      );
    }
    if (_link.startsWith('assets/')) return WallpaperDisplaySource(thumbnail: '', full: _link);
    return const WallpaperDisplaySource(thumbnail: '', full: '');
  }

  /// A placed wall was rendered from the tinted source, so it already has the hue.
  Color? get _tint => _placed == null ? widget.tint : null;

  ImageProvider? get _provider {
    if (_localFile != null) return FileImage(_localFile!);
    final String link = _displaySource.bestLink;
    if (link.isEmpty) return null;
    if (link.startsWith('assets/')) return AssetImage(link);
    if (isValidNetworkUrl(link)) return CachedNetworkImageProvider(link, cacheManager: _cache);
    final Uri? uri = Uri.tryParse(link);
    return FileImage(File(uri?.scheme == 'file' ? uri!.toFilePath() : link));
  }

  BaseCacheManager get _cache => PrismFullImageCache.instance;

  bool _supported(WallpaperTarget target) {
    final aw.WallpaperCapabilities? capabilities = _capabilities;
    return capabilities == null || isWallpaperTargetSupported(capabilities, target);
  }

  List<WallpaperTarget> get _targets => <WallpaperTarget>[
    if (_supported(WallpaperTarget.home)) WallpaperTarget.home,
    if (_supported(WallpaperTarget.lock)) WallpaperTarget.lock,
    if (_supported(WallpaperTarget.both)) WallpaperTarget.both,
  ];

  bool get _canAdjust => widget.request?.onAdjust != null;

  String get _wallKey => widget.wallpaperId ?? widget.link;

  String? get _analyticsWallId => ReadabilityTips.sanitizeItemId(widget.wallpaperId);

  /// True when this screen can apply a fix: Set renders it on Android, Save stores it on iOS.
  bool get _canFix => hideSetWallpaperUi ? widget.saveAction != null : widget.request?.onApplyFixes != null;

  bool get _canPair =>
      _canAdjust && _capabilities != null && _supported(WallpaperTarget.home) && _supported(WallpaperTarget.lock);

  @override
  void initState() {
    super.initState();
    personalizedFeedSettingsRevision.addListener(_homeFitChanged);
    if (LockScreenComposerFlag.enabled) {
      _composerBloc = getIt.isRegistered<LockScreenComposerBloc>()
          ? getIt<LockScreenComposerBloc>()
          : LockScreenComposerBloc();
    }
    _localFileFuture = _resolveLocalFile();
    unawaited(_sampleText());
    _readSchemeOnce();
    if (!hideSetWallpaperUi) unawaited(_readCapabilities());
    // The flow prepares its own picture. A plain preview of a local file has no flow until Set, see [_setHere].
    if (!hideSetWallpaperUi && widget.request == null && _file) {
      unawaited(
        WallpaperService.prewarm(
          widget.link,
          wallpaperId: widget.wallpaperId,
          wallpaperSource: WallpaperSource.downloaded,
        ),
      );
    }
    if (_duo) _trackDuoOpened();
  }

  void _trackDuoOpened() => analytics.track(
    DuoPreviewOpenedEvent(
      contentId: widget.wallpaperId ?? '',
      source: widget.wallpaperSource?.name ?? 'unknown',
      presetId: DuoRevealSpec.presetId,
    ),
  );

  void _toggleFold() {
    setState(() => _unfolded = !_unfolded);
    analytics.track(DuoFoldToggledEvent(contentId: widget.wallpaperId ?? '', unfolded: _unfolded));
  }

  Future<void> _readCapabilities() async {
    try {
      final aw.WallpaperCapabilities capabilities = await WallpaperService.getCapabilities();
      if (!mounted) return;
      setState(() {
        _capabilities = capabilities;
        if (!_targets.contains(_target)) {
          _target = _targets.firstOrNull ?? WallpaperTarget.home;
          _mode = _target == WallpaperTarget.lock ? ClockPreviewMode.lock : ClockPreviewMode.home;
        }
      });
      _readSchemeOnce();
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: could not read capabilities', error: error, stackTrace: stackTrace);
    }
  }

  @override
  void didUpdateWidget(ClockOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link == widget.link &&
        oldWidget.file == widget.file &&
        oldWidget.wallpaperId == widget.wallpaperId &&
        oldWidget.wallpaperSource == widget.wallpaperSource &&
        oldWidget.thumbnailUrl == widget.thumbnailUrl &&
        oldWidget.tint == widget.tint) {
      return;
    }
    _adjustGeneration++;
    _duo = widget.duoReveal;
    _unfolded = false;
    _wideObserved = false;
    _fixes = const <ReadabilityFix>[];
    _tipsTracked.clear();
    _tipsOn = ReadabilityTips.instance.enabled && !ReadabilityTips.instance.shownFor(_wallKey);
    final PlacedWallpaper? placed = _placed;
    _placed = null;
    if (placed != null) unawaited(placed.discard());
    _reloadImage();
  }

  void _reloadImage() {
    _inputGeneration++;
    _stopSampling();
    _localFile = null;
    _localFileFuture = _resolveLocalFile();
    _textColor = null;
    _scheme = null;
    _schemeRead = false;
    _readability = null;
    if (_placed != null) _spatial = false;
    _clearComposerSource();
    _clearFixedPreview();
    unawaited(_sampleText());
    _readSchemeOnce();
  }

  static PreviewIconStyle _savedIconStyle() {
    final List<PreviewIconStyle> offered = PreviewIconStyle.forPlatform(defaultTargetPlatform);
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return offered.first;
      final String saved = getIt<SettingsLocalDataSource>().get<String>(
        PersistenceKeys.previewIconStyle,
        defaultValue: '',
      );
      return offered.firstWhere((style) => style.name == saved, orElse: () => offered.first);
    } catch (error) {
      logger.w('ClockOverlay: could not read the icon style', error: error);
      return offered.first;
    }
  }

  void _pickIconStyle(PreviewIconStyle style) {
    setState(() {
      _iconStyle = style;
      _myIcons = false;
    });
    _readSchemeOnce();
    unawaited(_saveIconStyle(style));
  }

  void _homeFitChanged() {
    if (!HomeFit.enabled && !_myIcons) return;
    setState(() {
      if (HomeFit.current == null) _myIcons = false;
    });
  }

  void _toggleMyIcons() {
    if (HomeFit.current == null) return;
    setState(() => _myIcons = !_myIcons);
    unawaited(analytics.track(HomeFitIconsPreviewToggledEvent(enabled: _myIcons)));
  }

  Future<void> _saveIconStyle(PreviewIconStyle style) async {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return;
      await getIt<SettingsLocalDataSource>().set(PersistenceKeys.previewIconStyle, style.name);
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: could not save the icon style', error: error, stackTrace: stackTrace);
    }
  }

  /// Reads the wallpaper colours the first time a style needs them.
  void _readSchemeOnce() {
    if (_mode != ClockPreviewMode.home ||
        _schemeRead ||
        (_iconStyle != PreviewIconStyle.tinted && _iconStyle != PreviewIconStyle.themed)) {
      return;
    }
    _schemeRead = true;
    unawaited(_readScheme());
  }

  Future<void> _readScheme() async {
    final int generation = _inputGeneration;
    final File? local = await _localFileFuture;
    if (generation != _inputGeneration) return;
    _localFile ??= local;
    if (!mounted) return;
    final Color? tint = _tint;
    final ImageProvider? provider = _provider;
    if (tint == null && provider == null) return;
    final ColorScheme? scheme = tint != null
        ? ColorScheme.fromSeed(seedColor: tint, brightness: Brightness.dark)
        : await wallpaperScheme(provider!);
    if (generation != _inputGeneration) return;
    if (mounted) setState(() => _scheme = scheme);
  }

  Future<File?> _resolveLocalFile() async {
    if (_file) {
      final Uri? uri = Uri.tryParse(_link);
      return File(uri?.scheme == 'file' ? uri!.toFilePath() : _link);
    }
    if (_link.startsWith('assets/')) return null;
    if (widget.wallpaperSource == WallpaperSource.prism) {
      final WallpaperDisplaySource display = _displaySource;
      final File? offline = await wallpaperOfflineCopy(display);
      if (offline != null) return offline;
      return _cachedNetworkFile(display.bestLink, fullCache: display.full.isNotEmpty);
    }
    if (!isValidNetworkUrl(_link)) return null;
    try {
      final File? local = await WallpaperService.resolveToLocalFile(
        _link,
        allowNetwork: false,
        wallpaperId: widget.wallpaperId,
        wallpaperSource: widget.wallpaperSource,
      );
      if (local != null) return local;
    } catch (_) {
      // Fall through to disk cache lookup below.
    }
    return _cachedNetworkFile(_link, fullCache: true);
  }

  Future<File?> _cachedNetworkFile(String url, {required bool fullCache}) async {
    if (!isValidNetworkUrl(url)) return null;
    if (fullCache) {
      final File? syncFile = PrismFullImageCache.getCachedFileSync(url);
      if (syncFile != null && syncFile.existsSync()) return syncFile;
    }
    try {
      final BaseCacheManager cache = fullCache ? PrismFullImageCache.instance : PrismImageCache.instance;
      final File? cached = (await cache.getFileFromCache(url))?.file;
      if (cached != null && cached.existsSync()) return cached;
    } catch (_) {
      // Cache read failures fall back to CachedNetworkImageProvider.
    }
    return null;
  }

  Future<void> _sampleText() async {
    final int generation = _inputGeneration;
    final File? localFile = await _localFileFuture;
    if (generation != _inputGeneration) return;
    _localFile = localFile;
    if (!mounted) return;
    final ImageProvider? provider = _provider;
    if (provider == null) return;
    final ImageStream stream = ResizeImage(provider, width: _sampleWidth).resolve(ImageConfiguration.empty);
    final ImageStreamListener listener = ImageStreamListener(
      (info, _) {
        unawaited(_applySample(info.image, generation));
        _stopSampling();
      },
      onError: (error, stackTrace) {
        logger.w('ClockOverlay: could not sample the image', error: error, stackTrace: stackTrace);
        _stopSampling();
      },
    );
    _sampleStream = stream;
    _sampleListener = listener;
    stream.addListener(listener);
  }

  Future<void> _applySample(ui.Image image, int generation) async {
    try {
      final Color color = await textColorForTopThird(image, tint: _tint);
      if (mounted && generation == _inputGeneration) {
        setState(() => _textColor = color);
        unawaited(_checkReadability(generation, color));
        unawaited(_hydrateComposer(color));
      }
    } finally {
      image.dispose();
    }
  }

  void _stopSampling() {
    final ImageStreamListener? listener = _sampleListener;
    if (listener != null) _sampleStream?.removeListener(listener);
    _sampleListener = null;
    _sampleStream = null;
  }

  /// Analyzes the wall as Set will use it. A failure or a late result shows no tip and never touches Set.
  Future<void> _checkReadability(int generation, Color clockText) async {
    final ImageProvider? provider = _provider;
    if (!_tipsOn || !_canFix || provider == null || !mounted) return;
    final Size screen = MediaQuery.sizeOf(context);
    if (screen.isEmpty) return;
    final int frameHeight = (analysisWidth * screen.height / screen.width).round();
    final ReadabilityKey key = (
      wall: _wallKey,
      image: _file ? _link : '',
      placement: _placed?.placement,
      tint: _tint?.toARGB32(),
      platform: defaultTargetPlatform,
      clockText: clockText.toARGB32(),
      frameHeight: frameHeight,
    );
    final Stopwatch timer = Stopwatch()..start();
    try {
      final Map<ReadabilityZone, ReadabilityResult> result = await ReadabilityTips.instance.check(
        key,
        () => decodeForFrame(provider, frameHeight * 2),
        tint: _tint,
        surface: 'clock_overlay',
        itemId: _analyticsWallId,
      );
      if (!mounted || generation != _inputGeneration || _completed || timer.elapsed > ReadabilityTips.budget) return;
      setState(() => _readability = result);
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: readability check failed', error: error, stackTrace: stackTrace);
    }
  }

  void _clearComposerSource() {
    _composerRun++;
    _composerSource = null;
    _composerDepth = null;
    _composerFlat = false;
    _composerDepthMask?.dispose();
    _composerDepthMask = null;
  }

  /// Checks the picture on screen for the composer, without blocking Set or Save.
  ///
  /// The depth map and the server's depth data belong to the whole original wall. A placed or fixed wall, or a saved
  /// copy of one, is already cropped, so it is checked on its pixels alone.
  Future<void> _hydrateComposer(Color clockText) async {
    final LockScreenComposerBloc? bloc = _composerBloc;
    final ImageProvider? provider = _provider;
    if (!_composerEnabled || bloc == null || !mounted) return;
    final ui.Image? fixed = _fixedPreview?.clone();
    if (fixed == null && provider == null) return;
    final bool original = fixed == null && _placed == null && !_isCroppedCopy;
    final int run = ++_composerRun;
    bool stale() => !mounted || run != _composerRun || bloc.isClosed;
    final Size viewport = MediaQuery.sizeOf(context);
    final double topInset = MediaQuery.viewPaddingOf(context).top;
    try {
      final ComposerBuffer buffer = fixed != null
          ? await composerBufferOf(fixed, viewport: viewport)
          : await loadComposerBuffer(provider!, viewport: viewport, tint: _tint);
      if (stale()) return;
      bloc.add(
        LockScreenComposerEvent.started(
          wallId: widget.wallpaperId,
          picture: run,
          platform: defaultTargetPlatform,
          viewport: viewport,
          topSafeInset: topInset,
          clockTextColor: clockText,
          wallDepthTier: original ? widget.depthTier : null,
          wallSpatial: original ? widget.spatial : null,
          frame: buffer.frame,
        ),
      );
      setState(() => _composerSource = buffer.imageSize);
      final String mapUrl = _effectiveSpatialMapUrl ?? '';
      if (!original || mapUrl.isEmpty) return;
      final DepthMapGrid? depth = await loadDepthMapGrid(
        CachedNetworkImageProvider(mapUrl, cacheManager: PrismImageCache.instance),
        serverFgThreshold: widget.spatial?.clockProfile?.fgThreshold,
      );
      if (stale()) return;
      if (depth == null) {
        setState(() => _composerFlat = true);
        return;
      }
      final ui.Image mask = await subjectShadeMask(depth);
      if (stale()) {
        mask.dispose();
        return;
      }
      setState(() {
        _composerDepth = depth;
        _composerDepthMask?.dispose();
        _composerDepthMask = mask;
      });
      bloc.add(LockScreenComposerEvent.depthMapHydrated(depth));
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: composer hydration skipped', error: error, stackTrace: stackTrace);
    } finally {
      fixed?.dispose();
    }
  }

  /// [transform] as the export and the preview place it. Its shade keeps off the subject only with a depth map.
  WallpaperPlacement _composedPlacement(ComposerTransform transform) => WallpaperPlacement(
    dx: transform.dx,
    dy: transform.dy,
    zoom: transform.zoom,
    topScrimStrength: transform.scrimStrength.opacity,
    scrimSubject: transform.depthAwareScrim ? _composerDepth : null,
  );

  /// Without Pro, asks whether to use the standard shade in place of the depth-aware one. False stops the Set or Save.
  Future<bool> _settleDepthShade(LockScreenComposerBloc composer) async {
    // Busy until the shade is settled, so a second tap cannot ask again or open a page over this screen.
    if (_busy) return false;
    // The answer is about this picture. When another one takes its place, the user must look and tap again.
    final int run = _composerRun;
    setState(() => _busy = true);
    try {
      await composer.settled();
      if (!mounted || run != _composerRun) return false;
      final ComposerTransform transform = composer.state.transform;
      if (!transform.depthAwareScrim || transform.scrimStrength == ScrimStrength.off || app_state.prismUser.premium) {
        return true;
      }
      final ProDepthScrimChoice? choice = await showProDepthScrimChoiceSheet(context);
      if (!mounted || run != _composerRun) return false;
      switch (choice) {
        case ProDepthScrimChoice.useStandardFree:
          unawaited(analytics.track(LscProScrimChoiceEvent(wallId: _analyticsWallId, action: 'used_standard_free')));
          final ComposerTransform current = composer.state.transform;
          // An earlier change can turn it off while the sheet is open. The bloc then has no new state to wait for.
          if (current.depthAwareScrim) {
            final Future<LockScreenComposerState> standard = composer.stream.firstWhere(
              (state) => !state.transform.depthAwareScrim,
              orElse: () => composer.state,
            );
            composer.add(const LockScreenComposerEvent.scrimChanged(depthAware: false));
            await standard;
          }
          return mounted && run == _composerRun;
        case ProDepthScrimChoice.unlockPro:
          unawaited(analytics.track(LscProScrimChoiceEvent(wallId: _analyticsWallId, action: 'opened_pro')));
          unawaited(context.router.push(const PremiumRoute()));
          return false;
        case null:
          return false;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Renders the wall on screen with the composer edits. Null after a failure, which it reports, or after a cancel.
  Future<PlacedWallpaper?> _renderComposed(ComposerTransform transform) async {
    final AppLocalizations l10n = context.l10n;
    final int generation = _adjustGeneration;
    final PlacedWallpaper? base = _placed;
    final WallpaperPlacement placement = _composedPlacement(transform);
    setState(() => _busy = true);
    PlacedWallpaper? rendered;
    try {
      final SetScreenRequest? request = widget.request;
      // A placed wall already has the studio crop and the fixes, and the composer worked on that picture.
      rendered = base == null && request != null
          ? await request.onApplyFixes!(context, placement)
          : await PlacedWallpaper.render(
              base?.path ?? _localFile?.path ?? widget.link,
              placement,
              SetWallpaperFlow.screenPixels(context),
            );
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: could not render composed placement', error: error, stackTrace: stackTrace);
      toasts.error(l10n.readabilityApplyFailed, haptic: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (rendered == null) return null;
    if (!mounted || _completed || generation != _adjustGeneration) {
      unawaited(rendered.discard());
      return null;
    }
    return PlacedWallpaper(
      path: rendered.path,
      placement: base?.placement ?? rendered.placement,
      fromStudio: base?.fromStudio ?? false,
    );
  }

  /// What Save must add to the wall. It is there without edits too, so that Save waits for one made just before the
  /// tap. Null when the composer is not in use.
  ComposedSave? _composedSave() {
    final LockScreenComposerBloc? composer = _composerBloc;
    if (composer == null || !_composes) return null;
    return ComposedSave(
      placement: _composedPlacement(composer.state.transform),
      frame: SetWallpaperFlow.screenPixels(context),
      confirm: () async {
        if (!await _settleDepthShade(composer)) return null;
        composer.add(const LockScreenComposerEvent.commitRecorded(commitType: 'save_photos'));
        // The Save button rebuilds with the settled shade before it reads what to save.
        await WidgetsBinding.instance.endOfFrame;
        return mounted ? _composedPlacement(composer.state.transform) : null;
      },
    );
  }

  /// The zone whose tip shows now: the zone of the mock on screen, when it is busy and not fixed yet.
  ReadabilityZone? get _tipZone {
    // The 3D view can end by itself, when its depth map turns out to be flat.
    if (_duo || (_spatial && _effectiveSpatialMapUrl != null) || !_canFix) return null;
    if (_composerEnabled && _mode == ClockPreviewMode.lock) return null;
    // A fix makes a new picture, and the composer starts again on it. The tip waits, so no edit is lost.
    if (_composerEnabled && _composerReady && !_composerBloc!.state.transform.isIdentity) return null;
    final ReadabilityZone zone = _mode == ClockPreviewMode.lock ? ReadabilityZone.clock : ReadabilityZone.icons;
    final ReadabilityResult? result = _readability?[zone];
    if (result == null || !result.busy || _fixes.any((fix) => fix.zone == zone)) return null;
    return zone;
  }

  void _trackTipShown(ReadabilityZone zone) {
    if (!_tipsTracked.add(zone)) return;
    ReadabilityTips.instance.markShown(_wallKey);
    analytics.track(
      ReadabilityTipShownEvent(
        zone: zone,
        surface: 'clock_overlay',
        itemId: _analyticsWallId,
        suggestedFixKind: _readability?[zone]?.fix,
      ),
    );
  }

  Future<void> _openFix(ReadabilityZone zone) async {
    final ReadabilityFixKind? kind = _readability?[zone]?.fix;
    final ImageProvider? provider = _provider;
    if (kind == null || provider == null || _busy) return;
    final int generation = _inputGeneration;
    final ReadabilityFix fix = ReadabilityFix(zone, kind);
    final bool? apply = await showReadabilityFixSheet(
      context,
      ReadabilityPreviewSource(
        provider: provider,
        screen: MediaQuery.sizeOf(context),
        textColor: _textColor ?? Colors.white,
        tint: _tint,
      ),
      fix,
      surface: 'clock_overlay',
    );
    if (!mounted || _completed || generation != _inputGeneration) return;
    if (apply == false) {
      analytics.track(
        ReadabilityFixKeptEvent(zone: zone, surface: 'clock_overlay', itemId: _analyticsWallId, suggestedFixKind: kind),
      );
    }
    if (apply != true) return;
    if (await _applyFixes(<ReadabilityFix>[..._fixes, fix])) {
      analytics.track(
        ReadabilityFixAppliedEvent(zone: zone, fixKind: kind, surface: 'clock_overlay', itemId: _analyticsWallId),
      );
    }
  }

  /// Makes the wall that Set or Save will use carry [fixes]. The source wall never changes.
  Future<bool> _applyFixes(List<ReadabilityFix> fixes) async {
    final AppLocalizations l10n = context.l10n;
    if (hideSetWallpaperUi) {
      final ImageProvider? provider = _provider;
      if (provider == null) return false;
      final Size px = MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
      final ({int width, int height}) output = exportSize(px.width.round(), px.height.round());
      final int generation = _inputGeneration;
      try {
        final ui.Image decoded = await decodeForFrame(provider, math.min(px.height.round(), maxExportLongSide));
        final ui.Image fixed;
        try {
          fixed = await renderReadabilityFrame(
            decoded,
            width: output.width,
            height: output.height,
            platform: defaultTargetPlatform,
            tint: _tint,
            fixes: fixes,
          );
        } finally {
          decoded.dispose();
        }
        if (!mounted || generation != _inputGeneration) {
          fixed.dispose();
          return false;
        }
        _clearFixedPreview();
        setState(() {
          _fixes = fixes;
          _fixedPreview = fixed;
          _clearComposerSource();
        });
        if (_textColor case final Color clockText) unawaited(_hydrateComposer(clockText));
        return true;
      } catch (error, stackTrace) {
        logger.w('ClockOverlay: could not draw the fix', error: error, stackTrace: stackTrace);
        toasts.error(l10n.readabilityApplyFailed, haptic: false);
        return false;
      }
    }
    final Future<PlacedWallpaper?> Function(BuildContext, WallpaperPlacement)? render = widget.request?.onApplyFixes;
    if (render == null) return false;
    final int generation = _adjustGeneration;
    setState(() => _busy = true);
    PlacedWallpaper? placed;
    try {
      final PlacedWallpaper? rendered = await render(
        context,
        (_placed?.placement ?? const WallpaperPlacement()).copyWith(fixes: fixes),
      );
      // A fix on top of a studio placement still counts as that placement.
      placed = rendered == null
          ? null
          : PlacedWallpaper(
              path: rendered.path,
              placement: rendered.placement,
              fromStudio: _placed?.fromStudio ?? false,
            );
    } catch (error, stackTrace) {
      logger.w('ClockOverlay: could not render the fix', error: error, stackTrace: stackTrace);
      toasts.error(l10n.readabilityApplyFailed, haptic: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (placed == null) return false;
    if (!mounted || _completed || generation != _adjustGeneration) {
      unawaited(placed.discard());
      return false;
    }
    final PlacedWallpaper? previous = _placed;
    setState(() {
      _placed = placed;
      _fixes = fixes;
    });
    if (previous != null) unawaited(previous.discard());
    _reloadImage();
    return true;
  }

  void _clearFixedPreview() {
    _fixedPreview?.dispose();
    _fixedPreview = null;
  }

  @override
  void dispose() {
    personalizedFeedSettingsRevision.removeListener(_homeFitChanged);
    unawaited(_composerBloc?.close());
    _clearComposerSource();
    _clearFixedPreview();
    _stopSampling();
    final PlacedWallpaper? placed = _placed;
    if (!_placedHandedOff && placed != null) unawaited(placed.discard());
    super.dispose();
  }

  Widget _tinted(Widget image) {
    final Color? tint = _tint;
    if (tint == null) return image;
    return ColorFiltered(colorFilter: ColorFilter.mode(tint, BlendMode.hue), child: image);
  }

  Widget _image(BuildContext context, Size size) {
    final Color placeholder = Theme.of(context).primaryColor;
    final ui.Image? fixed = _fixedPreview;
    if (fixed != null && !_duo) {
      return ColoredBox(
        color: placeholder,
        child: RawImage(key: const ValueKey<String>('readability-fixed-preview'), image: fixed, fit: BoxFit.cover),
      );
    }
    final WallpaperDisplaySource display = _displaySource;
    return ColoredBox(
      color: placeholder,
      child: _tinted(
        ProgressiveWallpaperImage(
          display: display,
          decodeBox: size,
          onPictureSize: (pixels) {
            if (pixels.width > pixels.height && !_wideObserved && mounted) {
              setState(() => _wideObserved = true);
            }
          },
          errorBuilder: (_, _) =>
              Center(child: Icon(PrismIcons.brokenImage, color: Theme.of(context).colorScheme.secondary)),
        ),
      ),
    );
  }

  /// [picture] with the composer crop, placed by the same geometry as the export. What lies over it does not move.
  Widget _composedPicture(Widget picture, ComposerTransform transform) => TweenAnimationBuilder<ComposerTransform>(
    tween: _ComposerCropTween(end: transform),
    duration: context.motion(PrismDurations.base),
    curve: PrismCurves.enter,
    child: picture,
    builder: (context, crop, child) => ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Size frame = constraints.biggest;
          final Size? source = _composerSource;
          return Stack(
            children: <Widget>[
              Positioned.fromRect(
                rect: source == null
                    ? Offset.zero & frame
                    : PlacementGeometry.filledRect(source, frame, _composedPlacement(crop)),
                child: child!,
              ),
            ],
          );
        },
      ),
    ),
  );

  void _pickTarget(WallpaperTarget target) {
    setState(() {
      _target = target;
      if (target == WallpaperTarget.home) _mode = ClockPreviewMode.home;
      if (target == WallpaperTarget.lock) _mode = ClockPreviewMode.lock;
    });
    _readSchemeOnce();
  }

  void _pickMode(ClockPreviewMode mode) {
    setState(() => _mode = mode);
    _readSchemeOnce();
  }

  bool get _targetChanged => _target != _initialTarget;

  /// Hands [choice] to the flow. A remembered choice becomes the saved default, and clearing the check forgets it.
  void _choose(SetWallpaperChoice choice) {
    if (_completed) return;
    _completed = true;
    if (choice.kind == SetChoiceKind.apply) {
      SetWallpaperFlow.saveDefaultTarget(_remember ? choice.target : null);
      SetWallpaperFlow.saveLastTarget(choice.target);
    }
    _placedHandedOff = choice.placed != null;
    Navigator.of(context).pop<SetWallpaperChoice>(choice);
  }

  void _close() {
    if (_completed) return;
    _completed = true;
    _adjustGeneration++;
    Navigator.of(context).pop();
  }

  void _handlePop(bool didPop) {
    if (!didPop || _completed) return;
    _completed = true;
    _adjustGeneration++;
  }

  Future<void> _set() async {
    final LockScreenComposerBloc? composer = _composerBloc;
    // The target of this tap. The user can pick another one while the picture renders.
    final WallpaperTarget target = _target;
    if (composer != null && _composes) {
      if (!await _settleDepthShade(composer) || !mounted || _completed) return;
      final ComposerTransform transform = composer.state.transform;
      if (!transform.isIdentity) {
        // Without the composed picture nothing is set, and the screen stays open for another try.
        final PlacedWallpaper? rendered = await _renderComposed(transform);
        if (rendered == null) return;
        final PlacedWallpaper? previous = _placed;
        _placed = rendered;
        if (previous != null) unawaited(previous.discard());
      }
      _recordComposedSet(composer, target);
    }
    _choose(SetWallpaperChoice(target, placed: _placed, targetChanged: target != _initialTarget));
  }

  void _recordComposedSet(LockScreenComposerBloc composer, WallpaperTarget target) => composer.add(
    LockScreenComposerEvent.commitRecorded(commitType: target == WallpaperTarget.both ? 'set_both' : 'set_lock'),
  );

  Future<void> _adjust() async {
    final Future<StudioResult?> Function(BuildContext context)? onAdjust = widget.request?.onAdjust;
    if (onAdjust == null || _busy) return;
    final int generation = _adjustGeneration;
    setState(() => _busy = true);
    final AppLocalizations l10n = context.l10n;
    StudioResult? result;
    try {
      result = await onAdjust(context);
    } catch (error, stackTrace) {
      logger.e('ClockOverlay: Adjust failed', error: error, stackTrace: stackTrace);
      toasts.error(l10n.coreWallpaperSaveFailed, haptic: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) {
      if (result is PlacedWallpaper) unawaited(result.discard());
      return;
    }
    if (_completed || generation != _adjustGeneration) {
      if (result is PlacedWallpaper) unawaited(result.discard());
      return;
    }
    switch (result) {
      case final PlacedWallpaper placed:
        final PlacedWallpaper? previous = _placed;
        // A new placement starts without fixes. The tip checks the new image and can offer the fix again.
        setState(() {
          _placed = placed;
          _fixes = const <ReadabilityFix>[];
        });
        if (previous != null) unawaited(previous.discard());
        _reloadImage();
      case SystemEditorRequested():
        _choose(SetWallpaperChoice(_target, useSystemCropper: true, targetChanged: _targetChanged));
      case null:
        break;
    }
  }

  /// Sets a local file from the plain preview, where no flow waits for a choice.
  Future<void> _setHere() async {
    if (_busy) return;
    final LockScreenComposerBloc? composer = _composerBloc;
    final WallpaperTarget target = _target;
    PlacedWallpaper? composed;
    if (composer != null && _composes) {
      if (!await _settleDepthShade(composer) || !mounted || _completed) return;
      final ComposerTransform transform = composer.state.transform;
      if (!transform.isIdentity) {
        composed = await _renderComposed(transform);
        if (composed == null || !mounted) return;
      }
      _recordComposedSet(composer, target);
    }
    setState(() => _busy = true);
    try {
      final WallpaperSetResult? result = await SetWallpaperFlow.run(
        context,
        url: widget.link,
        wallpaperId: widget.wallpaperId,
        wallpaperSource: WallpaperSource.downloaded,
        thumbnailUrl: widget.thumbnailUrl,
        target: target,
        placed: composed,
        entryPoint: 'wallpaper_preview',
        duoReveal: _duo,
        allowDuo: widget.allowDuo,
        paywallSource: widget.paywallSource,
      );
      if (result == null) await composed?.discard();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _setLabel(AppLocalizations l10n) => switch (_target) {
    WallpaperTarget.lock => l10n.wallpaperPreviewSetLock,
    WallpaperTarget.home => l10n.wallpaperPreviewSetHome,
    WallpaperTarget.both => l10n.wallpaperPreviewSetBoth,
  };

  /// The one filled button: Set on the chosen screen, or Save to Photos on iOS. Null when nothing can be set here.
  Widget? _primary(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    if (hideSetWallpaperUi) {
      return widget.saveAction?.call(
        l10n.wallpaperSaveToPhotos,
        _duo ? const <ReadabilityFix>[] : _fixes,
        _composedSave(),
      );
    }
    final VoidCallback? onSet = widget.request != null
        ? _set
        : widget.file
        ? _setHere
        : null;
    if (onSet == null) return null;
    return PrismButton(
      key: const ValueKey<String>('set-screen-set'),
      label: _setLabel(l10n),
      maxLines: 3,
      loading: _busy && widget.request == null,
      onPressed: _busy || _completed || ((widget.request != null || widget.file) && !_supported(_target))
          ? null
          : onSet,
      expand: true,
    );
  }

  Widget _choices(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // Nothing can be set from a plain preview, so it offers the two mocks and no Both.
    if (hideSetWallpaperUi || (widget.request == null && !widget.file)) {
      return PrismSegmented<ClockPreviewMode>(
        values: ClockPreviewMode.values,
        selected: _mode,
        labelOf: (mode) => switch (mode) {
          ClockPreviewMode.lock => l10n.wallpaperPreviewLock,
          ClockPreviewMode.home => l10n.wallpaperPreviewHome,
        },
        onChanged: _pickMode,
      );
    }
    final List<WallpaperTarget> targets = _targets;
    if (targets.length < 2) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: l10n.setScreenTargetGroup,
      child: PrismSegmented<WallpaperTarget>(
        values: targets,
        selected: _target,
        labelOf: (target) => switch (target) {
          WallpaperTarget.home => l10n.setScreenTargetHome,
          WallpaperTarget.lock => l10n.setScreenTargetLock,
          WallpaperTarget.both => l10n.setScreenTargetBoth,
        },
        onChanged: _pickTarget,
      ),
    );
  }

  void _trackSpatial(SpatialTiltMode mode) =>
      analytics.track(SpatialPreviewOpenedEvent(wallId: widget.wallpaperId ?? '', tilt: mode.name));

  @override
  Widget build(BuildContext context) {
    final LockScreenComposerBloc? composerBloc = _composerBloc;
    if (composerBloc != null) {
      return BlocBuilder<LockScreenComposerBloc, LockScreenComposerState>(
        bloc: composerBloc,
        builder: (context, composerState) => _buildScaffold(context, composerBloc, composerState),
      );
    }
    return _buildScaffold(context, null, null);
  }

  Widget _buildScaffold(
    BuildContext context,
    LockScreenComposerBloc? composerBloc,
    LockScreenComposerState? composerState,
  ) {
    final Size size = MediaQuery.sizeOf(context);
    _decodeBox ??= Size(
      size.width > DuoRevealGeometry.canvas.width / MediaQuery.devicePixelRatioOf(context)
          ? size.width
          : DuoRevealGeometry.canvas.width / MediaQuery.devicePixelRatioOf(context),
      size.height > DuoRevealGeometry.canvas.height / MediaQuery.devicePixelRatioOf(context)
          ? size.height
          : DuoRevealGeometry.canvas.height / MediaQuery.devicePixelRatioOf(context),
    );
    final ThemeData theme = Theme.of(context);
    final Color textColor = _textColor ?? theme.colorScheme.secondary;
    final bool lock = _duo || _mode == ClockPreviewMode.lock;
    final bool composerActive =
        _composerEnabled && _composerReady && composerBloc != null && composerState != null && lock;
    final bool comparing = composerState?.isComparingOriginal ?? false;
    final ComposerTransform composerTransform = composerState != null && _composes && !comparing
        ? composerState.transform
        : ComposerTransform.identity;
    final bool composerTilt = composerActive && composerState.isTiltActive && composerState.hasDepthMap;
    final bool showSpatialShader = (_spatial || composerTilt) && _effectiveSpatialMapUrl != null && _provider != null;
    final HomeScreenMask? homeMask = HomeFit.current;
    final bool hasMyIcons = homeMask != null && _myIcons;
    final AppLocalizations l10n = context.l10n;
    final Duration fade = context.motion(PrismDurations.fast);
    final List<PreviewIconStyle> styles = PreviewIconStyle.forPlatform(defaultTargetPlatform);
    final Widget? primary = _primary(context);
    final List<String> notes = widget.request?.notes ?? const <String>[];
    final double duoControlsHeight = (size.height * 0.55).clamp(0.0, 300.0);
    final ReadabilityZone? tipZone = _tipZone;
    if (tipZone != null) WidgetsBinding.instance.addPostFrameCallback((_) => _trackTipShown(tipZone));
    final Widget? tip = tipZone == null
        ? null
        : ReadabilityChip(key: ValueKey<ReadabilityZone>(tipZone), zone: tipZone, onTap: () => _openFix(tipZone));
    final double clockZoneBottom = readabilityZoneRects(
      ReadabilityZone.clock,
      defaultTargetPlatform,
    ).map((rect) => rect.bottom).reduce(math.max);
    double clockTipTop = clockZoneBottom * size.height + PrismSpace.xs;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final TextPainter date = TextPainter(
        text: TextSpan(
          text: DateFormat.MMMMEEEEd(context.l10n.localeName).format(DateTime.now()),
          style: theme.textTheme.bodyMedium!.merge(
            const TextStyle(
              fontFamily: 'CupertinoSystemText',
              fontSize: IosLockLayout.dateSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        textDirection: Directionality.of(context),
      )..layout(maxWidth: size.width);
      final double widgetsBottom = IosLockLayout.widgetsBottom(
        statusBar: MediaQuery.viewPaddingOf(context).top,
        width: size.width,
        dateHeight: date.height,
      );
      date.dispose();
      clockTipTop = math.max(clockTipTop, widgetsBottom + PrismSpace.xs);
    }
    final bool hideClockForCompare = composerActive && composerState.isComparingOriginal;
    final Widget layers = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (composerTransform.scrimStrength != ScrimStrength.off)
          IgnorePointer(
            child: CustomPaint(
              key: const ValueKey<String>('lsc-scrim'),
              painter: _ComposerScrimPainter(
                strength: composerTransform.scrimStrength.opacity,
                subjectMask: composerTransform.depthAwareScrim ? _composerDepthMask : null,
                placement: _composedPlacement(composerTransform),
                source: _composerSource,
              ),
            ),
          ),
        // On the Lock Screen the date and clock read over a soft shade at the top, as iOS draws it.
        IgnorePointer(
          child: AnimatedOpacity(
            key: const ValueKey<String>('lock-shade'),
            opacity: lock && !hideClockForCompare ? 1 : 0,
            duration: fade,
            curve: PrismCurves.enter,
            child: const Align(
              alignment: Alignment.topCenter,
              child: FractionallySizedBox(
                heightFactor: 0.4,
                widthFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0x40000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedOpacity(
          opacity: hideClockForCompare ? 0 : 1,
          duration: fade,
          curve: PrismCurves.enter,
          child: AnimatedSwitcher(
            key: ValueKey<bool>(homeMask != null),
            duration: fade,
            switchInCurve: PrismCurves.enter,
            switchOutCurve: PrismCurves.enter.flipped,
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: <Widget>[...previous, ?current]),
            child: lock
                ? LockPreviewLayer(key: ValueKey<ClockPreviewMode>(_mode), textColor: textColor)
                : hasMyIcons
                ? HomeFitIconsLayer(key: const ValueKey<String>('my-icons'), mask: homeMask, shot: HomeFit.sessionShot)
                : HomePreviewLayer(
                    key: ValueKey<ClockPreviewMode>(_mode),
                    textColor: textColor,
                    iconStyle: _iconStyle,
                    scheme: _scheme,
                  ),
          ),
        ),
        Semantics(
          button: true,
          label: _controls ? l10n.wallpaperHidePreviewControls : l10n.wallpaperShowPreviewControls,
          // A long press that the system cancels gives no end, so the pointer ends the comparison.
          child: Listener(
            onPointerCancel: composerActive
                ? (_) => composerBloc.add(const LockScreenComposerEvent.compareOriginalChanged(false))
                : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _controls = !_controls),
              onLongPressStart: composerActive && !composerState.transform.isIdentity
                  ? (_) => composerBloc.add(const LockScreenComposerEvent.compareOriginalChanged(true))
                  : null,
              // Reset can run during a hold, and the release must still end the comparison.
              onLongPressEnd: composerActive && (comparing || !composerState.transform.isIdentity)
                  ? (_) => composerBloc.add(const LockScreenComposerEvent.compareOriginalChanged(false))
                  : null,
              child: SizedBox(height: size.height, width: size.width),
            ),
          ),
        ),
      ],
    );
    final Widget wallpaperStage = showSpatialShader
        ? SpatialTiltView(
            image: sizedWallpaperImage(_provider!, size, MediaQuery.devicePixelRatioOf(context), null),
            mapUrl: _effectiveSpatialMapUrl!,
            tint: widget.tint,
            frameBuilder: composerBloc == null ? null : (picture) => _composedPicture(picture, composerTransform),
            onMode: _trackSpatial,
            child: layers,
          )
        : Padding(
            padding: _duo
                ? EdgeInsets.fromLTRB(16, MediaQuery.viewPaddingOf(context).top + 16, 16, duoControlsHeight)
                : EdgeInsets.zero,
            child: DuoRevealView(
              enabled: _duo,
              unfolded: _unfolded,
              image: composerBloc == null || _duo
                  ? _image(context, _decodeBox!)
                  : _composedPicture(_image(context, _decodeBox!), composerTransform),
              overlay: layers,
            ),
          );
    // A Scaffold, so the set result and its Undo show over the preview and not under it.
    return PopScope<Object?>(
      onPopInvokedWithResult: (didPop, _) => _handlePop(didPop),
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: Stack(
          children: <Widget>[
            Positioned(left: 0, top: 0, width: size.width, height: size.height, child: wallpaperStage),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_controls,
                child: AnimatedOpacity(
                  opacity: _controls ? 1 : 0,
                  duration: fade,
                  curve: PrismCurves.enter,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      // The clock tip sits under the clock. The icons tip sits on top of the controls, by the dock.
                      if (tip != null && tipZone == ReadabilityZone.clock)
                        Positioned(
                          top: clockTipTop,
                          left: PrismSpace.md,
                          right: PrismSpace.md,
                          child: Center(child: tip),
                        ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(PrismSpace.sm, 0, PrismSpace.sm, PrismSpace.xs),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (tip != null && tipZone == ReadabilityZone.icons)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                                    child: tip,
                                  ),
                                if (composerActive && composerState.assessment != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                                    child: LockScreenComposerPill(
                                      assessment: composerState.assessment!,
                                      isTrayOpen: composerState.isTrayOpen,
                                      onTap: () {
                                        if (composerState.assessment!.hasIssue && !composerState.isTrayOpen) {
                                          composerBloc
                                            ..add(
                                              const LockScreenComposerEvent.trayToggled(
                                                open: true,
                                                entrySurface: 'detail',
                                              ),
                                            )
                                            ..add(const LockScreenComposerEvent.autoFrameTapped());
                                        } else {
                                          composerBloc.add(
                                            const LockScreenComposerEvent.trayToggled(entrySurface: 'detail'),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                _EnterFromBelow(
                                  child: _ControlCard(
                                    maxHeight: _duo ? duoControlsHeight : null,
                                    children: <Widget>[
                                      if (composerActive &&
                                          composerState.isTrayOpen &&
                                          composerState.assessment != null) ...<Widget>[
                                        LockScreenComposerTray(
                                          assessment: composerState.assessment!,
                                          transform: composerState.transform,
                                          hasDepthMap: composerState.hasDepthMap,
                                          isTiltActive: composerState.isTiltActive,
                                          usedAutoFrame: composerState.usedAutoFrame,
                                          onAutoFrame: () =>
                                              composerBloc.add(const LockScreenComposerEvent.autoFrameTapped()),
                                          onReset: () => composerBloc.add(const LockScreenComposerEvent.resetTapped()),
                                          onScrimChanged: (strength) => composerBloc.add(
                                            LockScreenComposerEvent.scrimChanged(strength: strength),
                                          ),
                                          onDepthMaskToggled: (depthAware) {
                                            if (depthAware && !app_state.prismUser.premium) {
                                              unawaited(
                                                analytics.track(
                                                  LscProScrimChoiceEvent(wallId: _analyticsWallId, action: 'previewed'),
                                                ),
                                              );
                                            }
                                            composerBloc.add(
                                              LockScreenComposerEvent.scrimChanged(depthAware: depthAware),
                                            );
                                          },
                                          onTiltToggled: (enabled) =>
                                              composerBloc.add(LockScreenComposerEvent.tiltPreviewToggled(enabled)),
                                        ),
                                        const SizedBox(height: PrismSpace.sm),
                                      ],
                                      // Home icon styles: small chips on top of the card, above the screen choice. The card
                                      // grows upwards, so Lock, Home and Save never move. The chips only fade.
                                      AnimatedSwitcher(
                                        duration: fade,
                                        switchInCurve: PrismCurves.enter,
                                        switchOutCurve: PrismCurves.exitReverse,
                                        child: !lock && styles.length > 1
                                            ? KeyedSubtree(
                                                key: const ValueKey<String>('icon-styles'),
                                                child: Padding(
                                                  padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                                                  child: Semantics(
                                                    container: true,
                                                    label: l10n.wallpaperPreviewIconStyle,
                                                    child: Wrap(
                                                      alignment: WrapAlignment.center,
                                                      spacing: PrismSpace.xs,
                                                      children: <Widget>[
                                                        for (final PreviewIconStyle style in styles)
                                                          PrismChip(
                                                            label: switch (style) {
                                                              PreviewIconStyle.standard =>
                                                                l10n.wallpaperPreviewIconDefault,
                                                              PreviewIconStyle.dark => l10n.wallpaperPreviewIconDark,
                                                              PreviewIconStyle.clear => l10n.wallpaperPreviewIconClear,
                                                              PreviewIconStyle.tinted =>
                                                                l10n.wallpaperPreviewIconTinted,
                                                              PreviewIconStyle.themed =>
                                                                l10n.wallpaperPreviewIconThemed,
                                                            },
                                                            compact: true,
                                                            selected: style == _iconStyle && !hasMyIcons,
                                                            onTap: () => _pickIconStyle(style),
                                                          ),
                                                        if (homeMask != null)
                                                          PrismChip(
                                                            key: const ValueKey<String>('home-fit-my-icons'),
                                                            label: l10n.homeFitMyIcons,
                                                            icon: PrismIcons.addToHomeScreen,
                                                            compact: true,
                                                            selected: hasMyIcons,
                                                            onTap: _toggleMyIcons,
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                      if (widget.allowDuo || widget.duoReveal || _wideObserved) ...<Widget>[
                                        PrismSegmented<bool>(
                                          values: const <bool>[false, true],
                                          selected: _duo,
                                          labelOf: (duo) => duo ? l10n.duoDeviceName : l10n.duoPhoneDevice,
                                          onChanged: (duo) {
                                            setState(() {
                                              _duo = duo;
                                              _spatial = false;
                                            });
                                            final Color? clockText = _textColor;
                                            if (!duo && _composerSource == null && clockText != null) {
                                              unawaited(_hydrateComposer(clockText));
                                            }
                                            if (duo) _trackDuoOpened();
                                          },
                                        ),
                                        const SizedBox(height: PrismSpace.xs),
                                      ],
                                      if (_duo) ...<Widget>[
                                        Text(
                                          hideSetWallpaperUi ? l10n.duoPresetNotice : l10n.duoAndroidCropNotice,
                                          style: PrismTextStyles.caption(context),
                                        ),
                                        const SizedBox(height: PrismSpace.xs),
                                        Semantics(
                                          button: true,
                                          toggled: _unfolded,
                                          label: _unfolded ? l10n.duoFold : l10n.duoUnfold,
                                          child: Tooltip(
                                            message: _unfolded ? l10n.duoFold : l10n.duoUnfold,
                                            child: PrismButton(
                                              label: _unfolded ? l10n.duoFold : l10n.duoUnfold,
                                              variant: PrismButtonVariant.tonal,
                                              onPressed: _toggleFold,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: PrismSpace.xs),
                                      ],
                                      if (notes.isNotEmpty) ...<Widget>[
                                        _NoteChips(notes: notes),
                                        const SizedBox(height: PrismSpace.sm),
                                      ],
                                      if (!_duo || !hideSetWallpaperUi) ...<Widget>[
                                        _choices(context),
                                        const SizedBox(height: PrismSpace.sm),
                                      ],
                                      Row(
                                        children: <Widget>[
                                          PrismIconButton(
                                            icon: PrismIcons.close,
                                            tooltip: widget.request == null
                                                ? l10n.wallpaperClosePreview
                                                : l10n.setScreenClose,
                                            size: 48,
                                            onPressed: _close,
                                          ),
                                          if (_effectiveSpatialMapUrl != null && !_duo) ...<Widget>[
                                            const SizedBox(width: PrismSpace.xs),
                                            _SpatialToggle(
                                              on: _spatial,
                                              onChanged: (on) => setState(() => _spatial = on),
                                            ),
                                          ],
                                          if (primary != null) ...<Widget>[
                                            const SizedBox(width: PrismSpace.sm),
                                            Expanded(child: primary),
                                          ],
                                        ],
                                      ),
                                      if (hideSetWallpaperUi && widget.livePhotoAction != null && !_duo) ...<Widget>[
                                        const SizedBox(height: PrismSpace.xxs),
                                        Center(
                                          child: FeatureHint(
                                            id: HintId.livePhoto,
                                            // One quiet prompt at a time: the hint waits while a readability tip shows.
                                            enabled: tip == null,
                                            child: Tooltip(
                                              message: l10n.livePhotoActionTooltip,
                                              child: _QuietButton(
                                                key: const ValueKey<String>('set-screen-live-photo'),
                                                icon: PrismIcons.motionPhotosOn,
                                                label: l10n.livePhotoAction,
                                                onPressed: () => widget.livePhotoAction!(context, _provider),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (widget.request != null && !hideSetWallpaperUi) ...<Widget>[
                                        const SizedBox(height: PrismSpace.xxs),
                                        _RememberCheck(
                                          value: _remember,
                                          onChanged: (value) => setState(() => _remember = value),
                                        ),
                                        if (_canAdjust)
                                          _QuietActions(
                                            busy: _busy,
                                            onAdjust: _adjust,
                                            onPair: _canPair
                                                ? () => _choose(SetWallpaperChoice.pair(targetChanged: _targetChanged))
                                                : null,
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The controls on one card in the theme's surface colour, so they read on any wall and follow the theme.
class _ControlCard extends StatelessWidget {
  const _ControlCard({required this.children, this.maxHeight});

  final List<Widget> children;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    return PrismGlass(
      borderRadius: PrismRadius.xl,
      thickness: 16,
      glassColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.97),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight ?? double.infinity),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(PrismSpace.sm),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.5,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns the tilt parallax on and off. As tall as the close button next to it.
class _SpatialToggle extends StatelessWidget {
  const _SpatialToggle({required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String tooltip = on ? context.l10n.wallpaperSpatialPreviewOff : context.l10n.wallpaperSpatialPreviewOn;
    final Color foreground = on ? scheme.onPrimary : scheme.onSurface;
    void toggle() {
      PrismHaptics.selection();
      onChanged(!on);
    }

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        excludeSemantics: true,
        label: tooltip,
        onTap: toggle,
        child: PressScale(
          child: TextButton.icon(
            onPressed: toggle,
            style: TextButton.styleFrom(
              foregroundColor: foreground,
              backgroundColor: on ? scheme.primary : scheme.onSurface.withValues(alpha: 0.08),
              minimumSize: const Size(48, 48),
              fixedSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
              textStyle: PrismTextStyles.button,
              shape: const StadiumBorder(),
            ),
            icon: const Icon(PrismIcons.viewInAr, size: 20),
            label: Text(context.l10n.wallpaperSpatialPreviewLabel),
          ),
        ),
      ),
    );
  }
}

/// Slides the controls up 16 px and fades them in once, when the screen opens.
class _EnterFromBelow extends StatelessWidget {
  const _EnterFromBelow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: context.motion(PrismDurations.base),
      curve: PrismCurves.enter,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 16 * (1 - value)), child: child),
      ),
      child: child,
    );
  }
}

/// "Remember this choice": the check and its label are one 48 dp target.
class _RememberCheck extends StatelessWidget {
  const _RememberCheck({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    void change(bool next) {
      PrismHaptics.selection();
      onChanged(next);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MergeSemantics(
          child: InkWell(
            borderRadius: BorderRadius.circular(PrismRadius.pill),
            onTap: () => change(!value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Checkbox(
                    value: value,
                    onChanged: (checked) => change(checked ?? false),
                    activeColor: scheme.primary,
                    checkColor: scheme.onPrimary,
                    side: BorderSide(color: scheme.onSurfaceVariant, width: 1.5),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  Flexible(
                    child: Text(
                      l10n.setScreenRemember,
                      style: PrismTextStyles.rowTitle(context).copyWith(color: scheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: context.motion(PrismDurations.fast),
          switchInCurve: PrismCurves.enter,
          switchOutCurve: PrismCurves.enter.flipped,
          child: value
              ? Padding(
                  key: const ValueKey<bool>(true),
                  padding: const EdgeInsets.only(bottom: PrismSpace.xxs),
                  child: Text(
                    l10n.setScreenRememberHint,
                    textAlign: TextAlign.center,
                    style: PrismTextStyles.caption(context),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey<bool>(false)),
        ),
      ],
    );
  }
}

/// The quiet second row: Adjust, and More with the lock screen pair.
class _QuietActions extends StatelessWidget {
  const _QuietActions({required this.busy, required this.onAdjust, required this.onPair});

  final bool busy;
  final VoidCallback onAdjust;

  /// Null hides More, because it holds nothing else.
  final VoidCallback? onPair;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final VoidCallback? pair = onPair;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: PrismSpace.sm,
      children: <Widget>[
        _QuietButton(
          key: const ValueKey<String>('set-screen-adjust'),
          icon: PrismIcons.tune,
          label: l10n.setScreenAdjust,
          loading: busy,
          onPressed: busy ? null : onAdjust,
        ),
        if (pair != null)
          PopupMenuButton<VoidCallback>(
            key: const ValueKey<String>('set-screen-more'),
            tooltip: l10n.setScreenMore,
            enabled: !busy,
            position: PopupMenuPosition.over,
            onSelected: (action) => action(),
            itemBuilder: (context) => <PopupMenuEntry<VoidCallback>>[
              PopupMenuItem<VoidCallback>(
                value: pair,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(PrismIcons.wallpaper, size: 20),
                    const SizedBox(width: PrismSpace.sm),
                    Flexible(child: Text(l10n.setScreenPairLock)),
                  ],
                ),
              ),
            ],
            child: IgnorePointer(
              child: _QuietButton(
                icon: PrismIcons.moreHoriz,
                label: l10n.setScreenMore,
                onPressed: busy ? null : () {},
              ),
            ),
          ),
      ],
    );
  }
}

/// A text button with an icon, in the theme's text colour, at least 48 dp high.
class _QuietButton extends StatelessWidget {
  const _QuietButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final VoidCallback? press = onPressed;
    return TextButton.icon(
      onPressed: press == null
          ? null
          : () {
              PrismHaptics.tap();
              press();
            },
      style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
        textStyle: PrismTextStyles.button,
        shape: const StadiumBorder(),
      ),
      icon: loading ? const PrismLoader(size: 20) : Icon(icon, size: 20),
      label: Text(label),
    );
  }
}

/// Warnings about the wall, such as a low resolution.
class _NoteChips extends StatelessWidget {
  const _NoteChips({required this.notes});

  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: PrismSpace.xs,
      runSpacing: PrismSpace.xxs,
      children: <Widget>[
        for (final String note in notes)
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(PrismRadius.pill),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(PrismIcons.warningAmber, size: 16, color: PrismColors.warning),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(note, style: PrismTextStyles.caption(context).copyWith(color: scheme.onSurface)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Route<T> _previewRoute<T>(BuildContext context, Widget screen) => PageRouteBuilder<T>(
  transitionDuration: context.motion(PrismDurations.base),
  reverseTransitionDuration: context.motion(PrismDurations.fast),
  pageBuilder: (context, animation, secondaryAnimation) => FadeTransition(
    opacity: animation.drive(CurveTween(curve: PrismCurves.enter)),
    child: screen,
  ),
  fullscreenDialog: true,
  opaque: false,
);

class _ComposerCropTween extends Tween<ComposerTransform> {
  _ComposerCropTween({super.end});

  @override
  ComposerTransform lerp(double t) => ComposerTransform(
    dx: ui.lerpDouble(begin!.dx, end!.dx, t)!,
    dy: ui.lerpDouble(begin!.dy, end!.dy, t)!,
    zoom: ui.lerpDouble(begin!.zoom, end!.zoom, t)!,
  );
}

class _ComposerScrimPainter extends CustomPainter {
  const _ComposerScrimPainter({required this.strength, required this.placement, this.subjectMask, this.source});

  final double strength;
  final WallpaperPlacement placement;
  final ui.Image? subjectMask;
  final Size? source;

  @override
  void paint(Canvas canvas, Size size) => paintComposerTopScrim(
    canvas,
    size,
    strength: strength,
    subjectMask: subjectMask,
    wallRect: source == null ? null : PlacementGeometry.filledRect(source!, size, placement),
  );

  @override
  bool shouldRepaint(_ComposerScrimPainter old) =>
      old.strength != strength || old.placement != placement || old.subjectMask != subjectMask || old.source != source;
}

/// Opens the phone preview over the current page, without the set flow. iOS passes [saveAction].
Future<void> pushClockPreview(
  BuildContext context, {
  required String link,
  required bool file,
  String? wallpaperId,
  WallpaperSource? wallpaperSource,
  String? thumbnailUrl,
  Color? tint,
  PreviewSaveAction? saveAction,
  String? spatialMapUrl,
  WallDepthTier? depthTier,
  WallSpatial? spatial,
  void Function(BuildContext context, ImageProvider? preview)? livePhotoAction,
  bool duoReveal = false,
  bool allowDuo = false,
  String? paywallSource,
}) {
  return Navigator.push<void>(
    context,
    _previewRoute<void>(
      context,
      ClockOverlay(
        link: link,
        file: file,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        thumbnailUrl: thumbnailUrl,
        tint: tint,
        saveAction: saveAction,
        spatialMapUrl: spatialMapUrl,
        depthTier: depthTier,
        spatial: spatial,
        livePhotoAction: livePhotoAction,
        duoReveal: duoReveal,
        allowDuo: allowDuo,
        paywallSource: paywallSource,
      ),
    ),
  );
}

Future<void> showDuoPreview(
  BuildContext context, {
  required String link,
  required bool file,
  String? thumbnailUrl,
  String? wallpaperId,
  WallpaperSource? wallpaperSource,
  PreviewSaveAction? saveAction,
  String? paywallSource,
}) => pushClockPreview(
  context,
  link: link,
  file: file,
  thumbnailUrl: thumbnailUrl,
  wallpaperId: wallpaperId,
  wallpaperSource: wallpaperSource,
  saveAction: saveAction,
  duoReveal: true,
  allowDuo: true,
  paywallSource: paywallSource,
);
