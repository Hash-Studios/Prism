import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/readability/domain/readability.dart' show ReadabilityFrame;
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Gives the bytes of one picked image, or null when the user cancels.
typedef HomeShotPicker = Future<Uint8List?> Function();

Future<Uint8List?> _pickFromGallery() async {
  final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
  return file == null ? null : readPickedShot(file, isPickerCopy: !kIsWeb && (Platform.isAndroid || Platform.isIOS));
}

/// Mobile pickers return a disposable copy; desktop pickers return the user's original file.
@visibleForTesting
Future<Uint8List> readPickedShot(XFile file, {required bool isPickerCopy}) async {
  try {
    return await file.readAsBytes();
  } finally {
    if (isPickerCopy) {
      try {
        await File(file.path).delete();
      } on PathNotFoundException {
        // The temporary copy is already gone.
      }
    }
  }
}

/// The widest the screenshot is decoded. Enough for the preview icons and the detector.
const int _shotWidth = 720;

/// Decodes a screenshot on the phone. The caller owns the image.
Future<ui.Image> decodeHomeShot(Uint8List bytes) async {
  final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final int width = descriptor.width;
    codec = await descriptor.instantiateCodec(targetWidth: width > _shotWidth ? _shotWidth : null);
    return (await codec.getNextFrame()).image;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

HomeScreenMask _detect((ReadabilityFrame, TargetPlatform) input) => detectHomeScreenMask(input.$1, platform: input.$2);

/// Finds the mask of [shot] in a background isolate. The pixels stay in this process.
Future<HomeScreenMask> detectHomeShot(ui.Image shot, TargetPlatform platform) async {
  final ByteData? data = await shot.toByteData();
  if (data == null) throw StateError('The screenshot has no pixels');
  final ReadabilityFrame frame = ReadabilityFrame(
    rgba: data.buffer.asUint8List(),
    width: shot.width,
    height: shot.height,
  );
  return compute(_detect, (frame, platform));
}

/// Opens the sheet. True when the user saved a mask.
Future<bool> showHomeFitSheet(BuildContext context, {HomeShotPicker? pick}) async {
  final bool? saved = await showPrismSheet<bool>(
    context,
    routeName: 'home_fit_sheet',
    detents: const <PrismSheetDetent>[PrismSheetDetent.large],
    builder: (_) => HomeFitSheet(pick: pick ?? _pickFromGallery),
  );
  return saved ?? false;
}

class HomeFitSheet extends StatefulWidget {
  const HomeFitSheet({super.key, required this.pick, this.settings});

  final HomeShotPicker pick;

  /// Defaults to the app-wide settings.
  final SettingsLocalDataSource? settings;

  @override
  State<HomeFitSheet> createState() => _HomeFitSheetState();
}

class _HomeFitSheetState extends State<HomeFitSheet> {
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  late final SettingsLocalDataSource _settings = widget.settings ?? getIt<SettingsLocalDataSource>();
  late final HomeScreenMask? _saved = HomeFit.mask(_settings);
  late ui.Image? _shot = HomeFit.sessionShot?.clone();
  HomeScreenMask? _detected;
  late HomeScreenMask? _mask = _saved;
  bool _busy = false;
  String _sessionResult = 'cancelled';
  int? _lastDetectMs;
  int? _lastFixedCells;

  /// The dwell at close. A save can finish after the sheet is gone.
  int? _closedDwellMs;

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    _dwell.start();
  }

  Future<void> _pick() async {
    if (_busy || !HomeFit.enabled) return;
    setState(() => _busy = true);
    ui.Image? image;
    try {
      final Uint8List? bytes = await widget.pick();
      if (bytes == null || !mounted || !HomeFit.enabled) return;
      final Stopwatch detectTimer = Stopwatch()..start();
      image = await decodeHomeShot(bytes);
      final HomeScreenMask mask = await detectHomeShot(image, defaultTargetPlatform);
      detectTimer.stop();
      _lastDetectMs = detectTimer.elapsedMilliseconds;
      if (!mounted) return;
      _shot?.dispose();
      setState(() {
        _shot = image;
        _detected = mask;
        _mask = mask;
      });
      image = null;
    } catch (error) {
      // The type only. The screenshot and its bytes never reach a log.
      _sessionResult = 'failed';
      logger.w('[HomeFit] screenshot unreadable: ${error.runtimeType}');
      if (mounted) toasts.error(context.l10n.homeFitReadError);
    } finally {
      image?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cycle(int index) {
    final HomeScreenMask? mask = _mask;
    if (mask == null || _busy) return;
    PrismHaptics.selection();
    setState(() => _mask = mask.withCell(index, mask.cells[index].next));
  }

  Future<void> _save() async {
    final HomeScreenMask? mask = _mask;
    if (mask == null || _busy || !HomeFit.enabled) return;
    setState(() => _busy = true);
    final HomeScreenMask? detected = _detected;
    int fixed = 0;
    if (detected != null) {
      for (int i = 0; i < mask.cells.length; i++) {
        if (mask.cells[i] != detected.cells[i]) fixed++;
      }
    }
    final ui.Image? sessionShot = _shot?.clone();
    try {
      await HomeFit.saveMask(_settings, mask);
    } catch (error) {
      sessionShot?.dispose();
      _writeFailed(error);
      return;
    }
    if (!HomeFit.enabled) {
      sessionShot?.dispose();
      HomeFit.setSessionShot(null);
      _sessionResult = 'feature_disabled';
      if (mounted) Navigator.of(context).pop(false);
      return;
    }
    HomeFit.setSessionShot(sessionShot);
    _sessionResult = 'saved';
    _lastFixedCells = fixed;
    unawaited(
      analytics.track(
        HomeFitMaskSavedEvent(
          layout: mask.layout.name,
          iconCells: mask.count(HomeCell.icon),
          widgetCells: mask.count(HomeCell.widget),
          fixedCells: fixed,
          isUpdate: _saved != null,
          durationMs: _closedDwellMs ?? _dwell.elapsedMs,
        ),
      ),
    );
    if (!mounted) return;
    toasts.success(context.l10n.homeFitSaved);
    Navigator.of(context).pop(true);
  }

  Future<void> _forget() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await HomeFit.forget(_settings);
    } catch (error) {
      _writeFailed(error);
      return;
    }
    _sessionResult = 'forgotten';
    if (mounted) Navigator.of(context).pop(false);
  }

  void _writeFailed(Object error) {
    _sessionResult = 'failed';
    logger.w('[HomeFit] settings write failed: ${error.runtimeType}');
    if (!mounted) return;
    setState(() => _busy = false);
    toasts.error(context.l10n.accountSomethingWentWrongTryAgain);
  }

  @override
  void dispose() {
    final int durationMs = _closedDwellMs = _dwell.finish();
    _dwell.dispose();
    unawaited(
      analytics.track(
        HomeFitSessionEvent(
          durationMs: durationMs,
          isUpdate: _saved != null,
          result: _sessionResult,
          detectMs: _lastDetectMs,
          fixedCells: _lastFixedCells,
        ),
      ),
    );
    _shot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final ui.Image? shot = _shot;
    final HomeScreenMask? mask = _mask;
    final bool canSave = mask != null && (shot != null || mask != _saved);
    return PrismSheetBody(
      title: l10n.homeFitTitle,
      message: l10n.homeFitIntro,
      actions: <Widget>[
        if (canSave) PrismButton(label: l10n.homeFitSave, expand: true, loading: _busy, onPressed: _save),
        PrismButton(
          label: shot == null ? l10n.homeFitPick : l10n.homeFitPickAgain,
          icon: Icons.add_photo_alternate_rounded,
          variant: canSave ? PrismButtonVariant.tonal : PrismButtonVariant.primary,
          expand: true,
          loading: _busy && !canSave,
          onPressed: _busy ? null : _pick,
        ),
        if (_saved != null)
          PrismButton(
            label: l10n.homeFitForget,
            variant: PrismButtonVariant.ghost,
            expand: true,
            onPressed: _busy ? null : _forget,
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.lock_rounded, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: PrismSpace.xs),
              Expanded(
                child: Text(
                  l10n.homeFitPrivacy,
                  style: PrismTextStyles.caption(context).copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (mask != null) ...<Widget>[
            const SizedBox(height: PrismSpace.lg),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 440),
                child: HomeMaskEditor(shot: shot, mask: mask, onTapCell: _cycle),
              ),
            ),
            const SizedBox(height: PrismSpace.sm),
            Text(
              l10n.homeFitFixHint,
              textAlign: TextAlign.center,
              style: PrismTextStyles.caption(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: PrismSpace.xl),
        ],
      ),
    );
  }
}

