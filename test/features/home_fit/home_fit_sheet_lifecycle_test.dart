import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/views/home_fit_sheet.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../../support/a11y_guidelines.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import 'home_fit_fixtures.dart';

/// A store whose writes wait for [gate], so a test can dismiss the sheet mid-save.
class _GatedStore extends InMemoryLocalStore {
  Completer<void>? gate;
  bool failDelete = false;

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw StateError('settings unavailable');
    await super.delete(key);
  }

  @override
  Future<void> set(String key, Object? value) async {
    await gate?.future;
    await super.set(key, value);
  }
}

Future<void> _waitUntil(WidgetTester tester, bool Function() done, {required String reason}) async {
  for (int i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(done(), isTrue, reason: reason);
}

Future<Uint8List> _png(ReadabilityFrame frame) async {
  final Completer<ui.Image> image = Completer<ui.Image>();
  ui.decodeImageFromPixels(frame.rgba, frame.width, frame.height, ui.PixelFormat.rgba8888, image.complete);
  final ui.Image decoded = await image.future;
  try {
    return (await decoded.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    decoded.dispose();
  }
}

Widget _host(HomeShotPicker pick, SettingsLocalDataSource settings) => a11yApp(
  Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => showPrismSheet<bool>(
            context,
            detents: const <PrismSheetDetent>[PrismSheetDetent.large],
            builder: (_) => HomeFitSheet(pick: pick, settings: settings),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

Future<void> _openAndPick(WidgetTester tester, Uint8List shot, SettingsLocalDataSource settings) async {
  await tester.pumpWidget(_host(() async => shot, settings));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pick screenshot'));
  await _waitUntil(tester, () => find.text('Save').evaluate().isNotEmpty, reason: 'the pick is read');
}

void main() {
  late FakeAppAnalytics events;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    HomeFit.debugOverride = true;
    events = FakeAppAnalytics();
    AnalyticsRuntime.instance = events;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      null,
    );
    debugDefaultTargetPlatformOverride = null;
    HomeFit.debugOverride = null;
    HomeFit.setSessionShot(null);
    AnalyticsRuntime.reset();
  });

  test('the picker copy of the screenshot is deleted once it is read', () async {
    final Directory dir = Directory.systemTemp.createTempSync('home_fit_pick_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File copy = File('${dir.path}/image_picker_shot.png')..writeAsBytesSync(<int>[1, 2, 3]);

    final Uint8List bytes = await readPickedShot(XFile(copy.path), isPickerCopy: true);

    expect(bytes, <int>[1, 2, 3]);
    expect(copy.existsSync(), isFalse);
  });

  test('reading a desktop picker original preserves the gallery file', () async {
    final Directory dir = Directory.systemTemp.createTempSync('home_fit_original_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File original = File('${dir.path}/original.png')..writeAsBytesSync(<int>[3, 2, 1]);
    expect(await readPickedShot(XFile(original.path), isPickerCopy: false), <int>[3, 2, 1]);
    expect(original.readAsBytesSync(), <int>[3, 2, 1]);
  });

  testWidgets('dismissing the sheet while the mask is being saved keeps the session screenshot alive', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final _GatedStore store = _GatedStore();
    final SettingsLocalDataSource settings = SettingsLocalDataSource(store);
    final Uint8List shot = (await tester.runAsync(() => _png(homeFixtures().first.frame)))!;
    await _openAndPick(tester, shot, settings);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    store.gate = Completer<void>();
    await tester.tap(find.text('Save'));
    await tester.pump();
    // The user swipes the sheet away before the write lands.
    Navigator.of(tester.element(find.byType(HomeFitSheet))).pop();
    await tester.pumpAndSettle();
    store.gate!.complete();
    await _waitUntil(
      tester,
      () => settings.get<String>(HomeFit.maskKey, defaultValue: '').isNotEmpty,
      reason: 'the mask is saved',
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

    final ui.Image? session = HomeFit.sessionShot;
    expect(session, isNotNull, reason: 'the saved screenshot is kept for the preview');
    expect(session!.debugDisposed, isFalse, reason: 'the sheet must not dispose what the session now owns');
    expect(events.events.whereType<HomeFitMaskSavedEvent>().single.durationMs, greaterThanOrEqualTo(20));
    debugDefaultTargetPlatformOverride = null;
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('disabling fit during a replacement save clears the old preview screenshot', (tester) async {
    final store = _GatedStore();
    final settings = SettingsLocalDataSource(store);
    final bytes = (await tester.runAsync(() => _png(homeFixtures().first.frame)))!;
    final previous = (await tester.runAsync(() => decodeHomeShot(bytes)))!;
    HomeFit.setSessionShot(previous);
    await HomeFit.saveMask(settings, homeFixtures().first.expected);
    await tester.pumpWidget(_host(() async => bytes, settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick another'));
    await _waitUntil(tester, () {
      final editor = tester.widget<HomeMaskEditor>(find.byType(HomeMaskEditor));
      return editor.shot != null && !editor.shot!.isCloneOf(previous);
    }, reason: 'replacement is ready');
    store.gate = Completer<void>();
    await tester.tap(find.text('Save'));
    HomeFit.debugOverride = false;
    store.gate!.complete();
    await tester.pumpAndSettle();
    expect(HomeFit.sessionShot, isNull);
    expect(previous.debugDisposed, isTrue);
    expect(events.events.whereType<HomeFitMaskSavedEvent>(), isEmpty);
    expect(events.events.whereType<HomeFitSessionEvent>().single.result, 'feature_disabled');
  });

  testWidgets('Forget my Home Screen disposes a screenshot that was picked but not saved', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    final Uint8List shot = (await tester.runAsync(() => _png(homeFixtures().first.frame)))!;
    await _openAndPick(tester, shot, settings);
    final ui.Image picked = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect(picked.debugDisposed, isFalse);

    await tester.tap(find.text('Forget my Home Screen'));
    await tester.pumpAndSettle();

    expect(settings.get<String>(HomeFit.maskKey, defaultValue: ''), isEmpty);
    expect(HomeFit.sessionShot, isNull);
    expect(picked.debugDisposed, isTrue, reason: 'the unsaved screenshot is released');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a failed Forget can be retried without picking again', (tester) async {
    final store = _GatedStore()..failDelete = true;
    final settings = SettingsLocalDataSource(store);
    await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    await tester.pumpWidget(_host(() async => null, settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget my Home Screen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(HomeFit.mask(settings), isNotNull);
    store.failDelete = false;
    await tester.tap(find.text('Forget my Home Screen'));
    await tester.pumpAndSettle();
    expect(HomeFit.mask(settings), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Forget with a saved session screenshot disposes it once and clears the session', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    final Uint8List bytes = (await tester.runAsync(() => _png(homeFixtures().first.frame)))!;
    final ui.Image session = (await tester.runAsync(() => decodeHomeShot(bytes)))!;
    HomeFit.setSessionShot(session);

    await tester.pumpWidget(_host(() async => null, settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget my Home Screen'));
    await tester.pumpAndSettle();

    expect(session.debugDisposed, isTrue);
    expect(HomeFit.sessionShot, isNull);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
