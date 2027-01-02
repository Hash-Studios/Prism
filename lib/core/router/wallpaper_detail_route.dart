import 'dart:ui' show lerpDouble;

import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/cupertino.dart' as cupertino;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker, TickerCallback;

/// Matches [CustomRouteBuilder] without depending on the generated detail route or its arguments.
Route<T> wallpaperDetailRouteBuilder<T>(BuildContext context, Widget child, AutoRoutePage<T> page) =>
    _WallpaperDetailPageRoute<T>(
      page: page,
      child: child,
      isIOS: defaultTargetPlatform == TargetPlatform.iOS,
      duration: context.motion(wallpaperDetailZoomDuration),
    );

/// How long the card takes to grow out of its tile, and to shrink back. Long enough to read the growth.
const Duration wallpaperDetailZoomDuration = Duration(milliseconds: 300);

/// The card Hero flies, and the page grows, on this curve. Sharing it keeps the page under the picture. It is the
/// Pinterest closeup's shape (fast start, long settle), stretched over [wallpaperDetailZoomDuration].
const Curve _zoomCurve = Cubic(0.45, 0.3, 0.1, 1);

/// Going back, the card Hero flies home on the flipped curve, so the page shrinks with the same timing it grew with.
const Curve _zoomOutCurve = FlippedCurve(_zoomCurve);

/// Over a zoom the page fades in on this part of the card's travel, so at first only the picture grows out of the tile.
/// Going back it fades out on the same part, before the picture lands.
const Interval _zoomPageFade = Interval(0.4, 1);

/// How dark the page behind gets while the detail grows over it.
const double _zoomDim = 0.3;

/// How small the page behind gets, around the tile, while the detail grows over it.
const double _zoomBack = 0.94;

/// A straight path for every wallpaper Hero. A tile's Hero sets the path of the flight home, and the page shrinks
/// along a straight line, so a tile that kept the app's arc would leave the picture off the page.
RectTween wallpaperHeroRectTween(Rect? begin, Rect? end) => RectTween(begin: begin, end: end);

/// Where a page grows from and the card it grows into, in the coordinates of each route's page.
typedef _Zoom = ({Rect source, Rect target});

/// Where [hero] sits on the page of [route], without the route's transitions, as the Hero measures it.
Rect? _rectOn(ModalRoute<dynamic>? route, BuildContext hero) {
  final RenderObject? page = route?.subtreeContext?.findRenderObject();
  final RenderObject? box = hero.findRenderObject();
  if (page == null || box is! RenderBox || !box.hasSize) return null;
  return MatrixUtils.transformRect(box.getTransformTo(page), Offset.zero & box.size);
}

/// The image a tile's Hero shows. The same provider finds the tile's decoded pixels in the image cache.
ImageProvider? _pictureIn(BuildContext hero) {
  ImageProvider? picture;
  void visit(Element element) {
    if (picture != null) return;
    final Widget widget = element.widget;
    if (widget is Image) {
      picture = widget.image;
    } else {
      element.visitChildren(visit);
    }
  }

  // The flight builds its shuttle inside a build, where visitChildElements asserts. A pushed-from Hero keeps its
  // children for the whole flight, so they are safe to read.
  (hero as Element).visitChildren(visit);
  return picture;
}

/// The Hero for the wallpaper card on the detail screen. When a tile opens the detail, or the detail goes back to its
/// tile, the flight tells the detail route where the tile and the card are. The route then grows the whole page out of
/// the tile with the picture, and shrinks it back the same way, as on the Pinterest closeup. Without a flight (reduce
/// motion, a deep link, a card that changed wallpaper) nothing changes.
class WallpaperDetailHero extends StatelessWidget {
  const WallpaperDetailHero({super.key, required this.tag, required this.radius, this.topRadius, required this.image});

  final Object tag;

  /// Corner radius of the card. A flight widens it from a grid tile's radius.
  final double radius;

  /// The radius of the top corners, when it differs: a card that reaches the top of the screen has none.
  final double? topRadius;
  final Widget image;

  BorderRadius get _corners =>
      BorderRadius.vertical(top: Radius.circular(topRadius ?? radius), bottom: Radius.circular(radius));

