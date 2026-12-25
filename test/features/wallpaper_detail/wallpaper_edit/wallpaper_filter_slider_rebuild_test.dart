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

Widget _host(String path, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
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

void _slide(WidgetTester tester, String label, double value) =>
    tester.widget<Slider>(_sliderFor(label)).onChanged!(value);

final Finder _previewFilter = find.ancestor(
  of: find.byWidgetPredicate((w) => w is Image && w.gaplessPlayback),
  matching: find.byType(ImageFiltered),
);

double _hintOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(find.ancestor(of: find.text('Hold to compare'), matching: find.byType(AnimatedOpacity)))
    .opacity;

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

  testWidgets('a drag step rebuilds only the preview and the row that moves', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    final double hintBefore = _hintOpacity(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    _slide(tester, 'Blur', 10);
    await tester.pump();
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNotNull);
    expect(hintBefore, 0);
    expect(_hintOpacity(tester), 1);

    final FilterEditorPanel panel = tester.widget(find.byType(FilterEditorPanel));
    final Slider hue = tester.widget(_sliderFor('Hue'));
    for (final double value in <double>[15, 40, 100]) {
      final ui.ImageFilter previous = tester.widget<ImageFiltered>(_previewFilter).imageFilter;
      _slide(tester, 'Blur', value);
      await tester.pump();
      expect(tester.widget<Slider>(_sliderFor('Blur')).value, value);
      expect(find.descendant(of: _rowFor('Blur'), matching: find.text('${value.round()}')), findsOneWidget);
      expect(tester.widget<ImageFiltered>(_previewFilter).imageFilter, isNot(previous));
      expect(tester.widget(find.byType(FilterEditorPanel)), same(panel));
      expect(tester.widget(_sliderFor('Hue')), same(hue));
    }

    _slide(tester, 'Blur', 0);
    await tester.pump();
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
    expect(_hintOpacity(tester), 0);
    expect(_previewFilter, findsNothing);
  });

  testWidgets('holding an unedited preview keeps its image mounted', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    final Finder preview = find.byWidgetPredicate((w) => w is Image && w.gaplessPlayback);
    final State before = tester.state(preview);

    final TestGesture hold = await tester.startGesture(tester.getCenter(preview));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Original'), findsNWidgets(2));
    expect(tester.state(preview), same(before));
    await hold.up();
    await tester.pump();
    expect(tester.state(preview), same(before));
  });

  testWidgets('slider text keeps its sign and unit and follows a locale change', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    _slide(tester, 'Hue', 90);
    _slide(tester, 'Saturation', 25);
    await tester.pump();
    expect(find.text('90°'), findsOneWidget);
    expect(find.text('+25'), findsOneWidget);
    _slide(tester, 'Saturation', -30);
    await tester.pump();
    expect(find.text('-30'), findsOneWidget);

    await tester.pumpWidget(_host(source.path, locale: const Locale('de')));
    await tester.pumpAndSettle();
    final AppLocalizations de = lookupAppLocalizations(const Locale('de'));
    final Finder hue = _rowFor(de.wallpaperFilterHue);
    expect(find.descendant(of: hue, matching: find.text('90°')), findsOneWidget);
    final PrismSlider slider = tester.widget(find.descendant(of: hue, matching: find.byType(PrismSlider)));
    expect(slider.semanticFormatterCallback!(90.4), '90');
  });

  testWidgets('drag then Reset in the same frame leaves all adjustments at zero', (tester) async {
    final File source = await createSource(tester);
    await tester.pumpWidget(_host(source.path));
    await _waitUntilReady(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    _slide(tester, 'Blur', 20);
    await tester.pump();
    final VoidCallback reset = tester.widget<IconButton>(_iconButton('Reset')).onPressed!;

    _slide(tester, 'Blur', 75);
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
    _slide(tester, 'Blur', 60);
    setWallpaper();
    await tester.pump();
    await waitForRealIo(tester, () => renderedAdjustments != null, reason: 'export received adjustment');

    expect(spendReasons, <String>['filter_Adjust']);
    expect(renderedAdjustments!.blur, closeTo(0.6, 1e-6));
    await tester.pump(const Duration(seconds: 2));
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

    _slide(tester, 'Blur', 55);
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
