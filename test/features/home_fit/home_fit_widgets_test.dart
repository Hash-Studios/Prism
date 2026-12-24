import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/debug/in_memory_log_sink.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/home_fit/views/home_fit_sheet.dart';
import 'package:Prism/features/home_fit/views/home_fit_views.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import '../../support/a11y_guidelines.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import 'home_fit_fixtures.dart';

/// Lets the real event loop decode and detect, then draws a frame. Stops when [done] is true.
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

/// A screen with a button that opens the sheet, the way the app does.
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

class _NoNetwork extends HttpOverrides {
  final List<String> attempts = <String>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('HttpClient');
    throw StateError('Home fit must not open a network connection');
  }
}

void main() {
  late SettingsLocalDataSource settings;
  late FakeAppAnalytics events;

  final List<String> toastsShown = <String>[];

  setUp(() {
    toastsShown.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async {
        if (call.method == 'showToast') toastsShown.add('${(call.arguments as Map<Object?, Object?>)['msg']}');
        return true;
      },
    );
    HomeFit.debugOverride = true;
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    events = FakeAppAnalytics();
    AnalyticsRuntime.instance = events;
    InMemoryLogSink.instance.clear();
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

  testWidgets('the sheet detects the mask, lets the user fix a cell, and saves only the mask', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final HomeFixture fixture = homeFixtures().first;
    final Uint8List shot = (await tester.runAsync(() => _png(fixture.frame)))!;
    await tester.pumpWidget(_host(() async => shot, settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pick screenshot'));
    await _waitUntil(
      tester,
      () => find.byKey(const ValueKey<String>('home-fit-cell-0')).evaluate().isNotEmpty,
      reason: 'the detected grid shows',
    );
    expect(find.text('Tap a square to fix it: empty, icon or widget.'), findsOneWidget);

    // Cell 12 (row 4, column 1) is empty. One tap makes it an icon.
    expect(find.bySemanticsLabel('Row 4, column 1: Empty'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('home-fit-cell-12')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Row 4, column 1: Icon'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await _waitUntil(
      tester,
      () => settings.get<String>(HomeFit.maskKey, defaultValue: '').isNotEmpty,
      reason: 'the mask is saved',
    );

    final HomeScreenMask saved = HomeScreenMask.parse(settings.get<String>(HomeFit.maskKey, defaultValue: ''))!;
    expect(saved, fixture.expected.withCell(12, HomeCell.icon));
    // The stored value is the short grid string, nothing else.
    expect(settings.get<String>(HomeFit.maskKey, defaultValue: '').length, lessThan(40));
    final HomeFitMaskSavedEvent event = events.events.whereType<HomeFitMaskSavedEvent>().single;
    expect(event.fixedCells, 1);
    expect(event.iconCells, 13);
    expect(toastsShown, <String>['Home Screen saved']);
    debugDefaultTargetPlatformOverride = null;
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the screenshot bytes never reach a network, logging or analytics call', (tester) async {
    final _NoNetwork network = _NoNetwork();
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = network;
    addTearDown(() => HttpOverrides.global = previous);

    final Uint8List good = (await tester.runAsync(() => _png(homeFixtures()[1].frame)))!;
    // Not an image. The marker must not show up anywhere after the failed read.
    final Uint8List bad = Uint8List.fromList(utf8.encode('PRIVATE-HOME-SCREEN-MARKER ${'x' * 64}'));
    final List<Uint8List> picks = <Uint8List>[bad, good];
    await tester.pumpWidget(_host(() async => picks.removeAt(0), settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pick screenshot'));
    await _waitUntil(
      tester,
      () => InMemoryLogSink.instance.records.any((r) => r.message.contains('screenshot unreadable')),
      reason: 'the bad pick is logged by type',
    );
    await tester.tap(find.text('Pick screenshot'));
    await _waitUntil(tester, () => find.text('Save').evaluate().isNotEmpty, reason: 'the good pick is read');
    await tester.tap(find.text('Save'));
    await _waitUntil(tester, () => events.events.whereType<HomeFitMaskSavedEvent>().isNotEmpty, reason: 'saved');

    expect(network.attempts, isEmpty);
    expect(toastsShown, contains("Couldn't read that image. Try another screenshot."));
    for (final String toast in toastsShown) {
      expect(toast, isNot(contains('PRIVATE-HOME-SCREEN-MARKER')));
    }

    final List<String> base64Pieces = <String>[
      base64Encode(bad.sublist(0, 24)),
      base64Encode(good.sublist(0, 24)),
      base64Encode(good.sublist(good.length - 24)),
    ];
    bool leaks(String text) =>
        text.contains('PRIVATE-HOME-SCREEN-MARKER') ||
        base64Pieces.any(text.contains) ||
        text.contains(good.sublist(0, 12).join(', ')) ||
        text.contains(bad.sublist(0, 12).join(', '));
    for (final record in InMemoryLogSink.instance.records) {
      expect(leaks('${record.message} ${record.fields} ${record.error}'), isFalse, reason: record.message);
    }
    for (final event in events.events) {
      final Map<String, Object?> wire = event.toWireParameters();
      for (final Object? value in wire.values) {
        expect(
          value is String ? value.length < 40 : value is num || value is bool || value == null,
          isTrue,
          reason: '${event.eventName} carries only small values',
        );
        expect(leaks('$value'), isFalse);
      }
    }
    // Only the grid string is stored.
    expect(settings.get<String>(HomeFit.maskKey, defaultValue: ''), matches(RegExp(r'^[a-zA-Z0-9]+:[eiw]+$')));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('the home fit code imports no network, upload, crash or remote logging package', () {
    final List<File> files = Directory('lib/features/home_fit').listSync(recursive: true).whereType<File>().toList();
    expect(files, isNotEmpty);
    final RegExp banned = RegExp(
      "import 'package:(http|dio|cloud_firestore|firebase_storage|cloud_functions|sentry|sentry_flutter|firebase_crashlytics)[/:]",
    );
    for (final File file in files) {
      expect(banned.hasMatch(file.readAsStringSync()), isFalse, reason: file.path);
    }
  });

  testWidgets('the badge shows the fit for the saved Home Screen', (tester) async {
    final HomeScreenMask mask = homeFixtures().first.expected;
    final WallFitScorer scorer = WallFitScorer(decode: (url, width, aspect) async => wallFrame((y) => y < 0.5));
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: Center(
            child: HomeFitBadge(thumbnailUrl: 'calm-top', mask: mask, scorer: scorer),
          ),
        ),
      ),
    );
    await _waitUntil(
      tester,
      () => find.byKey(const ValueKey<String>('home-fit-badge')).evaluate().isNotEmpty,
      reason: 'the score loads',
    );
    expect(find.textContaining('% fit'), findsOneWidget);
    expect(find.byTooltip('How well this wall suits your Home Screen icons'), findsOneWidget);
    expect(events.events.whereType<HomeFitBadgeShownEvent>(), hasLength(1));
  });

  testWidgets('with the flag off the badge and the Tune rows show nothing', (tester) async {
    HomeFit.debugOverride = false;
    await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    expect(HomeFit.mask(settings), isNull);
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: Column(
            children: <Widget>[
              const HomeFitBadge(thumbnailUrl: 'any'),
              HomeFitTuneSection(settings: settings),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('home-fit-badge')), findsNothing);
    expect(find.text('Fits my Home Screen'), findsNothing);
  });

  testWidgets('a tablet can correct every cell after a restart without another screenshot', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.reset);
    const HomeLayout grid = HomeLayout.tablet;
    await HomeFit.saveMask(settings, HomeScreenMask(grid, List.filled(grid.cellCount, HomeCell.empty)));
    await tester.pumpWidget(_host(() => throw StateError('unneeded picker'), settings));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (int index = 0; index < grid.cellCount; index++) {
      final Finder cell = find.byKey(ValueKey<String>('home-fit-cell-$index'));
      await tester.ensureVisible(cell);
      await tester.tap(cell);
      if (index.isOdd) await tester.tap(cell);
      await tester.pump();
    }
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(HomeFit.mask(settings)?.encode(), 'tablet:${'iw' * 15}');
    expect(HomeFit.sessionShot, isNull);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the preview crops icons using the screenshot proportions after rotation', (tester) async {
    const HomeLayout grid = HomeLayout.iosPhone;
    final HomeScreenMask mask = HomeScreenMask(
      grid,
      List.filled(grid.cellCount, HomeCell.empty),
    ).withCell(0, HomeCell.icon);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder)..drawColor(const Color(0xffff0000), BlendMode.src);
    final Rect fraction = grid.iconRect(0, 2);
    canvas.drawRect(
      Rect.fromLTRB(fraction.left * 200, fraction.top * 400, fraction.right * 200, fraction.bottom * 400),
      Paint()..color = const Color(0xff00ff00),
    );
    final ui.Picture picture = recorder.endRecording();
    final ui.Image shot = (await tester.runAsync(() => picture.toImage(200, 400)))!;
    picture.dispose();
    addTearDown(shot.dispose);
    final GlobalKey boundary = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: boundary,
          child: SizedBox.square(
            dimension: 200,
            child: HomeFitIconsLayer(mask: mask, shot: shot),
          ),
        ),
      ),
    );
    final RenderRepaintBoundary render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ByteData pixels = (await tester.runAsync(() async {
      final ui.Image preview = await render.toImage();
      try {
        return (await preview.toByteData())!;
      } finally {
        preview.dispose();
      }
    }))!;
    final Rect dst = grid.iconRect(0, 1);
    final int x = (dst.center.dx * 200).floor();
    final int y = ((dst.top + 0.8 * dst.height) * 200).floor();
    expect(pixels.getUint32(4 * (200 * y + x)), 0x00ff00ff, reason: 'the whole icon comes from the green square');
  });

  testWidgets('turning off the flag during setup does not enable or report the sort', (tester) async {
    final save = Completer<bool>();
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: HomeFitTuneSection(settings: settings, openSheet: (_) => save.future),
        ),
      ),
    );
    await tester.tap(find.text('Fits my Home Screen'));
    HomeFit.debugOverride = false;
    save.complete(true);
    await tester.pumpAndSettle();
    expect(settings.get<bool>(HomeFit.feedSortKey, defaultValue: false), isFalse);
    expect(events.events.whereType<HomeFitSortChangedEvent>(), isEmpty);
  });

  testWidgets('the feed sort switch opens the sheet first when no Home Screen is saved', (tester) async {
    int opened = 0;
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: HomeFitTuneSection(
            settings: settings,
            openSheet: (context) async {
              opened++;
              await HomeFit.saveMask(settings, homeFixtures().first.expected);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Fits my Home Screen'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(HomeFit.feedSort(settings), isTrue);
    expect(find.text('Change your Home Screen'), findsOneWidget);
    expect(events.events.whereType<HomeFitSortChangedEvent>().single.surface, 'feed');
  });
  testWidgets('a failed feed sort write shows a retry toast and reports nothing', (tester) async {
    final _FailingWrites failing = _FailingWrites();
    await failing.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    failing.failWrites = true;
    await tester.pumpWidget(a11yApp(Scaffold(body: HomeFitTuneSection(settings: failing))));
    await tester.tap(find.text('Fits my Home Screen'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(HomeFit.feedSort(failing), isFalse);
    expect(toastsShown, <String>['Something went wrong. Try again.']);
    expect(events.events.whereType<HomeFitSortChangedEvent>(), isEmpty);
    // Lets the toast's own timer run out.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the Tune rows follow a flag change while the sheet is open', (tester) async {
    await tester.pumpWidget(a11yApp(Scaffold(body: HomeFitTuneSection(settings: settings))));
    expect(find.text('Fits my Home Screen'), findsOneWidget);

    HomeFit.debugOverride = false;
    personalizedFeedSettingsRevision.value += 1;
    await tester.pump();
    expect(find.text('Fits my Home Screen'), findsNothing);

    HomeFit.debugOverride = true;
    personalizedFeedSettingsRevision.value += 1;
    await tester.pump();
    expect(find.text('Fits my Home Screen'), findsOneWidget);
  });

  testWidgets('a late Remote Config flip shows or hides the Tune rows for a user with no saved Home Screen', (
    tester,
  ) async {
    HomeFit.debugOverride = false;
    await tester.pumpWidget(a11yApp(Scaffold(body: HomeFitTuneSection(settings: settings))));
    expect(find.text('Fits my Home Screen'), findsNothing);

    final Completer<bool> turnOn = Completer<bool>();
    HomeFit.notifyOnActivation(turnOn.future);
    HomeFit.debugOverride = true;
    turnOn.complete(true);
    await turnOn.future;
    await tester.pump();
    expect(find.text('Fits my Home Screen'), findsOneWidget);
    expect(find.text('Set up your Home Screen'), findsOneWidget);

    final Completer<bool> turnOff = Completer<bool>();
    HomeFit.notifyOnActivation(turnOff.future);
    HomeFit.debugOverride = false;
    turnOff.complete(true);
    await turnOff.future;
    await tester.pump();
    expect(find.text('Fits my Home Screen'), findsNothing);
  });

  testWidgets('the detail badge shows when a late fetch turns the flag on', (tester) async {
    await settings.set(HomeFit.maskKey, homeFixtures().first.expected.encode());
    GetIt.instance.registerSingleton<SettingsLocalDataSource>(settings);
    addTearDown(() => GetIt.instance.unregister<SettingsLocalDataSource>());
    WallFitScorer.debugInstance = WallFitScorer(decode: (url, width, aspect) async => wallFrame((y) => y < 0.5));
    addTearDown(() => WallFitScorer.debugInstance = null);
    HomeFit.debugOverride = false;
    await tester.pumpWidget(
      a11yApp(
        const Scaffold(
          body: Center(child: HomeFitSavedBadge(thumbnailUrl: 'late-on')),
        ),
      ),
    );
    expect(find.byType(HomeFitBadge), findsNothing);

    HomeFit.debugOverride = true;
    personalizedFeedSettingsRevision.value += 1;
    await _waitUntil(
      tester,
      () => find.byKey(const ValueKey<String>('home-fit-badge')).evaluate().isNotEmpty,
      reason: 'the badge shows after the flag turns on',
    );

    HomeFit.debugOverride = false;
    personalizedFeedSettingsRevision.value += 1;
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('home-fit-badge')), findsNothing);
  });

  testWidgets('a score that finishes after the flag turns off shows no badge', (tester) async {
    final Completer<ReadabilityFrame?> frame = Completer<ReadabilityFrame?>();
    final WallFitScorer scorer = WallFitScorer(decode: (url, width, aspect) => frame.future);
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: Center(
            child: HomeFitBadge(thumbnailUrl: 'late', mask: homeFixtures().first.expected, scorer: scorer),
          ),
        ),
      ),
    );
    HomeFit.debugOverride = false;
    frame.complete(wallFrame((y) => y < 0.5));
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey<String>('home-fit-badge')), findsNothing);
  });
}

/// Settings whose writes fail on request, the way a full disk would.
class _FailingWrites extends SettingsLocalDataSource {
  _FailingWrites() : super(InMemoryLocalStore());

  bool failWrites = false;

  @override
  Future<void> set(String key, Object? value) =>
      failWrites ? Future<void>.error(StateError('disk full')) : super.set(key, value);
}
