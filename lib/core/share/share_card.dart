import 'dart:ui' as ui;

import 'package:Prism/core/analytics/events/analytics_enums.dart';
import 'package:Prism/core/wallpaper/duo_reveal_geometry.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_design/prism_design.dart';

/// Fixed export sizes for the images the share sheet can send.
enum ShareCardFormat {
  story(Size(1080, 1920), ShareFormatValue.story),
  post(Size(1080, 1350), ShareFormatValue.post),
  clean(Size(1080, 1920), ShareFormatValue.clean),
  duoReveal(Size(1080, 1920), ShareFormatValue.duoReveal);

  const ShareCardFormat(this.size, this.analytics);

  final Size size;
  final ShareFormatValue analytics;
}

/// What a card shows. Strings arrive already localized, because the card renders outside the app's widget tree.
class ShareCardContent {
  const ShareCardContent({
    required this.imageUrl,
    required this.link,
    required this.brandName,
    this.contextLine,
    this.creator,
    this.creatorLine,
    this.palette = const <Color>[],
    this.duoReveal = false,
    this.contentId = '',
    this.foldedLabel,
    this.unfoldedLabel,
    this.cta,
    this.computerLink,
    this.computerLinkReady,
  });

  /// A display derivative or a local file. Never the original.
  final String imageUrl;
  final String link;
  final String brandName;
  final String? contextLine;

  /// The creator mark for the clean format, for example "@maya".
  final String? creator;

  /// The byline for the story and post formats, for example "by @maya".
  final String? creatorLine;

  /// Up to four stored wall colours, most dominant first.
  final List<Color> palette;
  final bool duoReveal;
  final String contentId;
  final String? foldedLabel;
  final String? unfoldedLabel;
  final String? cta;

  /// The link the Open on computer target shows. Null hides the target.
  final Uri? computerLink;

  /// Independently resolved desktop link so catalogue checks never stall share readiness.
  final Future<Uri?>? computerLinkReady;
}

/// Fixed colours and sizes for the share card. The card is an image that leaves the app, so it does not follow the
/// active theme. The dark gradient is the only chrome: it keeps the text readable over any photo.
abstract final class ShareCardStyle {
  static const Color scrimEnd = Color(0xB8000000);
  static const Color scrimStart = Color(0x00000000);
  static const Color text = Color(0xFFFFFFFF);
  static const double scrimHeight = 620;
  static const double cleanScrimHeight = 360;
  static const double padding = 72;
  static const double logoSize = 96;
  static const double cleanLogoSize = 56;
  static const double dotSize = 32;
  static const int maxDots = 4;
  static const String logoAsset = 'assets/images/prism.webp';
}

/// Branded card: the wallpaper (cover crop) with either a quiet bottom band for logo, context line and link, or, in
/// the clean format, only a small mark in the corner.
class ShareCard extends StatelessWidget {
  const ShareCard({
    required ui.Image this.wallpaper,
    required ui.Image this.logo,
    required this.content,
    this.format = ShareCardFormat.story,
    super.key,
  }) : _wallpaperWidget = null,
       _logoWidget = null;

  /// Live widget preview of the share card rendered directly in the Flutter tree (e.g. inside a [FittedBox]),
  /// avoiding offscreen PNG rasterization and disk I/O until the user explicitly exports.
  const ShareCard.preview({
    required Widget wallpaper,
    required Widget logo,
    required this.content,
    this.format = ShareCardFormat.story,
    super.key,
  }) : wallpaper = null,
       logo = null,
       _wallpaperWidget = wallpaper,
       _logoWidget = logo;

  final ui.Image? wallpaper;
  final ui.Image? logo;
  final Widget? _wallpaperWidget;
  final Widget? _logoWidget;
  final ShareCardContent content;
  final ShareCardFormat format;

  Widget _buildLogo(double size) {
    final Widget? custom = _logoWidget;
    if (custom != null) return SizedBox.square(dimension: size, child: custom);
    return RawImage(image: logo, width: size, height: size, filterQuality: FilterQuality.high);
  }

  @override
  Widget build(BuildContext context) {
    if (format == ShareCardFormat.duoReveal) {
      return _DuoCard(
        wallpaper: wallpaper,
        wallpaperWidget: _wallpaperWidget,
        logoWidget: _buildLogo(72),
        content: content,
      );
    }
    final bool clean = format == ShareCardFormat.clean;
    final Widget wallpaperLayer = _wallpaperWidget ?? RawImage(image: wallpaper, fit: BoxFit.cover);
    return SizedBox.fromSize(
      size: format.size,
      child: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: PrismFonts.sans,
          color: ShareCardStyle.text,
          decoration: TextDecoration.none,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            wallpaperLayer,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: clean ? ShareCardStyle.cleanScrimHeight : ShareCardStyle.scrimHeight,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[ShareCardStyle.scrimStart, ShareCardStyle.scrimEnd],
                  ),
                ),
              ),
            ),
            Positioned(
              left: ShareCardStyle.padding,
              right: ShareCardStyle.padding,
              bottom: ShareCardStyle.padding,
              child: clean
                  ? _CleanMark(logo: _buildLogo(ShareCardStyle.cleanLogoSize), creator: _trimmed(content.creator))
                  : _Band(logo: _buildLogo(ShareCardStyle.logoSize), content: content),
            ),
          ],
        ),
      ),
    );
  }
}

