import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/deep_link_input/biz/deep_link_input_service.dart';
import 'package:Prism/features/deep_link_input/domain/deep_link_input_workflow.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

@RoutePage()
class DeepLinkInputPage extends StatefulWidget {
  const DeepLinkInputPage({super.key, required this.workflow});

  final DeepLinkInputWorkflow workflow;

  @override
  State<DeepLinkInputPage> createState() => _DeepLinkInputPageState();
}

class _DeepLinkInputPageState extends State<DeepLinkInputPage> {
  final DeepLinkInputService _service = DeepLinkInputService();
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  bool _choosing = false;
  bool _resultTracked = false;
  bool _hadFailure = false;

  /// The router accepted no result yet. A dispose while this is true means the replacement took over.
  bool _replacing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
    unawaited(analytics.track(DeepLinkInputOpenedEvent(workflow: widget.workflow.name)));
  }

  @override
  void dispose() {
    if (!_resultTracked) {
      _resultTracked = true;
      unawaited(
        analytics.track(
          DeepLinkInputSubmittedEvent(
            workflow: widget.workflow.name,
            result: _replacing
                ? EventResultValue.navigated
                : _hadFailure
                ? EventResultValue.failure
                : EventResultValue.cancelled,
            durationMs: _dwell.finish(),
            cancelled: !_replacing && !_hadFailure,
          ),
        ),
      );
    }
    _dwell.dispose();
    super.dispose();
  }

  Future<void> _chooseImage() async {
    if (_choosing) return;
    setState(() {
      _choosing = true;
      _error = null;
    });
    try {
      final PageRouteInfo? destination = await _service.chooseDestination(widget.workflow);
      if (!mounted || destination == null) return;
      _replacing = true;
      // Completes when the destination closes, so a success reaches dispose first.
      await context.router.replace<void>(destination);
    } catch (_) {
      _hadFailure = true;
      if (mounted) {
        PrismHaptics.error();
        setState(() => _error = context.l10n.deepLinkInputGalleryError);
      }
    } finally {
      _replacing = false;
      if (mounted) setState(() => _choosing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String title = switch (widget.workflow) {
      DeepLinkInputWorkflow.uploadWall => l10n.deepLinkInputUploadTitle,
      DeepLinkInputWorkflow.editWall => l10n.deepLinkInputEditTitle,
      DeepLinkInputWorkflow.wallpaperFilter => l10n.deepLinkInputFiltersTitle,
      DeepLinkInputWorkflow.downloadWallpaper => l10n.deepLinkInputWallpaperPreviewTitle,
      DeepLinkInputWorkflow.wallpaperPosition => l10n.deepLinkInputPositionTitle,
      DeepLinkInputWorkflow.liveWallpaper => l10n.deepLinkInputLiveTitle,
      DeepLinkInputWorkflow.clockPreview => l10n.deepLinkInputClockPreviewTitle,
      DeepLinkInputWorkflow.photoPreview => l10n.deepLinkInputPhotoPreviewTitle,
    };
    return PrismPage(
      title: title,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.md, PrismSpace.page, PrismSpace.xl),
        children: <Widget>[
          Center(
            child: ExcludeSemantics(
              child: SizedBox(
                height: (MediaQuery.sizeOf(context).height * 0.45).clamp(260.0, 400.0),
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(PrismRadius.md),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Image.asset('assets/images/wallpaper.jpg', fit: BoxFit.cover, cacheHeight: 780),
                        if (widget.workflow == DeepLinkInputWorkflow.liveWallpaper)
                          PositionedDirectional(
                            top: PrismSpace.xs,
                            start: PrismSpace.xs,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(PrismRadius.pill),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xs, vertical: 3),
                                child: Text(
                                  l10n.wallpaperLive,
                                  style: PrismTextStyles.caption(
                                    context,
                                  ).copyWith(fontWeight: FontWeight.w700, color: Colors.white),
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
          const SizedBox(height: PrismSpace.lg),
          Text(
            widget.workflow == DeepLinkInputWorkflow.liveWallpaper
                ? l10n.deepLinkInputLiveDescription
                : l10n.deepLinkInputChooseImageDescription,
            textAlign: TextAlign.center,
            style: PrismTextStyles.body(context),
          ),
          const SizedBox(height: PrismSpace.xl),
          PrismButton(label: l10n.deepLinkInputChooseImage, expand: true, loading: _choosing, onPressed: _chooseImage),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: PrismSpace.md),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: PrismTextStyles.body(context).copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
