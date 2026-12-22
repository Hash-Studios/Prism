import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/glint/glint_state.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/wallpaper_position/biz/bloc/wallpaper_position_bloc.j.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/features/wallpaper_position/views/widgets/placement_panel.dart';
import 'package:Prism/features/wallpaper_position/views/widgets/placement_preview.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Pan, zoom, fit and dim a wallpaper before it is set.
/// Pops with a [StudioResult]: the wall rendered as placed, or a request for the system editor.
@RoutePage()
class WallpaperPositionScreen extends StatelessWidget {
  const WallpaperPositionScreen({super.key, required this.imageUrl, this.thumbnailUrl, this.entryPoint});

  final String imageUrl;
  final String? thumbnailUrl;

  /// The screen the user came from, for analytics.
  final String? entryPoint;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<WallpaperPositionBloc>(
      create: (_) => getIt<WallpaperPositionBloc>()
        ..add(WallpaperPositionEvent.started(imageUrl: imageUrl, thumbnailUrl: thumbnailUrl, entryPoint: entryPoint)),
      child: _WallpaperPositionView(imageUrl: imageUrl, thumbnailUrl: thumbnailUrl, entryPoint: entryPoint),
    );
  }
}

class _WallpaperPositionView extends StatefulWidget {
  const _WallpaperPositionView({required this.imageUrl, required this.thumbnailUrl, required this.entryPoint});

  final String imageUrl;
  final String? thumbnailUrl;
  final String? entryPoint;

  @override
  State<_WallpaperPositionView> createState() => _WallpaperPositionViewState();
}

class _WallpaperPositionViewState extends State<_WallpaperPositionView> {
  final TransformationController _controller = TransformationController();
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  WallpaperPositionBloc? _bloc;
  WallpaperPositionResultValue? _sessionResult;