  @override
  Widget build(BuildContext context) {
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final _WallpaperDetailPageRoute<Object?>? detailRoute = route is _WallpaperDetailPageRoute<Object?> ? route : null;
    // The card decodes its own copy of the picture, which takes a few frames. Until it fades in, the tile's decoded
    // picture shows under it. Read when built: the flight finds it, and the card builds again when the flight lands.
    Widget picture() {
      final ({Object tag, ImageProvider picture})? tile = detailRoute?._tilePicture;
      if (tile == null || tile.tag != tag) return image;
      return Stack(
        fit: StackFit.expand,
        children: [
          Image(image: tile.picture, fit: BoxFit.cover, excludeFromSemantics: true),
          image,
        ],
      );
    }

    return Hero(
      tag: tag,
      curve: _zoomCurve,
      // A straight path, so the page can follow the same rectangle.
      createRectTween: wallpaperHeroRectTween,
      flightShuttleBuilder: (_, animation, direction, fromHero, toHero) {
        if (direction == HeroFlightDirection.push) {
          detailRoute?._startZoom(tile: fromHero, card: toHero, out: false, tag: tag);
        } else {
          detailRoute?._startZoom(tile: toHero, card: fromHero, out: true, tag: tag);
        }
        // The picture fills the flight, so it morphs between the tile and the card.
        return AnimatedBuilder(
          animation: animation,
          child: picture(),
          builder: (_, child) => ClipRRect(
            borderRadius: BorderRadius.lerp(BorderRadius.circular(PrismRadius.tile), _corners, animation.value)!,
            child: child,
          ),
        );
      },
      child: ClipRRect(
        borderRadius: _corners,
        child: Builder(builder: (_) => picture()),
      ),
    );
  }
}

/// The Material mixin only makes the route a type that auto_route's Android pages agree to transition to, so they take
/// [delegatedTransition]. This class overrides the mixin's timing and transitions.
class _WallpaperDetailPageRoute<T> extends PageRoute<T> with MaterialRouteTransitionMixin<T> {
  _WallpaperDetailPageRoute({
    required AutoRoutePage<T> page,
    required this.child,
    required this.isIOS,
    required this.duration,
  }) : super(settings: page, fullscreenDialog: page.fullscreenDialog, allowSnapshotting: page.allowSnapshotting);

  final Widget child;
  final bool isIOS;
  final Duration duration;

  @override
  Widget buildContent(BuildContext context) => child;

  @override
  Duration get transitionDuration => duration;

  @override
  Duration get reverseTransitionDuration => duration;

