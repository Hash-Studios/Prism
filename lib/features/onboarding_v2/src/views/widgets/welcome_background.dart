import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_assets.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// The welcome art, cropped to fill. [imageScale] is an extra zoom on top of the crop.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key, required this.assetPath, this.imageScale = 1.0});

  final String assetPath;
  final double imageScale;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: OnboardingAssets.fallbackFill),
        Positioned.fill(
          child: Transform.scale(
            scale: imageScale,
            child: Image.asset(
              assetPath,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}

/// The welcome art with a slow settle from a slight zoom on mount. It fades out once [visible] turns false, so the
/// later steps sit on the themed page background.
class WelcomeBackground extends StatefulWidget {
  const WelcomeBackground({super.key, required this.visible, this.wallpaperUrl = ''});

  final bool visible;

  /// A shared wallpaper that waits behind sign-in. It covers the art once it loads. Empty shows the art only.
  final String wallpaperUrl;

  /// How long the welcome art takes to settle from a slight zoom.
  static const Duration revealDuration = Duration(seconds: 2);

  @override
  State<WelcomeBackground> createState() => _WelcomeBackgroundState();
}

class _WelcomeBackgroundState extends State<WelcomeBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(vsync: this, duration: WelcomeBackground.revealDuration);
  late final Animation<double> _scale = Tween<double>(
    begin: 1.12,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _reveal, curve: PrismCurves.enter));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _reveal.value = 1;
    } else if (!_reveal.isAnimating && _reveal.value == 0) {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        duration: context.motion(PrismDurations.base),
        curve: PrismCurves.exit,
        opacity: widget.visible ? 1 : 0,
        child: ScaleTransition(
          scale: _scale,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const WelcomeArt(assetPath: OnboardingAssets.wallpaperPrimary),
              if (widget.wallpaperUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: widget.wallpaperUrl,
                  cacheManager: PrismFullImageCache.instance,
                  fit: BoxFit.cover,
                  fadeInDuration: context.motion(PrismDurations.base),
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
