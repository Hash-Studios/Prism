import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/crop_spec.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/crop_frame_view.dart';
import 'package:Prism/features/watch_set/domain/entities/watch_format.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// The editor's crop frame on the watch aspect, with the watch screen drawn in it. Pops with the kept crop.
class WatchCropPage extends StatefulWidget {
  const WatchCropPage({
    super.key,
    required this.image,
    required this.initial,
    required this.smart,
    required this.format,
  });

  final ui.Image image;
  final CropSpec initial;

  /// What Reset goes back to.
  final CropSpec smart;
  final WatchFormat format;

  @override
  State<WatchCropPage> createState() => _WatchCropPageState();
}

class _WatchCropPageState extends State<WatchCropPage> {
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  late CropSpec _crop = widget.initial;
  int _resetCount = 0;
  bool _confirmed = false;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _dwell.start();
  }

  @override
  void dispose() {
    final int durationMs = _dwell.finish();
    _dwell.dispose();
    final String result = !_confirmed ? 'cancelled' : (_crop.hasSameOutput(widget.initial) ? 'unchanged' : 'adjusted');
    unawaited(
      analytics.track(
        WatchCropSessionEvent(
          watchType: widget.format,
          durationMs: durationMs,
          result: result,
          resetCount: _resetCount,
        ),
      ),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final WatchMask mask = WatchMask(widget.format.shape);
    return PrismPage(
      title: l10n.watchCropTitle,
      actions: <Widget>[
        PrismButton(
          label: l10n.watchCropReset,
          variant: PrismButtonVariant.ghost,
          size: PrismButtonSize.compact,
          onPressed: _crop == widget.smart
              ? null
              : () {
                  _resetCount++;
                  setState(() => _crop = widget.smart);
                },
        ),
      ],
      bottomBar: Padding(
        padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.xs, PrismSpace.md, PrismSpace.md),
        child: PrismButton(
          key: const ValueKey<String>('watch-crop-done'),
          label: l10n.watchCropDone,
          expand: true,
          onPressed: () {
            _confirmed = true;
            Navigator.of(context).pop(_crop);
          },
        ),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ColoredBox(
              color: Colors.black,
              child: CropFrameView(
                spec: _crop,
                image: RawImage(image: widget.image, fit: BoxFit.fill),
                window: mask.outline,
                onChanged: (CropSpec next) => setState(() => _crop = next),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.sm, PrismSpace.md, 0),
            child: Column(
              children: <Widget>[
                Text(
                  l10n.wallpaperCropSize(widget.format.width, widget.format.height),
                  style: PrismTextStyles.rowTitle(context),
                  textAlign: TextAlign.center,
                ),
                Text(
                  l10n.watchCropHint,
                  style: PrismTextStyles.body(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