/// The screenshot with its mask on top. Each cell is a button that cycles empty, icon, widget. Without a [shot] (a
/// new app session) the grid shows on a plain phone outline.
class HomeMaskEditor extends StatelessWidget {
  const HomeMaskEditor({super.key, required this.shot, required this.mask, required this.onTapCell});

  final ui.Image? shot;
  final HomeScreenMask mask;
  final ValueChanged<int> onTapCell;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AppLocalizations l10n = context.l10n;
    final ui.Image? image = shot;
    final double aspect = image == null ? homeFitScreenAspect() : image.height / image.width;
    final HomeLayout layout = mask.layout;
    return AspectRatio(
      aspectRatio: 1 / aspect,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(PrismRadius.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final Size size = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (image != null)
                  RawImage(image: image, fit: BoxFit.fill)
                else
                  ColoredBox(color: cs.onSurface.withValues(alpha: 0.06)),
                for (int i = 0; i < mask.cells.length; i++)
                  Positioned.fromRect(
                    rect: _scale(layout.cellRect(i), size).deflate(2),
                    child: Semantics(
                      button: true,
                      label: l10n.homeFitCellLabel(i ~/ layout.cols + 1, i % layout.cols + 1, switch (mask.cells[i]) {
                        HomeCell.empty => l10n.homeFitCellEmpty,
                        HomeCell.icon => l10n.homeFitCellIcon,
                        HomeCell.widget => l10n.homeFitCellWidget,
                      }),
                      child: GestureDetector(
                        key: ValueKey<String>('home-fit-cell-$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTapCell(i),
                        child: _CellMark(cell: mask.cells[i]),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Rect _scale(Rect r, Size size) =>
    Rect.fromLTRB(r.left * size.width, r.top * size.height, r.right * size.width, r.bottom * size.height);

class _CellMark extends StatelessWidget {
  const _CellMark({required this.cell});

  final HomeCell cell;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color color = switch (cell) {
      HomeCell.empty => cs.onSurface.withValues(alpha: 0.5),
      HomeCell.icon => cs.primary,
      HomeCell.widget => cs.tertiary,
    };
    return AnimatedContainer(
      duration: context.motion(PrismDurations.fast),
      curve: PrismCurves.move,
      decoration: BoxDecoration(
        color: cell == HomeCell.empty ? null : color.withValues(alpha: 0.35),
        border: Border.all(color: color, width: cell == HomeCell.empty ? 1 : 2),
        borderRadius: BorderRadius.circular(PrismRadius.sm),
      ),
      child: Center(
        child: Icon(
          switch (cell) {
            HomeCell.empty => Icons.crop_free_rounded,
            HomeCell.icon => Icons.apps_rounded,
            HomeCell.widget => Icons.widgets_rounded,
          },
          size: 16,
          color: cell == HomeCell.empty ? color : cs.onPrimary,
        ),
      ),
    );
  }
}