class _DuoCard extends StatelessWidget {
  const _DuoCard({
    required this.wallpaper,
    required this.wallpaperWidget,
    required this.logoWidget,
    required this.content,
  });

  final ui.Image? wallpaper;
  final Widget? wallpaperWidget;
  final Widget logoWidget;
  final ShareCardContent content;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: ShareCardFormat.duoReveal.size,
    child: ColoredBox(
      color: const Color(0xFF141416),
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: PrismFonts.sans, color: ShareCardStyle.text, fontSize: 36),
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            children: <Widget>[
              Expanded(
                flex: 6,
                child: _DuoPanel(
                  image: wallpaper,
                  wallpaperWidget: wallpaperWidget,
                  unfolded: false,
                  label: content.foldedLabel,
                ),
              ),
              const SizedBox(height: 32),
              Expanded(
                flex: 5,
                child: _DuoPanel(
                  image: wallpaper,
                  wallpaperWidget: wallpaperWidget,
                  unfolded: true,
                  label: content.unfoldedLabel,
                ),
              ),
              const SizedBox(height: 40),
              Row(
                children: <Widget>[
                  logoWidget,
                  const SizedBox(width: 24),
                  Expanded(
                    child: Text(
                      content.cta ?? content.brandName,
                      style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                content.link.replaceFirst(RegExp('^https?://'), ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 28),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DuoPanel extends StatelessWidget {
  const _DuoPanel({required this.image, required this.wallpaperWidget, required this.unfolded, required this.label});

  final ui.Image? image;
  final Widget? wallpaperWidget;
  final bool unfolded;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ui.Image? decoded = image;
    final double aspectRatio;
    final Widget content;
    if (decoded != null) {
      final Rect source = DuoRevealGeometry.sourceRect(
        Size(decoded.width.toDouble(), decoded.height.toDouble()),
        unfolded: unfolded,
      );
      aspectRatio = source.width / source.height;
      content = CustomPaint(
        key: ValueKey<String>(unfolded ? 'duo-share-unfolded' : 'duo-share-folded'),
        painter: _DuoImagePainter(decoded, source),
      );
    } else {
      aspectRatio = unfolded ? 1.0 : 9 / 19.5;
      content = SizedBox.expand(
        key: ValueKey<String>(unfolded ? 'duo-share-unfolded' : 'duo-share-folded'),
        child: wallpaperWidget ?? const SizedBox.expand(),
      );
    }
    return Column(
      children: <Widget>[
        if (label != null) ...<Widget>[Text(label!), const SizedBox(height: 20)],
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: ClipRRect(borderRadius: BorderRadius.circular(28), child: content),
            ),
          ),
        ),
      ],
    );
  }
}

class _DuoImagePainter extends CustomPainter {
  const _DuoImagePainter(this.image, this.source);
  final ui.Image image;
  final Rect source;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawImageRect(image, source, Offset.zero & size, Paint()..filterQuality = FilterQuality.high);

  @override
  bool shouldRepaint(_DuoImagePainter oldDelegate) => oldDelegate.image != image || oldDelegate.source != source;
}

String? _trimmed(String? value) {
  final String? trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

class _Band extends StatelessWidget {
  const _Band({required this.logo, required this.content});

  final Widget logo;
  final ShareCardContent content;

  @override
  Widget build(BuildContext context) {
    final String? line = _trimmed(content.contextLine);
    final String? byline = _trimmed(content.creatorLine);
    final String shownLink = content.link.replaceFirst(RegExp('^https?://'), '');
    final List<Color> dots = content.palette.take(ShareCardStyle.maxDots).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            logo,
            const SizedBox(width: 24),
            Expanded(
              child: Text(
                content.brandName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w700),
              ),
            ),
            for (final (int index, Color dot) in dots.indexed)
              Padding(
                key: ValueKey<String>('share-card-dot-$index'),
                padding: const EdgeInsets.only(left: 12),
                child: SizedBox.square(
                  dimension: ShareCardStyle.dotSize,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                      border: Border.all(color: ShareCardStyle.text.withValues(alpha: 0.6), width: 3),
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (final String text in <String>[?line, ?byline]) ...<Widget>[
          const SizedBox(height: 20),
          Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 44)),
        ],
        const SizedBox(height: 12),
        Text(
          shownLink,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 40, color: ShareCardStyle.text.withValues(alpha: 0.7)),
        ),
      ],
    );
  }
}

class _CleanMark extends StatelessWidget {
  const _CleanMark({required this.logo, required this.creator});

  final Widget logo;
  final String? creator;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        logo,
        if (creator case final String handle) ...<Widget>[
          const SizedBox(width: 20),
          Flexible(
            child: Text(
              handle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
  }
}