  /// The last tokens the listener acted on. A render error keeps the earlier [PlacedWallpaper],
  /// so the token tells the two cases apart.
  int _handledPlacedToken = 0;
  int _handledRenderErrorToken = 0;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _dwell.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bloc = context.read<WallpaperPositionBloc>();
  }

  @override
  void dispose() {
    final int durationMs = _dwell.finish();
    _dwell.dispose();
    final WallpaperPositionBloc? bloc = _bloc;
    if (bloc != null) {
      final WallpaperPositionState state = bloc.state;
      final WallpaperPlacement placement = state.placement;
      final bool isDefaultPlacement =
          placement.fit == PlacementFit.fill &&
          placement.dx == 0 &&
          placement.dy == 0 &&
          placement.zoom == 1 &&
          placement.dim == 0;
      final WallpaperPositionResultValue result =
          _sessionResult ??
          (state.status == WallpaperPositionStatus.failed
              ? WallpaperPositionResultValue.failed
              : bloc.resetCount > 0 && isDefaultPlacement
              ? WallpaperPositionResultValue.reset
              : WallpaperPositionResultValue.cancelled);
      unawaited(
        analytics.track(
          WallpaperPositionSessionEvent(
            source: widget.entryPoint ?? 'unknown',
            durationMs: durationMs,
            adjusted: bloc.everAdjusted || !isDefaultPlacement,
            zoomed: bloc.everZoomed || placement.zoom != 1,
            panned: bloc.everPanned || placement.dx != 0 || placement.dy != 0,
            result: result,
            fit: placement.fit.name,
            resetCount: bloc.resetCount,
            loadMs: bloc.lastLoadMs,
            renderMs: bloc.lastRenderMs,
          ),
        ),
      );
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Size screen = MediaQuery.sizeOf(context);
    final double statusBarInset = MediaQuery.viewPaddingOf(context).top;
    return BlocConsumer<WallpaperPositionBloc, WallpaperPositionState>(
      listenWhen: (previous, current) =>
          previous.placedToken != current.placedToken || previous.renderErrorToken != current.renderErrorToken,
      listener: (context, state) {
        if (state.placedToken != _handledPlacedToken) {
          _handledPlacedToken = state.placedToken;
          final PlacedWallpaper? placed = state.placed;
          if (placed != null) {
            _sessionResult = WallpaperPositionResultValue.applied;
            Navigator.of(context).pop<StudioResult>(placed);
          }
        }
        if (state.renderErrorToken != _handledRenderErrorToken) {
          _handledRenderErrorToken = state.renderErrorToken;
          toasts.error(context.l10n.wallpaperGenericError);
        }
      },
      builder: (context, state) {
        final WallpaperPositionBloc bloc = context.read<WallpaperPositionBloc>();
        final PlacementSource? source = state.source;
        return Scaffold(
          backgroundColor: theme.colorScheme.surface,
          appBar: AppBar(
            backgroundColor: theme.colorScheme.surface,
            title: Text(context.l10n.setScreenAdjust, style: PrismTextStyles.screenTitle(context)),
          ),
          body: switch (state.status) {
            WallpaperPositionStatus.loading => _buildLoadingBody(context, state, screen, bloc),
            WallpaperPositionStatus.failed => GlintState(
              kind: GlintStateKind.error,
              title: context.l10n.wallpaperOpenError,
              body: context.l10n.wallpaperCheckConnection,
              actionLabel: context.l10n.wallpaperTryAgain,
              onAction: () => bloc.add(
                WallpaperPositionEvent.started(
                  imageUrl: widget.imageUrl,
                  thumbnailUrl: widget.thumbnailUrl,
                  entryPoint: widget.entryPoint,
                ),
              ),
            ),
            WallpaperPositionStatus.ready || WallpaperPositionStatus.rendering => Column(
              children: <Widget>[
                _PreviewModeToggle(
                  mode: state.placement.previewMode,
                  onChanged: (mode) => bloc.add(WallpaperPositionEvent.previewModeChanged(mode)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: PrismSpace.xs),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: screen.width / screen.height,
                        child: PlacementPreview(
                          source: source!,
                          placement: state.placement,
                          syncToken: state.syncToken,
                          controller: _controller,
                          statusBarInset: statusBarInset,
                          onMoved: (dx, dy, zoom) => bloc.add(WallpaperPositionEvent.moved(dx: dx, dy: dy, zoom: zoom)),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                  child: Text(context.l10n.wallpaperPositionApproximate, style: PrismTextStyles.caption(context)),
                ),
                PlacementPanel(
                  placement: state.placement,
                  busy: state.status == WallpaperPositionStatus.rendering,
                  onFit: (fit) => bloc.add(WallpaperPositionEvent.fitChanged(fit)),
                  onDim: (dim) => bloc.add(WallpaperPositionEvent.dimChanged(dim)),
                  onReset: () => bloc.add(const WallpaperPositionEvent.resetRequested()),
                  onDone: () async {
                    if (!await requireSignedInAction(context) || !context.mounted) return;
                    bloc.add(
                      WallpaperPositionEvent.doneRequested(
                        outputSize: MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context),
                      ),
                    );
                  },
                  onSystemEditor: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                      ? () async {
                          if (!await requireSignedInAction(context) || !context.mounted) return;
                          _sessionResult = WallpaperPositionResultValue.systemEditor;
                          Navigator.of(context).pop<StudioResult>(const SystemEditorRequested());
                        }
                      : null,
                ),
              ],
            ),
          },
        );
      },
    );
  }

  Widget _buildLoadingBody(
    BuildContext context,
    WallpaperPositionState state,
    Size screen,
    WallpaperPositionBloc bloc,
  ) {
    final String thumb = widget.thumbnailUrl?.trim() ?? '';
    if (thumb.isEmpty) {
      return GlintState(kind: GlintStateKind.loading, title: context.l10n.wallpaperLoadingWallpaper);
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      children: <Widget>[
        _PreviewModeToggle(
          mode: state.placement.previewMode,
          onChanged: (mode) => bloc.add(WallpaperPositionEvent.previewModeChanged(mode)),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: PrismSpace.xs),
            child: Center(
              child: AspectRatio(
                aspectRatio: screen.width / screen.height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      border: Border.all(color: scheme.secondary.withValues(alpha: 0.3)),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        _ThumbnailPreviewImage(key: const ValueKey<String>('position-thumbnail-preview'), url: thumb),
                        Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(PrismSpace.sm),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(PrismSpace.xs),
                                child: PrismSpinner(size: 16),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: PrismSpace.xs),
          child: Text(context.l10n.wallpaperPositionApproximate, style: PrismTextStyles.caption(context)),
        ),
        PlacementPanel(
          placement: state.placement,
          busy: true,
          onFit: (fit) => bloc.add(WallpaperPositionEvent.fitChanged(fit)),
          onDim: (dim) => bloc.add(WallpaperPositionEvent.dimChanged(dim)),
          onReset: () => bloc.add(const WallpaperPositionEvent.resetRequested()),
          onDone: () {},
          onSystemEditor: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
              ? () async {
                  if (!await requireSignedInAction(context) || !context.mounted) return;
                  _sessionResult = WallpaperPositionResultValue.systemEditor;
                  Navigator.of(context).pop<StudioResult>(const SystemEditorRequested());
                }
              : null,
        ),
      ],
    );
  }
}

class _ThumbnailPreviewImage extends StatelessWidget {
  const _ThumbnailPreviewImage({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final int decodeWidth = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round().clamp(
      256,
      1080,
    );
    final bool isLocal = url.startsWith('/') || url.startsWith('file:');
    if (isLocal) {
      final Uri? uri = Uri.tryParse(url);
      final String filePath = uri?.scheme == 'file' ? uri!.toFilePath() : url;
      return Image.file(
        File(filePath),
        cacheWidth: decodeWidth,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      cacheManager: PrismImageCache.instance,
      memCacheWidth: decodeWidth,
      fit: BoxFit.cover,
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

class _PreviewModeToggle extends StatelessWidget {
  const _PreviewModeToggle({required this.mode, required this.onChanged});

  final PlacementPreviewMode mode;
  final ValueChanged<PlacementPreviewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(PrismSpace.xl, PrismSpace.xs, PrismSpace.xl, 0),
      child: PrismSegmented<PlacementPreviewMode>(
        values: PlacementPreviewMode.values,
        selected: mode,
        labelOf: (value) =>
            value == PlacementPreviewMode.lock ? context.l10n.wallpaperPreviewLock : context.l10n.wallpaperPreviewHome,
        onChanged: onChanged,
      ),
    );
  }
}
