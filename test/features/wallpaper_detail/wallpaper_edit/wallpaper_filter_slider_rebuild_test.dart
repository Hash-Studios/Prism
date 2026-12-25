import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_snapshot_store.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_slider.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_filter_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_edit/wallpaper_filters.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/filter_editor_panel.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/profile_user_fixture.dart';
import '../../../support/wait_for_real_io.dart';

const String _functionsChannel = 'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call';
const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
const MethodChannel _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
const StandardMessageCodec _codec = StandardMessageCodec();

Future<List<int>> _samplePng(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = const Color(0xFF336699));
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  picture.dispose();
  final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return data.buffer.asUint8List();
}

Widget _host(String path, {Locale locale = const Locale('en'), TextScaler textScaler = TextScaler.noScaling}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: WallpaperFilterScreen(filePath: path),
    );

Future<void> _waitUntilReady(WidgetTester tester) async {
  await waitForRealIo(tester, () {
    final Finder button = find.ancestor(of: find.byTooltip('Download'), matching: find.byType(IconButton));
    return button.evaluate().isNotEmpty && tester.widget<IconButton>(button).onPressed != null;
  }, reason: 'editor source loaded');
}

Finder _iconButton(String tooltip) => find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton));

Finder _rowFor(String label) => find.ancestor(of: find.text(label), matching: find.byType(Row)).last;

