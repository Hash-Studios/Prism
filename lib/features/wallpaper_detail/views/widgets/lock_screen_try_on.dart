import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/utils/url_utils.dart';
import 'package:Prism/features/wallpaper_detail/biz/top_third_text_color.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/preview_layers.dart';
import 'package:Prism/logger/logger.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// The user's lock screen over a full-screen wall: the clock and date, in black or white, whichever reads on the top
/// of [thumbnailUrl]. A swipe to the next wall then tries that one on. A picture only: it takes no touches and a
/// screen reader skips it.
class LockScreenTryOn extends StatefulWidget {
  const LockScreenTryOn({super.key, required this.thumbnailUrl, this.tint});

  final String thumbnailUrl;

  /// The colour variation on screen. The clock colour is measured with it.
  final Color? tint;

  @override
  State<LockScreenTryOn> createState() => _LockScreenTryOnState();
}

class _LockScreenTryOnState extends State<LockScreenTryOn> {
  Color _text = PrismColors.onPrimary;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _generation = 0;

  /// The full screen the wall covers, and where the clock is on it.
  LockClockArea? _screen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Size size = MediaQuery.sizeOf(context);
    final LockClockArea? screen = size.isEmpty ? null : lockClockArea(size, MediaQuery.viewPaddingOf(context).top);
    if (screen == _screen && _generation > 0) return;
    _screen = screen;
    _sample();
  }

  @override
  void didUpdateWidget(LockScreenTryOn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thumbnailUrl != widget.thumbnailUrl || oldWidget.tint != widget.tint) _sample();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _detach() {
    final ImageStreamListener? listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _stop() {
    _generation++;
    _detach();
  }

  /// Reads the grid's own thumbnail, which is already on the phone, at 32 px wide.
  void _sample() {
    _stop();
    if (!isValidNetworkUrl(widget.thumbnailUrl)) {
      _text = PrismColors.onPrimary;
      return;
    }
    final int generation = _generation;
    bool samplingSync = true;
    final ImageStream stream = ResizeImage(
      CachedNetworkImageProvider(widget.thumbnailUrl, cacheManager: PrismImageCache.instance),
      width: 32,
    ).resolve(ImageConfiguration.empty);
    final ImageStreamListener listener = ImageStreamListener(
      (ImageInfo info, _) {
        _detach();
        unawaited(_read(info, generation));
      },
      // White over the shade stays.
      onError: (Object error, StackTrace? stackTrace) {
        _detach();
        if (generation == _generation && _text != PrismColors.onPrimary) {
          if (samplingSync) {
            _text = PrismColors.onPrimary;
          } else if (mounted) {
            setState(() => _text = PrismColors.onPrimary);
          }
        }
        logger.w('LockScreenTryOn: no thumbnail to read', error: error, stackTrace: stackTrace);
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
    samplingSync = false;
  }

  Future<void> _read(ImageInfo info, int generation) async {
    final ui.Image image = info.image;
    try {
      final Color color = await textColorForTopThird(image, tint: widget.tint, screen: _screen);
      if (mounted && generation == _generation && color != _text) setState(() => _text = color);
    } finally {
      info.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (_text == PrismColors.onPrimary)
            const Align(
              alignment: Alignment.topCenter,
              child: FractionallySizedBox(heightFactor: lockShadeHeight, widthFactor: 1, child: LockShade()),
            ),
          LockPreviewLayer(textColor: _text),
        ],
      ),
    ),
  );
}
