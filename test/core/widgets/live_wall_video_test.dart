import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/widgets/live_wall_video.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import '../../helpers/fake_video_controller.dart';
import '../../support/fake_app_analytics.dart';

final VideoPlayerController Function(Uri url) _defaultCreateController = LiveWallVideo.createController;
final VideoPlayerController Function(File file) _defaultCreateFileController = LiveWallVideo.createFileController;

Widget _app(Widget child, {TextScaler textScaler = TextScaler.noScaling, bool reducedMotion = false}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (BuildContext context, Widget? home) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: textScaler, disableAnimations: reducedMotion),
    child: home!,
  ),
  home: Scaffold(body: child),
);

LiveWallVideo _video(LiveSurface surface) => LiveWallVideo(
  live: const WallLive(videoUrl: 'https://img.example.com/previews/v.img', durationMs: 3000, verified: true),
  poster: const ColoredBox(key: Key('poster'), color: Colors.blue),
  surface: surface,
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUp(() {
    LiveWallVideo.createController = (url) => FakeVideoController(url);
    LiveWallVideo.cachedFile = (_) async => null;
    FakeVideoController.created.clear();
    AnalyticsRuntime.instance = FakeAppAnalytics();
  });

  tearDown(() {
    LiveWallVideo.createController = _defaultCreateController;
    LiveWallVideo.createFileController = _defaultCreateFileController;
    LiveWallVideo.cachedFile = null;
    AnalyticsRuntime.reset();
    LowDataMode.enabled.value = false;
  });

  testWidgets('detail plays muted and looping over the poster', (WidgetTester tester) async {
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    final FakeVideoController controller = FakeVideoController.created.single;
    expect(controller.playCalls, greaterThanOrEqualTo(1));
    expect(controller.value.volume, 0);
    expect(controller.value.isLooping, isTrue);
    expect(find.byKey(const Key('poster')), findsOneWidget);
  });

  testWidgets('detail pauses off screen and keeps its controller', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
          children: <Widget>[
            SizedBox(height: 600, child: _video(LiveSurface.detail)),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    await _settle(tester);
    final FakeVideoController controller = FakeVideoController.created.single;
    final int playsBefore = controller.playCalls;

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await _settle(tester);

    expect(controller.pauseCalls, greaterThanOrEqualTo(1));
    expect(controller.disposed, isFalse);
    expect(FakeVideoController.created, hasLength(1));

    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await _settle(tester);

    expect(controller.playCalls, greaterThan(playsBefore));
    expect(FakeVideoController.created, hasLength(1));
  });

  testWidgets('feed frees its player off screen and makes a new one on return', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
          children: <Widget>[
            SizedBox(height: 600, child: _video(LiveSurface.feed)),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    await _settle(tester);
    expect(FakeVideoController.created, hasLength(1));
    final FakeVideoController first = FakeVideoController.created.single;

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await _settle(tester);

    expect(first.disposed, isTrue);
    expect(FakeVideoController.created, hasLength(1));

    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(2));
    expect(FakeVideoController.created.last.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('a player that never finishes closing does not hold the feed slot', (WidgetTester tester) async {
    LiveWallVideo.createController = (url) => _StuckDisposeController(url);
    await tester.pumpWidget(
      _app(
        ListView(
          children: <Widget>[
            SizedBox(height: 600, child: _video(LiveSurface.feed)),
            const SizedBox(height: 3000),
            SizedBox(height: 600, child: _video(LiveSurface.feed)),
          ],
        ),
      ),
    );
    await _settle(tester);
    expect(FakeVideoController.created, hasLength(1));
    LiveWallVideo.createController = (url) => FakeVideoController(url);

    await tester.drag(find.byType(ListView), const Offset(0, -3500));
    await _settle(tester);
    await tester.pump(LiveWallVideo.releaseBudget);
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(2));
    expect(FakeVideoController.created.last.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('a feed card whose video fails to load does not retry by itself', (WidgetTester tester) async {
    LiveWallVideo.createController = (url) => _FailingController(url);
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.feed)))));
    for (int i = 0; i < 10; i++) {
      await _settle(tester);
    }

    expect(FakeVideoController.created, hasLength(1));
  });

  testWidgets('a detail video that fails to load tries again only on a tap', (WidgetTester tester) async {
    LiveWallVideo.createController = (url) => _FailingController(url);
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    for (int i = 0; i < 5; i++) {
      await _settle(tester);
    }
    expect(FakeVideoController.created, hasLength(1));

    await tester.tap(find.byTooltip('Play video'));
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(2));
  });

  testWidgets('only one feed card plays at a time', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        Column(
          children: <Widget>[
            SizedBox(height: 300, child: _video(LiveSurface.feed)),
            SizedBox(height: 300, child: _video(LiveSurface.feed)),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('hiding a feed tab passes the feed slot and resumes playback on return', (WidgetTester tester) async {
    Widget tabs({required int active}) => _app(
      IndexedStack(
        index: active,
        children: <Widget>[
          TickerMode(
            enabled: active == 0,
            child: Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.feed))),
          ),
          TickerMode(
            enabled: active == 1,
            child: Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.feed))),
          ),
        ],
      ),
    );

    await tester.pumpWidget(tabs(active: 0));
    await _settle(tester);
    expect(FakeVideoController.created, hasLength(1));
    final FakeVideoController firstTab = FakeVideoController.created.single;
    expect(firstTab.playCalls, greaterThanOrEqualTo(1));

    await tester.pumpWidget(tabs(active: 1));
    await _settle(tester);
    await _settle(tester);
    expect(firstTab.disposed, isTrue);
    expect(FakeVideoController.created, hasLength(2));
    final FakeVideoController secondTab = FakeVideoController.created.last;
    expect(secondTab.playCalls, greaterThanOrEqualTo(1));

    await tester.pumpWidget(tabs(active: 0));
    await _settle(tester);
    await _settle(tester);
    expect(secondTab.disposed, isTrue);
    expect(FakeVideoController.created, hasLength(3));
    expect(FakeVideoController.created.last.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('reduced motion shows the detail poster and a play button, not a video', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail))), reducedMotion: true),
    );
    await _settle(tester);

    expect(FakeVideoController.created, isEmpty);
    expect(find.byTooltip('Play video'), findsOneWidget);

    await tester.tap(find.byTooltip('Play video'));
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
    expect(find.byTooltip('Pause video'), findsOneWidget);
  });

  testWidgets('reduced motion gives a feed card no controller and no button', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.feed))), reducedMotion: true),
    );
    await _settle(tester);

    expect(FakeVideoController.created, isEmpty);
    expect(find.byTooltip('Play video'), findsNothing);
    expect(find.byTooltip('Pause video'), findsNothing);
  });

  testWidgets('data saver waits for a tap on the detail screen', (WidgetTester tester) async {
    LowDataMode.enabled.value = true;
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);

    expect(FakeVideoController.created, isEmpty);
    expect(find.byTooltip('Play video'), findsOneWidget);

    await tester.tap(find.byTooltip('Play video'));
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('data saver turned off at runtime starts the video without a tap', (WidgetTester tester) async {
    LowDataMode.enabled.value = true;
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);

    expect(FakeVideoController.created, isEmpty);

    LowDataMode.enabled.value = false;
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
    expect(find.byTooltip('Pause video'), findsOneWidget);
  });

  testWidgets('review plays with reduced motion and data saver on, no tap', (WidgetTester tester) async {
    LowDataMode.enabled.value = true;
    await tester.pumpWidget(
      _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.review))), reducedMotion: true),
    );
    await _settle(tester);

    expect(FakeVideoController.created, hasLength(1));
    expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('pause button pauses a playing detail video', (WidgetTester tester) async {
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);
    final FakeVideoController controller = FakeVideoController.created.single;
    expect(controller.playCalls, greaterThanOrEqualTo(1));

    await tester.tap(find.byTooltip('Pause video'));
    await _settle(tester);

    expect(controller.pauseCalls, greaterThanOrEqualTo(1));
    expect(find.byTooltip('Play video'), findsOneWidget);
  });

  testWidgets('app background pauses the video and resume plays it again', (WidgetTester tester) async {
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);
    final FakeVideoController controller = FakeVideoController.created.single;
    final int playsBefore = controller.playCalls;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);

    expect(controller.pauseCalls, greaterThanOrEqualTo(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(controller.playCalls, greaterThan(playsBefore));
  });

  testWidgets('large text keeps the detail button without an exception', (WidgetTester tester) async {
    await tester.pumpWidget(
      _app(
        Center(child: SizedBox(width: 200, height: 300, child: _video(LiveSurface.detail))),
        textScaler: const TextScaler.linear(2.0),
      ),
    );
    await _settle(tester);

    expect(tester.takeException(), isNull);
    // The button names itself through its tooltip, which is the semantics tooltip, not the label.
    final SemanticsHandle handle = tester.ensureSemantics();
    final String name = find.byTooltip('Pause video').evaluate().isNotEmpty ? 'Pause video' : 'Play video';
    expect(tester.getSemantics(find.byTooltip(name)).tooltip, name);
    handle.dispose();
  });

  testWidgets('disposing a playing video throws nothing and frees its controller', (WidgetTester tester) async {
    await tester.pumpWidget(_app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))));
    await _settle(tester);
    final FakeVideoController controller = FakeVideoController.created.single;
    expect(controller.playCalls, greaterThanOrEqualTo(1));

    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    expect(controller.disposed, isTrue);
  });

  group('shared live video disk cache', () {
    testWidgets('plays from cached file via createFileController instead of streaming over network', (tester) async {
      final List<File> fileCalls = <File>[];
      final File cached = File('/tmp/prism_live_cached.mp4');
      LiveWallVideo.cachedFile = (_) async => cached;
      LiveWallVideo.createFileController = (File file) {
        fileCalls.add(file);
        return FakeVideoController(Uri.file(file.path));
      };

      await tester.pumpWidget(
        _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))),
      );
      await _settle(tester);

      expect(fileCalls.map((File f) => f.path), <String>[cached.path]);
      expect(FakeVideoController.created, hasLength(1));
      expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('a cache miss streams from the network without downloading first', (tester) async {
      final List<Uri> networkCalls = <Uri>[];
      final List<File> fileCalls = <File>[];
      LiveWallVideo.createController = (Uri uri) {
        networkCalls.add(uri);
        return FakeVideoController(uri);
      };
      LiveWallVideo.createFileController = (File file) {
        fileCalls.add(file);
        return FakeVideoController(Uri.file(file.path));
      };

      await tester.pumpWidget(
        _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))),
      );
      await _settle(tester);

      expect(networkCalls, hasLength(1));
      expect(fileCalls, isEmpty);
      expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('falls back to network streaming when the cache lookup throws', (tester) async {
      final List<Uri> networkCalls = <Uri>[];
      LiveWallVideo.cachedFile = (_) => Future<File?>.error(StateError('cache unavailable'));
      LiveWallVideo.createController = (Uri uri) {
        networkCalls.add(uri);
        return FakeVideoController(uri);
      };

      await tester.pumpWidget(
        _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))),
      );
      await _settle(tester);

      expect(networkCalls, hasLength(1));
      expect(FakeVideoController.created, hasLength(1));
      expect(FakeVideoController.created.single.playCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('does not create or leak a controller if disposed while the cache lookup is in flight', (tester) async {
      final Completer<File?> pending = Completer<File?>();
      final List<File> fileCalls = <File>[];
      LiveWallVideo.cachedFile = (_) => pending.future;
      LiveWallVideo.createFileController = (File file) {
        fileCalls.add(file);
        return FakeVideoController(Uri.file(file.path));
      };

      await tester.pumpWidget(
        _app(Center(child: SizedBox(width: 300, height: 600, child: _video(LiveSurface.detail)))),
      );
      await _settle(tester);
      await tester.pumpWidget(_app(const SizedBox.shrink()));
      await _settle(tester);

      pending.complete(File('/tmp/late.mp4'));
      await _settle(tester);

      expect(fileCalls, isEmpty);
      expect(FakeVideoController.created, isEmpty);
    });
  });
}

/// video_player 2.x leaves dispose pending after a failed native create.
class _StuckDisposeController extends FakeVideoController {
  _StuckDisposeController(super.url);

  @override
  // ignore: must_call_super
  Future<void> dispose() {
    disposed = true;
    return Completer<void>().future;
  }
}

class _FailingController extends FakeVideoController {
  _FailingController(super.url);

  @override
  Future<void> initialize() => Future<void>.error(StateError('no video'));
}