Finder _sliderFor(String label) => find.descendant(of: _rowFor(label), matching: find.byType(Slider));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory economyDirectory;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  setUp(() {
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      privacyOptionsRequired: () async => false,
      showPrivacyOptions: () async {},
    );
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = profileUser(premium: true);
    economyDirectory = Directory.systemTemp.createTempSync('editor_slider_rebuild_economy_');
    if (!getIt.isRegistered<SettingsLocalDataSource>()) {
      getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    }
    CoinsService.instance.setEconomySnapshotStoreForTest(
      EconomySnapshotStore(store: DurableJsonStore('editor_slider_rebuild', directory: economyDirectory)),
    );
  });

  tearDown(() async {
    AdConsent.instance = AdConsent();
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    if (economyDirectory.existsSync()) economyDirectory.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      null,
    );
  });

  Future<File> createSource(WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('editor_slider_rebuild_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File source = File('${dir.path}/source.png')
      ..writeAsBytesSync((await tester.runAsync(() => _samplePng(40, 80)))!);
    return source;
  }

  testWidgets('steady-state slider drag rebuilds only preview filter and moved row', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    final prevCallback = debugOnRebuildDirtyWidget;
    addTearDown(() => debugOnRebuildDirtyWidget = prevCallback);

    int totalRebuilds = 0;
    int screenRebuilds = 0;
    int panelRebuilds = 0;
    int siblingSliderRebuilds = 0;
    final Slider blurSlider = tester.widget<Slider>(_sliderFor('Blur'));
    final Slider hueSlider = tester.widget<Slider>(_sliderFor('Hue'));

    debugOnRebuildDirtyWidget = (element, builtOnce) {
      totalRebuilds++;
      if (element.widget is WallpaperFilterScreen) screenRebuilds++;
      if (element.widget is FilterEditorPanel) panelRebuilds++;
      if (identical(element.widget, hueSlider)) siblingSliderRebuilds++;
    };

    // First move 0 -> 10 flips _isFiltered/_isEdited, so the screen rebuilds once for Reset and hint.
    blurSlider.onChanged!(10);
    await tester.pump();
    expect(screenRebuilds, 1);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNotNull);

    // Steady-state moves must not rebuild the screen, panel, or sibling slider rows.
    for (int step = 1; step <= 5; step++) {
      totalRebuilds = 0;
      screenRebuilds = 0;
      panelRebuilds = 0;
      siblingSliderRebuilds = 0;
      tester.widget<Slider>(_sliderFor('Blur')).onChanged!(10.0 + step * 5);
      await tester.pump();
      expect(screenRebuilds, 0, reason: 'step $step should not rebuild WallpaperFilterScreen');
      expect(panelRebuilds, 0, reason: 'step $step should not rebuild FilterEditorPanel');
      expect(siblingSliderRebuilds, 0, reason: 'step $step should not rebuild sibling Hue slider');
      expect(totalRebuilds, lessThan(40), reason: 'step $step rebuilt $totalRebuilds widgets');
    }

    expect(find.text('35'), findsOneWidget);
    expect(find.byType(ImageFiltered), findsWidgets);

    // Returning to 0 flips _isFiltered/_isEdited back to false and rebuilds the screen once.
    screenRebuilds = 0;
    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(0);
    await tester.pump();
    expect(screenRebuilds, 1);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
    expect(find.text('0'), findsAtLeastNWidgets(1));
  });

  testWidgets('adjusting on Filters tab does not rebuild the screen or filter tiles', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);

    // Select a filter so _isFiltered is already true, then let the tap animation finish.
    await tester.tap(find.text('Addictive Blue'));
    await tester.pumpAndSettle();

    final prevCallback = debugOnRebuildDirtyWidget;
    addTearDown(() => debugOnRebuildDirtyWidget = prevCallback);

    int totalRebuilds = 0;
    int screenRebuilds = 0;
    int panelRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      totalRebuilds++;
      if (element.widget is WallpaperFilterScreen) screenRebuilds++;
      if (element.widget is FilterEditorPanel) panelRebuilds++;
    };

    tester.widget<FilterEditorPanel>(find.byType(FilterEditorPanel)).onAdjust((a) => a.copyWith(blur: 0.4));
    await tester.pump();
    expect(screenRebuilds, 0);
    expect(panelRebuilds, 0);
    expect(totalRebuilds, lessThan(20));
  });

  testWidgets('drag while image is still loading keeps value and applies after load', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await tester.pump();
    await tester.tap(find.text('Adjust'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(45);
    await tester.pump();
    await _waitUntilReady(tester);
    await tester.pumpAndSettle();

    expect(tester.widget<Slider>(_sliderFor('Blur')).value, 45);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNotNull);
    expect(find.byType(ImageFiltered), findsWidgets);
  });

  testWidgets('drag then Reset in the same frame leaves all adjustments at zero', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(20);
    await tester.pump();
    final VoidCallback reset = tester.widget<IconButton>(_iconButton('Reset')).onPressed!;

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(75);
    reset();
    await tester.pump();

    expect(tester.widget<Slider>(_sliderFor('Blur')).value, 0);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
  });

  testWidgets('drag then Set in the same frame exports latest adjustment and charges coin gate', (tester) async {
    final File source = await createSource(tester);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'coin-user'
      ..loggedIn = true
      ..coins = 20;
    CoinsService.instance.balanceNotifier.value = 20;

    final List<String> spendReasons = <String>[];
    WallpaperAdjustments? renderedAdjustments;
    final originalRender = WallpaperFilterScreen.renderFile;
    WallpaperFilterScreen.renderFile =
        (
          path, {
          required stack,
          required adjustments,
          crop,
          previewPixelShortSide,
          deviceLongSidePx = 0,
          lossless = false,
        }) async {
          renderedAdjustments = adjustments;
          return (bytes: File(path).readAsBytesSync(), extension: 'png');
        };
    addTearDown(() => WallpaperFilterScreen.renderFile = originalRender);

    final originalOpener = SetWallpaperFlow.screenOpener;
    SetWallpaperFlow.screenOpener = (context, request) async => null;
    addTearDown(() => SetWallpaperFlow.screenOpener = originalOpener);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => source.parent.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        final Map<Object?, Object?> params = call['parameters']! as Map<Object?, Object?>;
        spendReasons.add(params['reason']! as String);
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': 20,
            'currentBalance': 15,
            'delta': -CoinPolicy.premiumFilter,
            'transactionId': 'slider-set-tx',
          },
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });

    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    final VoidCallback setWallpaper = tester.widget<IconButton>(_iconButton('Set as wallpaper')).onPressed!;
    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(60);
    setWallpaper();
    await tester.pump();
    await waitForRealIo(tester, () => renderedAdjustments != null, reason: 'export received adjustment');

    expect(spendReasons, <String>['filter_Adjust']);
    expect(renderedAdjustments!.blur, closeTo(0.6, 1e-6));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('switching tabs during a drag preserves the adjustment across tabs', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    final Rect rect = tester.getRect(_sliderFor('Blur'));
    final TestGesture drag = await tester.startGesture(Offset(rect.left + rect.width * 0.2, rect.center.dy));
    await drag.moveBy(const Offset(60, 0));
    await tester.pump();
    final double draggedValue = tester.widget<Slider>(_sliderFor('Blur')).value;
    expect(draggedValue, greaterThan(0));

    await tester.tap(find.text('Crop'));
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();
    final double afterSwitchValue = tester.widget<Slider>(_sliderFor('Blur')).value;
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsWidgets);

    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(_sliderFor('Blur')).value, closeTo(afterSwitchValue, 1e-6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text scale and locale change update slider labels and formatters', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path, textScaler: const TextScaler.linear(2)));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(50);
    await tester.pump();
    expect(tester.widget<Slider>(_sliderFor('Blur')).value, 50);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_host(source.path, locale: const Locale('de'), textScaler: const TextScaler.linear(2)));
    await tester.pumpAndSettle();

    final AppLocalizations de = lookupAppLocalizations(const Locale('de'));
    expect(find.text(de.wallpaperFilterBlur), findsOneWidget);
    final Finder deSlider = _sliderFor(de.wallpaperFilterBlur);
    expect(tester.widget<Slider>(deSlider).value, 50);
    final PrismSlider prismSlider = tester.widget<PrismSlider>(
      find.descendant(of: _rowFor(de.wallpaperFilterBlur), matching: find.byType(PrismSlider)),
    );
    expect(prismSlider.semanticFormatterCallback!(50), '50');
    expect(tester.takeException(), isNull);
  });

  testWidgets('100 consecutive drag steps keep screen rebuilds at zero after the first tick', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(1);
    await tester.pump();

    final prevCallback = debugOnRebuildDirtyWidget;
    addTearDown(() => debugOnRebuildDirtyWidget = prevCallback);
    int screenRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is WallpaperFilterScreen) screenRebuilds++;
    };

    for (int i = 2; i <= 100; i++) {
      tester.widget<Slider>(_sliderFor('Blur')).onChanged!(i.toDouble());
      await tester.pump();
    }

    expect(screenRebuilds, 0);
    expect(tester.widget<Slider>(_sliderFor('Blur')).value, 100);
    expect(find.text('100'), findsOneWidget);
  });

  testWidgets('disposing screen during a drag logs adjusted session without errors', (tester) async {
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    final Rect rect = tester.getRect(_sliderFor('Blur'));
    final TestGesture drag = await tester.startGesture(Offset(rect.left + rect.width * 0.1, rect.center.dy));
    await drag.moveBy(const Offset(80, 0));
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await drag.up();
    await tester.pump();

    final WallpaperFilterSessionEvent session = analytics.events.whereType<WallpaperFilterSessionEvent>().single;
    expect(session.adjusted, isTrue);
    expect(session.filterName, 'Adjust');
    expect(tester.takeException(), isNull);
  });

  testWidgets('replacing source resets active adjustments without build-phase exceptions', (tester) async {
    final File first = await createSource(tester);
    final File second = await createSource(tester);
    await tester.pumpWidget(_host(first.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    tester.widget<Slider>(_sliderFor('Blur')).onChanged!(55);
    await tester.pump();
    expect(tester.widget<Slider>(_sliderFor('Blur')).value, closeTo(55, 1e-6));

    await tester.pumpWidget(_host(second.path));
    await _waitUntilReady(tester);
    await tester.pumpAndSettle();

    expect(tester.widget<Slider>(_sliderFor('Blur')).value, 0);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