  /// The frame that builds the detail page can be slow. Its time does not count, so the zoom never ends in one frame.
  @override
  AnimationController createAnimationController() => _FirstStepAnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: _FirstStepVsync(navigator!),
  );

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get opaque => _page.opaque;

  /// Only an opaque, ordinary page slides the detail away. Sheets are non-opaque page routes and dialogs cover it.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute && nextRoute.opaque && !nextRoute.fullscreenDialog;

  /// Whether the opening finished. A back before that reverses the fade instead of sliding.
  bool _hasEntered = false;

  /// Set when the card Hero starts a flight in or home, cleared when the transition settles.
  _Zoom? _zoom;

  /// Whether [_zoom] came from a flight home. A back that turns an opening around keeps the opening's curve.
  bool _zoomingOut = false;

  /// The picture on the tile the card last flew from or to, with that card's Hero tag. A card with another tag, as after
  /// a swipe to another wall, never shows it.
  ({Object tag, ImageProvider picture})? _tilePicture;

  /// The route under this one. Its page holds the tile, and it zooms with the card.
  ModalRoute<dynamic>? _behind;

  AutoRoutePage<T> get _page => settings as AutoRoutePage<T>;

  @override
  void install() {
    super.install();
    _page.routeData.setAnimation(animation);
    controller!.addStatusListener((status) {
      if (status == AnimationStatus.completed) _hasEntered = true;
    });
    animation!.addStatusListener((status) {
      if (status.isAnimating) return;
      _zoom = null;
      _zoomingOut = false;
    });
  }

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    _behind = previousRoute is ModalRoute<dynamic> ? previousRoute : null;
    super.didChangePrevious(previousRoute);
  }

  /// Keeps the tile's picture, and measures the tile and the card the way the Hero does, each on its own page.
  void _startZoom({required BuildContext tile, required BuildContext card, required bool out, required Object tag}) {
    if (_tilePicture?.tag != tag) {
      final ImageProvider? picture = _pictureIn(tile);
      _tilePicture = picture == null ? null : (tag: tag, picture: picture);
    }
    final Rect? source = _rectOn(_behind, tile);
    final Rect? target = _rectOn(this, card);
    if (source == null || target == null || source.isEmpty || !source.isFinite || target.isEmpty || !target.isFinite) {
      return;
    }
    _zoom = (source: source, target: target);
    _zoomingOut = out;
  }

  /// The zoom to show now. A swipe back and reduce motion never zoom.
  _Zoom? _zoomFor(BuildContext context) => context.reduceMotion || popGestureInProgress ? null : _zoom;

  Curve get _curve => _zoomingOut ? _zoomOutCurve : _zoomCurve;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => _zoomBehind;

  /// Steps the page behind back around its tile while the card grows out of it, so the tile visibly leaves its
  /// neighbours. They shrink to [_zoomBack] over the page colour and dim under the scrim, then come back as the card
  /// shrinks home.
  Widget _zoomBehind(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    final _Zoom? zoom = _zoomFor(context);
    Matrix4 transform = Matrix4.identity();
    if (zoom != null) {
      final double scale = lerpDouble(1, _zoomBack, _curve.transform(secondaryAnimation.value))!;
      final Offset shift = zoom.source.center * (1 - scale);
      transform = Matrix4.translationValues(shift.dx, shift.dy, 0)..scaleByDouble(scale, scale, 1, 1);
    }

    Widget content = child ?? const SizedBox.shrink();
    if (isIOS) {
      // Delegation replaces Cupertino's secondary transition. Restore its native parallax for a back that slides
      // natively. An opening without a tile fades in over a page that stays still.
      final bool slidingBack =
          popGestureInProgress || (_hasEntered && secondaryAnimation.status == AnimationStatus.reverse);
      content = cupertino.CupertinoPageTransition(
        primaryRouteAnimation: kAlwaysCompleteAnimation,
        secondaryRouteAnimation: zoom == null && slidingBack && !context.reduceMotion
            ? secondaryAnimation
            : kAlwaysDismissedAnimation,
        linearTransition: popGestureInProgress,
        child: content,
      );
    }
    // The page shrinks off the screen edges. Paint the page colour there, so the edges never show the black root.
    // Transparent without a zoom, and always present, so the page behind is never re-parented.
    return ColoredBox(
      color: zoom == null ? Colors.transparent : Theme.of(context).scaffoldBackgroundColor,
      child: Transform(transform: transform, child: content),
    );
  }

  @override
  bool get popGestureEnabled {
    if (!super.popGestureEnabled) return false;
    final router = _page.routeData.router;
    return router.isTopMost || !router.topMostRouter().canPop(ignoreParentRoutes: true, ignorePagelessRoutes: true);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final bool reduceMotion = context.reduceMotion;
    // Back shrinks the page into its tile. A swipe, or a back with no tile to go to, slides natively.
    final bool returning =
        isIOS &&
        (popGestureInProgress || (_hasEntered && animation.status == AnimationStatus.reverse && _zoom == null));
    final _Zoom? zoom = returning ? null : _zoomFor(context);
    // One widget shape for every case, so the page is never re-parented when a zoom ends.
    final Widget body = _DetailTransition(
      animation: animation,
      zoom: zoom,
      curve: _curve,
      fade: zoom != null || reduceMotion || returning ? kAlwaysCompleteAnimation : animation,
      child: child,
    );
    if (!isIOS) return body;

    // Keep Flutter's native edge detector in the tree, but suppress its lateral entry motion.
    // The real route animation still drives Hero flights. Back swipes use the native slide.
    return cupertino.CupertinoRouteTransitionMixin.buildPageTransitions<T>(
      this,
      context,
      returning && !reduceMotion ? animation : kAlwaysCompleteAnimation,
      reduceMotion ? kAlwaysDismissedAnimation : secondaryAnimation,
      body,
    );
  }
}

