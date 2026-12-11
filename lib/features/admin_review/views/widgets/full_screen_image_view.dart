import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// A full-screen wallpaper with pinch zoom to 5x and double-tap to zoom in and out.
@RoutePage(name: 'FullScreenImageRoute')
class FullScreenImageView extends StatefulWidget {
  const FullScreenImageView({super.key, required this.imageUrl});

  final String imageUrl;

  static Future<void> show(BuildContext context, String imageUrl) {
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FullScreenImageView(imageUrl: imageUrl)));
  }

  @override
  State<FullScreenImageView> createState() => _FullScreenImageViewState();
}

class _FullScreenImageViewState extends State<FullScreenImageView> {
  static const double _doubleTapScale = 2.5;

  final TransformationController _transform = TransformationController();
  Offset _tapPosition = Offset.zero;
  int _attempt = 0;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
      return;
    }
    final Offset p = _tapPosition;
    _transform.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (_doubleTapScale - 1), -p.dy * (_doubleTapScale - 1), 0, 1)
      ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          GestureDetector(
            onDoubleTapDown: (TapDownDetails d) => _tapPosition = d.localPosition,
            onDoubleTap: _toggleZoom,
            child: InteractiveViewer(
              transformationController: _transform,
              maxScale: 5,
              child: Center(
                child: Semantics(
                  image: true,
                  label: context.l10n.adminWallpaperFullScreen,
                  child: CachedNetworkImage(
                    key: ValueKey<int>(_attempt),
                    imageUrl: widget.imageUrl,
                    cacheManager: PrismFullImageCache.instance,
                    fit: BoxFit.contain,
                    placeholder: (_, _) => const Center(
                      child: AspectRatio(
                        aspectRatio: 9 / 16,
                        child: PrismSkeleton(child: PrismBone(height: double.infinity, radius: 0)),
                      ),
                    ),
                    errorWidget: (_, _, _) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.broken_image_outlined, color: Colors.white, size: 48),
                          const SizedBox(height: PrismSpace.sm),
                          Text(
                            context.l10n.adminCouldNotLoadWallpaper,
                            style: PrismTextStyles.body(context).copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: PrismSpace.sm),
                          PrismButton(
                            label: context.l10n.adminTryAgain,
                            variant: PrismButtonVariant.tonal,
                            size: PrismButtonSize.compact,
                            onPressed: () => setState(() => _attempt++),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(PrismSpace.xs),
              child: Align(
                alignment: Alignment.topLeft,
                child: PrismIconButton(
                  icon: Icons.close_rounded,
                  tooltip: context.l10n.adminClose,
                  onImage: true,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