/// Gives each run of a ticker at most one 60 Hz frame of time for its first step, then real time.
class _FirstStepVsync implements TickerProvider {
  _FirstStepVsync(this._vsync);

  final TickerProvider _vsync;
  Duration? skipped;

  static const Duration _maxFirstStep = Duration(microseconds: 16667);

  @override
  Ticker createTicker(TickerCallback onTick) {
    return _vsync.createTicker((Duration elapsed) {
      if (elapsed == Duration.zero) {
        skipped = null;
      } else {
        skipped ??= elapsed > _maxFirstStep ? elapsed - _maxFirstStep : Duration.zero;
      }
      onTick(elapsed - (skipped ?? Duration.zero));
    });
  }
}

/// Every simulation starts by stopping the controller. Reset here, not on a zero elapsed tick: a ticker started
/// during a frame can deliver a nonzero first tick, including when it starts muted.
class _FirstStepAnimationController extends AnimationController {
  _FirstStepAnimationController({
    required _FirstStepVsync vsync,
    required super.duration,
    super.reverseDuration,
    super.debugLabel,
  }) : _vsync = vsync,
       super(vsync: vsync);

  final _FirstStepVsync _vsync;

  @override
  void stop({bool canceled = true}) {
    _vsync.skipped = null;
    super.stop(canceled: canceled);
  }
}

/// Fades the page in or, when the card Hero flies between a tile and the card, grows the page out of that tile or
/// shrinks it back, fading it in late in the growth (and out early in the shrink) so the picture leads. The page scales
/// and moves with the flight's left edge, top edge and width, so its card sits under the flying picture, and shows
/// through a rounded window between the tile and the screen while the page behind dims.
/// Without a zoom every transform here is the identity.
class _DetailTransition extends AnimatedWidget {
  const _DetailTransition({
    required Animation<double> animation,
    required this.zoom,
    required this.curve,
    required this.fade,
    required this.child,
  }) : super(listenable: animation);

  final _Zoom? zoom;

  /// The card Hero's curve for this flight.
  final Curve curve;
  final Animation<double> fade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Animation<double> routeAnimation = listenable as Animation<double>;
    final _Zoom? zoom = this.zoom;
    final bool settled = zoom == null && !routeAnimation.status.isAnimating;
    final double t = zoom == null ? 1 : curve.transform(routeAnimation.value);
    final bool blockBackground = !settled;
    final Color scrimColor = zoom == null
        ? Colors.transparent
        : Theme.of(context).colorScheme.scrim.withValues(alpha: _zoomDim * t);
    final Rect? screen = zoom == null ? null : Offset.zero & MediaQuery.sizeOf(context);
    final Rect? card = zoom == null ? null : Rect.lerp(zoom.source, zoom.target, t)!;
    final double scale = zoom == null ? 1 : card!.width / zoom.target.width;
    final Rect? window = zoom == null ? null : Rect.lerp(zoom.source, screen, t)!;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep taps off the page behind for both the zoom and its fade fallback, including while the route pops.
        IgnorePointer(
          ignoring: !blockBackground,
          child: ColoredBox(color: scrimColor),
        ),
        ClipRRect(
          clipper: zoom == null
              ? null
              : _WindowClipper(RRect.fromRectAndRadius(window!, Radius.circular(lerpDouble(PrismRadius.tile, 0, t)!))),
          clipBehavior: zoom == null ? Clip.none : Clip.antiAlias,
          child: Transform.translate(
            offset: zoom == null ? Offset.zero : card!.topLeft - zoom.target.topLeft * scale,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: PrismEased(
                animation: fade,
                builder: (eased) => FadeTransition(
                  opacity: zoom == null ? eased : AlwaysStoppedAnimation<double>(_zoomPageFade.transform(t)),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WindowClipper extends CustomClipper<RRect> {
  const _WindowClipper(this.window);

  final RRect window;

  @override
  RRect getClip(Size size) => window;

  @override
  bool shouldReclip(_WindowClipper oldClipper) => oldClipper.window != window;
}
