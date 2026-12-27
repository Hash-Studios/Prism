import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/app_analytics.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/coins/economy_snapshot_store.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/features/ads/biz/bloc/ads_bloc.j.dart';
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/data/repositories/ads_repository_impl.dart';
import 'package:Prism/features/ads/domain/repositories/ads_repository.dart';
import 'package:Prism/features/ads/domain/usecases/ads_usecases.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_filter_screen.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:async_wallpaper/pigeon_impl_api.dart' as wallpaper_api;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart' show AdMessageCodec;
import 'package:mocktail/mocktail.dart';

import '../../../support/fake_app_analytics.dart';
import '../../../support/in_memory_local_store.dart';
import '../../../support/wait_for_real_io.dart';

const String _functionsChannel = 'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call';
const String _mediaChannel = 'dev.flutter.pigeon.Prism.PrismMediaHostApi.saveMedia';
const String _setWallpaperChannel = 'dev.flutter.pigeon.async_wallpaper.WallpaperApi.applyWallpaper';
const MethodChannel _toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
const MethodChannel _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
const StandardMessageCodec _codec = StandardMessageCodec();
const Map<String, Object> _wrongPayerRefundReply = <String, Object>{
  'success': false,
  'changed': false,
  'reason': 'failed-precondition',
};

Finder _iconButton(String tooltip) => find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton));

Widget _screenHost(String sourcePath, {AdsBloc? adsBloc}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,

  home: adsBloc == null
      ? WallpaperFilterScreen(filePath: sourcePath)
      : BlocProvider<AdsBloc>.value(
          value: adsBloc,
          child: WallpaperFilterScreen(filePath: sourcePath),
        ),
);

/// The account changes while the export loads. [fails] or [timesOut] then breaks that load.
class _SwitchAccountStore extends OfflineAssetStore {
  _SwitchAccountStore({required super.directory, required this.fails, this.timesOut = false});

  final bool fails;
  final bool timesOut;
  bool switched = false;

  @override
  Future<File> resolve(String source, {bool allowNetwork = true}) async {
    switched = true;
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'other-account'
      ..loggedIn = true;
    if (timesOut) throw TimeoutException('The export timed out');
    if (fails) throw FileSystemException('The export is gone', source);
    return File(source);
  }
}

class _MockCreateRewardedAdUseCase extends Mock implements CreateRewardedAdUseCase {}

class _MockShowRewardedAdUseCase extends Mock implements ShowRewardedAdUseCase {}

Future<Uint8List> _smallPng() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFFF0000));
  final ui.Picture picture = recorder.endRecording();
  try {
    final ui.Image image = await picture.toImage(8, 8);
    try {
      final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory economyDirectory;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  setUp(() async {
    // The coin gate asks for ad consent before it shows a prompt. The real flow needs the Google UMP plugin.
    AdConsent.instance = AdConsent(
      requestInfoUpdate: () async {},
      showFormIfRequired: () async {},
      canRequestAds: () async => true,
      privacyOptionsRequired: () async => false,
      showPrivacyOptions: () async {},
    );
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'test'
      ..loggedIn = true
      ..coins = 0;
    CoinsService.instance.balanceNotifier.value = 0;
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    economyDirectory = Directory.systemTemp.createTempSync('wallpaper_filter_economy_');
    CoinsService.instance.setEconomySnapshotStoreForTest(
      EconomySnapshotStore(store: DurableJsonStore('wallpaper_filter', directory: economyDirectory)),
    );
  });

  tearDown(() async {
    AdConsent.instance = AdConsent();
    AnalyticsRuntime.reset();
    app_state.prismUser = app_constants.createGuestPrismUser();
    await getIt.reset();
    if (economyDirectory.existsSync()) economyDirectory.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_mediaChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_setWallpaperChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_toastChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      null,
    );
  });

  testWidgets('spends before saving an edited download and ignores same-frame duplicate actions', (tester) async {
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_gate_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);

    final Completer<void> allowSpend = Completer<void>();
    final Completer<void> spendStarted = Completer<void>();
    final Completer<void> mediaSaved = Completer<void>();
    var spendCalls = 0;
    var saveCalls = 0;
    SaveMediaRequest? savedRequest;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        spendCalls++;
        if (!spendStarted.isCompleted) spendStarted.complete();
        await allowSpend.future;
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{'success': true, 'changed': false, 'previousBalance': 0, 'currentBalance': 0, 'delta': 0},
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_mediaChannel, (
      message,
    ) async {
      saveCalls++;
      final List<Object?> arguments = PrismMediaHostApi.pigeonChannelCodec.decodeMessage(message)! as List<Object?>;
      savedRequest = arguments.single! as SaveMediaRequest;
      mediaSaved.complete();
      return PrismMediaHostApi.pigeonChannelCodec.encodeMessage(<Object?>[OperationResult(success: true)]);
    });

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();

    final IconButton download = tester.widget<IconButton>(_iconButton('Download'));
    final IconButton set = tester.widget<IconButton>(_iconButton('Set as wallpaper'));
    download.onPressed!();
    download.onPressed!();
    set.onPressed!();
    set.onPressed!();
    await tester.pump();
    await _waitForSignal(tester, spendStarted, 'premium filter spend starts');

    expect(spendCalls, 1);
    expect(saveCalls, 0);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
    expect(tester.widget<IconButton>(_iconButton('Set as wallpaper')).onPressed, isNull);
    final Finder firstSlider = find.byType(Slider).first;
    final double sliderBefore = tester.widget<Slider>(firstSlider).value;
    await tester.drag(firstSlider, const Offset(80, 0), warnIfMissed: false);
    await tester.pump();
    expect(tester.widget<Slider>(firstSlider).value, sliderBefore);

    allowSpend.complete();
    await _waitForSignal(tester, mediaSaved, 'native media save completes');
    expect(savedRequest?.kind, SaveMediaKind.wallpaper);
    await waitForRealIo(
      tester,
      () => tester.widget<IconButton>(_iconButton('Reset')).onPressed != null,
      reason: 'editor re-enabled after native save',
    );
    expect(spendCalls, 1);
    expect(saveCalls, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final bool disposeDuringSpend in <bool>[true, false]) {
    testWidgets(
      disposeDuringSpend
          ? 'does not save an edited image when the screen is disposed during the spend'
          : 'refunds a filter spend when the editor source changes during the spend',
      (tester) async {
        final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_gate_dispose_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final File source = File('${directory.path}/source.png');
        source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
        final File replacement = File('${directory.path}/replacement.png')..writeAsBytesSync(source.readAsBytesSync());

        final Completer<void> allowSpend = Completer<void>();
        final Completer<void> spendStarted = Completer<void>();
        app_state.prismUser.coins = 20;
        CoinsService.instance.balanceNotifier.value = 20;
        var saveCalls = 0;
        var refundCalls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          _toastChannel,
          (_) async => true,
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          _pathProviderChannel,
          (_) async => directory.path,
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
          message,
        ) async {
          final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
          final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
          if (call['functionName'] == 'spendCoins') {
            spendStarted.complete();
            await allowSpend.future;
            return _codec.encodeMessage(<Object?>[
              <String, Object?>{
                'success': true,
                'changed': true,
                'previousBalance': 20,
                'currentBalance': 15,
                'delta': -CoinPolicy.premiumFilter,
                'transactionId': 'disposed-filter-spend',
              },
            ]);
          }
          if (call['functionName'] == 'awardCoins') {
            refundCalls++;
            if (app_state.prismUser.id != 'test') {
              return _codec.encodeMessage(<Object?>[_wrongPayerRefundReply]);
            }
            final Map<Object?, Object?> parameters = call['parameters']! as Map<Object?, Object?>;
            expect(parameters['transactionId'], 'disposed-filter-spend');
            return _codec.encodeMessage(<Object?>[
              <String, Object?>{
                'success': true,
                'changed': true,
                'previousBalance': 15,
                'currentBalance': 20,
                'delta': CoinPolicy.premiumFilter,
              },
            ]);
          }
          fail('Unexpected callable: ${call['functionName']}');
        });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_mediaChannel, (
          _,
        ) async {
          saveCalls++;
          return PrismMediaHostApi.pigeonChannelCodec.encodeMessage(<Object?>[OperationResult(success: true)]);
        });

        await tester.pumpWidget(_screenHost(source.path));
        await _waitForEditorReady(tester);
        await _tapInvert(tester);
        await tester.tap(_iconButton('Download'));
        await tester.pump();
        await _waitForSignal(tester, spendStarted, 'premium filter spend before screen disposal');

        await tester.pumpWidget(disposeDuringSpend ? const SizedBox() : _screenHost(replacement.path));
        allowSpend.complete();
        await _waitForCount(
          tester,
          () => refundCalls,
          1,
          disposeDuringSpend ? 'refund after screen disposal' : 'refund after editor source changes',
        );
        await _waitForCount(tester, () => CoinsService.instance.balanceNotifier.value, 20, 'refunded balance');

        expect(saveCalls, 0);
        expect(refundCalls, 1);
        expect(CoinsService.instance.balanceNotifier.value, 20);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('refunds a failed export and charges again on the next attempt', (tester) async {
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_gate_refund_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
    app_state.prismUser.coins = 20;
    CoinsService.instance.balanceNotifier.value = 20;

    var spendCalls = 0;
    var refundCalls = 0;
    var saveCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      switch (call['functionName']) {
        case 'spendCoins':
          spendCalls++;
          return _codec.encodeMessage(<Object?>[
            <String, Object?>{
              'success': true,
              'changed': true,
              'previousBalance': 20,
              'currentBalance': 15,
              'delta': -CoinPolicy.premiumFilter,
              'transactionId': 'filter-spend-$spendCalls',
            },
          ]);
        case 'awardCoins':
          refundCalls++;
          if (app_state.prismUser.id != 'test') {
            return _codec.encodeMessage(<Object?>[_wrongPayerRefundReply]);
          }
          final Map<Object?, Object?> parameters = call['parameters']! as Map<Object?, Object?>;
          expect(parameters['action'], 'refund');
          expect(parameters['transactionId'], 'filter-spend-1');
          return _codec.encodeMessage(<Object?>[
            <String, Object?>{
              'success': true,
              'changed': true,
              'previousBalance': 15,
              'currentBalance': 20,
              'delta': CoinPolicy.premiumFilter,
            },
          ]);
        default:
          fail('Unexpected callable: ${call['functionName']}');
      }
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_mediaChannel, (_) async {
      saveCalls++;
      return PrismMediaHostApi.pigeonChannelCodec.encodeMessage(<Object?>[OperationResult(success: saveCalls > 1)]);
    });

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);

    await tester.tap(_iconButton('Download'));
    await _waitForCount(tester, () => saveCalls, 1, 'first native save');
    await _waitForCount(tester, () => refundCalls, 1, 'failed export refund');
    expect(spendCalls, 1);
    expect(CoinsService.instance.balanceNotifier.value, 20);
    await _waitForEditorReady(tester);

    AnalyticsRuntime.instance = _ThrowOnDownloadAnalytics();
    await tester.tap(_iconButton('Download'));
    await _waitForCount(tester, () => saveCalls, 2, 'second native save');
    await _waitForEditorReady(tester);

    expect(spendCalls, 2, reason: 'a failed export must not unlock premium filters for this session');
    expect(refundCalls, 1);
    expect(CoinsService.instance.balanceNotifier.value, 15);

    await tester.tap(_iconButton('Download'));
    await _waitForCount(tester, () => saveCalls, 3, 'session-unlocked native save');
    await _waitForEditorReady(tester);

    expect(spendCalls, 2, reason: 'a successful export should unlock later exports in this session');
    expect(refundCalls, 1);
    expect(CoinsService.instance.balanceNotifier.value, 15);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not refund after native wallpaper set succeeds but analytics throws', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_set_analytics_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
    app_state.prismUser.coins = 20;
    CoinsService.instance.balanceNotifier.value = 20;

    var spendCalls = 0;
    var refundCalls = 0;
    var setCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        spendCalls++;
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': 20,
            'currentBalance': 15,
            'delta': -CoinPolicy.premiumFilter,
            'transactionId': 'set-filter-spend',
          },
        ]);
      }
      if (call['functionName'] == 'awardCoins') {
        refundCalls++;
        if (app_state.prismUser.id != 'test') {
          return _codec.encodeMessage(<Object?>[_wrongPayerRefundReply]);
        }
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': 15,
            'currentBalance': 20,
            'delta': CoinPolicy.premiumFilter,
          },
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });
    const MessageCodec<Object?> wallpaperCodec = wallpaper_api.WallpaperApi.pigeonChannelCodec;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_setWallpaperChannel, (
      _,
    ) async {
      setCalls++;
      return wallpaperCodec.encodeMessage(<Object?>[
        wallpaper_api.OperationResultData(
          status: wallpaper_api.OperationStatusData.applied,
          requestedTarget: wallpaper_api.WallpaperTargetData.home,
          home: wallpaper_api.TargetResultData(status: wallpaper_api.TargetStatusData.applied),
        ),
      ]);
    });

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(_iconButton('Set as wallpaper'));
    await waitForRealIo(
      tester,
      () => find.byKey(const ValueKey<String>('set-screen-set')).evaluate().isNotEmpty,
      reason: 'Set screen open',
    );
    await tester.pump(const Duration(milliseconds: 500));

    AnalyticsRuntime.instance = _ThrowOnSetWallpaperAnalytics();
    await tester.tap(find.byKey(const ValueKey<String>('set-screen-set')));
    await _waitForCount(tester, () => setCalls, 1, 'native wallpaper set');
    await tester.pump(const Duration(milliseconds: 100));

    expect(spendCalls, 1);
    expect(refundCalls, 0);
    expect(CoinsService.instance.balanceNotifier.value, 15);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  for (final String editAfterFailure in <String>[
    'unchanged',
    'reset',
    'add',
    'tap during refund',
    'switch account during refund',
    'replace source during refund',
    'close during refund',
  ]) {
    final bool resetAfterFailure = editAfterFailure == 'reset';
    final bool addAfterFailure = editAfterFailure == 'add';
    final bool tapDuringRefund = editAfterFailure.endsWith('during refund');
    final bool cancelPending = tapDuringRefund && editAfterFailure != 'tap during refund';
    testWidgets(
      cancelPending
          ? 'cancels queued Set with phone on $editAfterFailure'
          : tapDuringRefund
          ? 'a Set with phone tap while the failed set is refunded runs after the refund (#545)'
          : addAfterFailure
          ? 'a free set with the phone does not charge a filter added after export'
          : resetAfterFailure
          ? 'a premium filter set with the phone charges the exported filter after reset (#545)'
          : 'a premium filter set with the phone after a refused lock screen is charged again (#545)',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_set_phone_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final File source = File('${directory.path}/source.png');
        source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
        app_state.prismUser.coins = 20;
        CoinsService.instance.balanceNotifier.value = 20;
        final originalOpener = SetWallpaperFlow.screenOpener;
        SetWallpaperFlow.screenOpener = (context, request) async => const SetWallpaperChoice(WallpaperTarget.lock);
        addTearDown(() => SetWallpaperFlow.screenOpener = originalOpener);

        var spendCalls = 0;
        var refundCalls = 0;
        var setCalls = 0;
        var balance = 20;
        final Completer<void> refundGate = Completer<void>();
        if (!tapDuringRefund) refundGate.complete();
        const MethodChannel cropChannel = MethodChannel('prism/wallpaper_crop');
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(_toastChannel, (_) async => true);
        messenger.setMockMethodCallHandler(_pathProviderChannel, (_) async => directory.path);
        messenger.setMockMethodCallHandler(
          cropChannel,
          (_) async => 'content://com.hash.prism.wallpaper_crop/edit.png',
        );
        addTearDown(() => messenger.setMockMethodCallHandler(cropChannel, null));
        messenger.setMockMessageHandler(_functionsChannel, (message) async {
          final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
          final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
          final bool spend = call['functionName'] == 'spendCoins';
          if (spend) {
            final parameters = call['parameters']! as Map<Object?, Object?>;
            expect(parameters['sourceTag'], 'coins.filter.set.spend');
            if (!addAfterFailure) expect(parameters['reason'], 'filter_Invert');
          }
          if (!spend && call['functionName'] != 'awardCoins') fail('Unexpected callable: ${call['functionName']}');
          spend ? spendCalls++ : refundCalls++;
          if (!spend) await refundGate.future;
          final int previous = balance;
          balance += spend ? -CoinPolicy.premiumFilter : CoinPolicy.premiumFilter;
          return _codec.encodeMessage(<Object?>[
            <String, Object?>{
              'success': true,
              'changed': true,
              'previousBalance': previous,
              'currentBalance': balance,
              'delta': spend ? -CoinPolicy.premiumFilter : CoinPolicy.premiumFilter,
              if (spend) 'transactionId': 'phone-filter-spend-$spendCalls',
            },
          ]);
        });
        const MessageCodec<Object?> wallpaperCodec = wallpaper_api.WallpaperApi.pigeonChannelCodec;
        messenger.setMockMessageHandler(_setWallpaperChannel, (_) async {
          setCalls++;
          final bool phoneScreen = setCalls > 2;
          return wallpaperCodec.encodeMessage(<Object?>[
            wallpaper_api.OperationResultData(
              status: phoneScreen
                  ? wallpaper_api.OperationStatusData.awaitingUserConfirmation
                  : wallpaper_api.OperationStatusData.failed,
              requestedTarget: wallpaper_api.WallpaperTargetData.lock,
              errorCode: phoneScreen ? null : 'wallpaper-apply-failed',
            ),
          ]);
        });

        await tester.pumpWidget(_screenHost(source.path));
        await _waitForEditorReady(tester);
        await _tapInvert(tester);
        if (addAfterFailure) {
          await tester.tap(_iconButton('Reset'));
          await tester.pump();
        }
        final VoidCallback downloadAction = tester.widget<IconButton>(_iconButton('Download')).onPressed!;
        await tester.tap(_iconButton('Set as wallpaper'));
        if (!addAfterFailure) {
          await _waitForCount(tester, () => refundCalls, 1, 'refund of the failed lock screen set');
        }
        await waitForRealIo(
          tester,
          () => find.text('Set with phone').evaluate().isNotEmpty,
          reason: 'Set with phone action',
        );
        await tester.pump(const Duration(milliseconds: 500));
        if (tapDuringRefund) {
          final VoidCallback phoneSet = tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed;
          phoneSet();
          phoneSet();
          downloadAction();
          await tester.pump();
          expect(spendCalls, 1, reason: 'duplicate phone taps and another action wait for the refund');
          expect(setCalls, 2, reason: 'the phone set waits for the refund');
          if (editAfterFailure == 'switch account during refund') {
            app_state.prismUser = app_constants.createGuestPrismUser()
              ..id = 'another-user'
              ..loggedIn = true
              ..coins = 20;
          } else if (editAfterFailure == 'replace source during refund') {
            final File replacement = File('${directory.path}/replacement.png')
              ..writeAsBytesSync(source.readAsBytesSync());
            await tester.pumpWidget(_screenHost(replacement.path));
          } else if (editAfterFailure == 'close during refund') {
            await tester.pumpWidget(const SizedBox());
          }
          refundGate.complete();
          if (cancelPending) {
            if (editAfterFailure != 'close during refund') {
              await waitForRealIo(
                tester,
                () => tester.widget<PopScope>(find.byType(PopScope)).canPop,
                reason: 'original coin gate finishes without a phone set',
              );
            }
            await tester.pump(const Duration(seconds: 2));
            expect(setCalls, 2);
            expect(spendCalls, 1);
            expect(refundCalls, 1);
            if (editAfterFailure == 'switch account during refund') {
              app_state.prismUser = app_constants.createGuestPrismUser()
                ..id = 'test'
                ..loggedIn = true;
              bool retried = false;
              final Future<void> retry = CoinsService.instance.retryPendingRefunds().then((_) => retried = true);
              await waitForRealIo(tester, () => retried, reason: 'payer refund retry completes');
              await retry;
              await tester.pump(const Duration(seconds: 2));
            }
            await tester.pumpWidget(const SizedBox());
            await waitForRealIo(
              tester,
              () => directory
                  .listSync(recursive: true)
                  .whereType<File>()
                  .every((file) => !file.path.endsWith('/edited.png')),
              reason: 'retained phone export removed after disposal',
            );
            return;
          }
          await _waitForCount(tester, () => setCalls, 3, 'phone wallpaper screen request after the refund');
          await tester.pump(const Duration(milliseconds: 100));
          expect(spendCalls, 2);
          expect(refundCalls, 1);
          expect(CoinsService.instance.balanceNotifier.value, 15);
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpWidget(const SizedBox());
          await waitForRealIo(
            tester,
            () => directory
                .listSync(recursive: true)
                .whereType<File>()
                .every((file) => !file.path.endsWith('/edited.png')),
            reason: 'phone export removed after successful phone set and disposal',
          );
          return;
        }

        await _waitForEditorReady(tester);
        if (addAfterFailure) {
          await tester.tap(find.text('Adjust'));
          await tester.pumpAndSettle();
          await tester.drag(find.byType(Slider).first, const Offset(80, 0));
          await tester.pump();
          expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNotNull);
        }
        if (resetAfterFailure) {
          await tester.tap(_iconButton('Reset'));
          await tester.pump();
          expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
        }

        await tester.tap(find.text('Set with phone'));
        await _waitForCount(tester, () => setCalls, 3, 'phone wallpaper screen request');
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          spendCalls,
          addAfterFailure ? 0 : 2,
          reason: resetAfterFailure ? 'charge the exported filtered image after reset' : 'charge fallback',
        );
        expect(refundCalls, addAfterFailure ? 0 : 1);
        expect(CoinsService.instance.balanceNotifier.value, addAfterFailure ? 20 : 15);
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }

  testWidgets('reports a failure, not success, when the account changes while set options are open', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_set_account_switch_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
    app_state.prismUser.coins = 20;
    CoinsService.instance.balanceNotifier.value = 20;

    var spendCalls = 0;
    var refundCalls = 0;
    final refundUsers = <String>[];
    final refundTransactions = <String>[];
    var setCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        spendCalls++;
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': 20,
            'currentBalance': 15,
            'delta': -CoinPolicy.premiumFilter,
            'transactionId': 'switch-filter-spend',
          },
        ]);
      }
      if (call['functionName'] == 'awardCoins') {
        refundCalls++;
        refundUsers.add(app_state.prismUser.id);
        final Map<Object?, Object?> parameters = call['parameters']! as Map<Object?, Object?>;
        refundTransactions.add(parameters['transactionId']! as String);
        expect(parameters['action'], 'refund');
        if (app_state.prismUser.id != 'test') {
          return _codec.encodeMessage(<Object?>[_wrongPayerRefundReply]);
        }
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': 15,
            'currentBalance': 20,
            'delta': CoinPolicy.premiumFilter,
          },
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_setWallpaperChannel, (
      _,
    ) async {
      setCalls++;
      return null;
    });

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(_iconButton('Set as wallpaper'));
    await waitForRealIo(
      tester,
      () => find.byKey(const ValueKey<String>('set-screen-set')).evaluate().isNotEmpty,
      reason: 'Set screen open',
    );
    await tester.pump(const Duration(milliseconds: 500));

    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'other-account'
      ..loggedIn = true;
    await tester.tap(find.byTooltip(AppLocalizationsEn().setScreenClose));
    await waitForRealIo(
      tester,
      () =>
          refundCalls > 0 ||
          getIt<SettingsLocalDataSource>()
              .get<String>('pendingAiRefunds', defaultValue: '')
              .contains('switch-filter-spend'),
      reason: 'refund queued for the payer after the account changed',
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(spendCalls, 1);
    expect(refundCalls, 0);
    expect(setCalls, 0);
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'test'
      ..loggedIn = true;
    await tester.runAsync(() => CoinsService.instance.retryPendingRefunds());

    expect(refundCalls, 1);
    expect(refundUsers, <String>['test']);
    expect(refundTransactions, <String>['switch-filter-spend']);
    expect(getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: ''), isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  group('a paid filter Set', () {
    late int spendCalls;
    late List<String> refundUsers;
    late List<String> toastMessages;
    late int setCalls;

    Future<void> pressSet(
      WidgetTester tester, {
      required SetWallpaperChoice? choice,
      OfflineAssetStore? store,
      Future<ByteData?> Function(ByteData? message)? onSetChannel,
    }) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_paid_set_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final File source = File('${directory.path}/source.png');
      source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
      app_state.prismUser.coins = 20;
      CoinsService.instance.balanceNotifier.value = 20;
      final originalOpener = SetWallpaperFlow.screenOpener;
      SetWallpaperFlow.screenOpener = (_, _) async => choice;
      addTearDown(() => SetWallpaperFlow.screenOpener = originalOpener);
      OfflineAssetStore.testOverride = store;
      addTearDown(() => OfflineAssetStore.testOverride = null);
      spendCalls = 0;
      setCalls = 0;
      refundUsers = <String>[];
      toastMessages = <String>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_toastChannel, (call) async {
        if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        return true;
      });
      messenger.setMockMethodCallHandler(_pathProviderChannel, (_) async => directory.path);
      messenger.setMockMessageHandler(_functionsChannel, (message) async {
        final Map<Object?, Object?> call =
            (_codec.decodeMessage(message)! as List<Object?>).single! as Map<Object?, Object?>;
        final bool spend = call['functionName'] == 'spendCoins';
        if (spend) {
          spendCalls++;
        } else {
          final Map<Object?, Object?> parameters = call['parameters']! as Map<Object?, Object?>;
          expect(parameters['action'], 'refund');
          expect(parameters['transactionId'], 'paid-filter-set');
          refundUsers.add(app_state.prismUser.id);
        }
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': true,
            'changed': true,
            'previousBalance': spend ? 20 : 15,
            'currentBalance': spend ? 15 : 20,
            'delta': spend ? -CoinPolicy.premiumFilter : CoinPolicy.premiumFilter,
            if (spend) 'transactionId': 'paid-filter-set',
          },
        ]);
      });
      messenger.setMockMessageHandler(
        _setWallpaperChannel,
        onSetChannel ??
            (_) async {
              setCalls++;
              return wallpaper_api.WallpaperApi.pigeonChannelCodec.encodeMessage(<Object?>[
                wallpaper_api.OperationResultData(
                  status: wallpaper_api.OperationStatusData.cancelled,
                  requestedTarget: wallpaper_api.WallpaperTargetData.home,
                ),
              ]);
            },
      );
      await tester.pumpWidget(_screenHost(source.path));
      await _waitForEditorReady(tester);
      await _tapInvert(tester);
      await tester.tap(_iconButton('Set as wallpaper'));
    }

    String queuedRefunds() => getIt<SettingsLocalDataSource>().get<String>('pendingAiRefunds', defaultValue: '');

    for (final bool loadFails in <bool>[true, false]) {
      testWidgets(
        'is refunded to the payer when the account changes and ${loadFails ? 'the load fails' : 'the image loaded'}',
        (tester) async {
          final _SwitchAccountStore store = _SwitchAccountStore(directory: economyDirectory, fails: loadFails);
          await pressSet(tester, choice: const SetWallpaperChoice(WallpaperTarget.home), store: store);
          await waitForRealIo(tester, () => store.switched, reason: 'the account changes during the load');
          await waitForRealIo(
            tester,
            () => queuedRefunds().contains('paid-filter-set'),
            reason: 'refund queued for the payer',
          );
          await tester.pump(const Duration(milliseconds: 100));

          expect(spendCalls, 1);
          expect(setCalls, 0, reason: 'nothing is set for the account that left');
          expect(refundUsers, isEmpty);
          final AppLocalizationsEn l10n = AppLocalizationsEn();
          expect(toastMessages, isNot(contains(l10n.coreWallpaperErrorGeneric)));
          expect(find.text(l10n.coreWallpaperErrorGeneric), findsNothing);

          app_state.prismUser = app_constants.createGuestPrismUser()
            ..id = 'test'
            ..loggedIn = true;
          await tester.runAsync(() => CoinsService.instance.retryPendingRefunds());
          expect(refundUsers, <String>['test']);
          expect(queuedRefunds(), isEmpty);
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }

    for (final (String name, SetWallpaperChoice? choice, int native) in <(String, SetWallpaperChoice?, int)>[
      ('the target picker', null, 0),
      ('the phone wallpaper screen', const SetWallpaperChoice(WallpaperTarget.home), 1),
    ]) {
      testWidgets('is not a failure when the user closes $name', (tester) async {
        await pressSet(tester, choice: choice);
        await waitForRealIo(tester, () => spendCalls == 1 && setCalls == native, reason: 'paid Set runs');
        await _waitForEditorReady(tester);

        expect(refundUsers, isEmpty);
        expect(queuedRefunds(), isEmpty);
        expect(CoinsService.instance.balanceNotifier.value, 15);
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('is refunded silently when the account changes and the load times out', (tester) async {
      final _SwitchAccountStore store = _SwitchAccountStore(directory: economyDirectory, fails: false, timesOut: true);
      await pressSet(tester, choice: const SetWallpaperChoice(WallpaperTarget.home), store: store);
      await waitForRealIo(tester, () => store.switched, reason: 'the account changes during the load');
      await waitForRealIo(
        tester,
        () => queuedRefunds().contains('paid-filter-set'),
        reason: 'refund queued for the payer',
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(spendCalls, 1);
      expect(setCalls, 0);
      final AppLocalizationsEn l10n = AppLocalizationsEn();
      expect(toastMessages, isNot(contains(l10n.coreWallpaperErrorTimeout)));
      expect(find.text(l10n.coreWallpaperErrorTimeout), findsNothing);
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'test'
        ..loggedIn = true;
      await tester.runAsync(() => CoinsService.instance.retryPendingRefunds());
      expect(refundUsers, <String>['test']);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'keeps the charge without messaging, popping, or unlocking for the new account when apply finishes after switch',
      (tester) async {
        final Completer<void> applyGate = Completer<void>();
        final Completer<void> applyStarted = Completer<void>();
        await pressSet(
          tester,
          choice: const SetWallpaperChoice(WallpaperTarget.home),
          onSetChannel: (_) async {
            setCalls++;
            if (!applyStarted.isCompleted) applyStarted.complete();
            await applyGate.future;
            return wallpaper_api.WallpaperApi.pigeonChannelCodec.encodeMessage(<Object?>[
              wallpaper_api.OperationResultData(
                status: wallpaper_api.OperationStatusData.applied,
                requestedTarget: wallpaper_api.WallpaperTargetData.home,
                home: wallpaper_api.TargetResultData(status: wallpaper_api.TargetStatusData.applied),
              ),
            ]);
          },
        );
        await waitForRealIo(tester, () => applyStarted.isCompleted, reason: 'native apply started');
        app_state.prismUser = app_constants.createGuestPrismUser()
          ..id = 'other-account'
          ..loggedIn = true
          ..coins = 20;
        CoinsService.instance.balanceNotifier.value = 20;
        applyGate.complete();
        await _waitForEditorReady(tester);
        await tester.pump(const Duration(milliseconds: 100));

        final AppLocalizationsEn l10n = AppLocalizationsEn();
        expect(spendCalls, 1);
        expect(refundUsers, isEmpty);
        expect(queuedRefunds(), isEmpty);
        expect(toastMessages, isNot(contains(l10n.coreWallpaperApplied)));
        expect(find.byType(WallpaperFilterScreen), findsOneWidget);

        await tester.tap(_iconButton('Set as wallpaper'));
        await waitForRealIo(tester, () => spendCalls == 2, reason: 'new account is charged rather than unlocked');
        // The export has a 30 second limit timer, so the test ends only after the second wallpaper is set.
        await waitForRealIo(tester, () => setCalls == 2, reason: 'the second set finishes');
        await _waitForEditorReady(tester);
        await tester.pump(const Duration(seconds: 2));
      },
    );
  });

  testWidgets('keeps filter retry tags extended after an ad credit is still insufficient', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_gate_retry_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
    final _MockCreateRewardedAdUseCase createAd = _MockCreateRewardedAdUseCase();
    final _MockShowRewardedAdUseCase showAd = _MockShowRewardedAdUseCase();
    final AdsBloc adsBloc = AdsBloc(createAd, showAd);
    addTearDown(adsBloc.close);
    getIt.registerSingleton<AdsRepository>(AdsRepositoryImpl());
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const adsChannel = 'plugins.flutter.io/google_mobile_ads';
    final adsCodec = StandardMethodCodec(AdMessageCodec());
    final nativeMethods = <String>[];
    Future<void> adEvent(int id, String event, {RewardItem? reward}) async {
      final done = Completer<void>();
      messenger.handlePlatformMessage(
        adsChannel,
        adsCodec.encodeMethodCall(
          MethodCall('onAdEvent', <String, Object?>{
            'adId': id,
            'eventName': event,
            if (reward != null) 'rewardItem': reward,
          }),
        ),
        (_) => done.complete(),
      );
      await done.future;
    }

    messenger.setMockMessageHandler(adsChannel, (message) async {
      final call = adsCodec.decodeMethodCall(message);
      nativeMethods.add(call.method);
      if (call.method == 'MobileAds#initialize') {
        return adsCodec.encodeSuccessEnvelope(InitializationStatus(<String, AdapterStatus>{}));
      }
      if (call.method == 'setServerSideVerificationOptions') {
        final options = (call.arguments as Map)['serverSideVerificationOptions'] as ServerSideVerificationOptions;
        expect(options.userId, 'test');
        expect(options.customData, 'signed-token');
      }
      if (call.method == 'loadRewardedAd') {
        scheduleMicrotask(() => adEvent((call.arguments as Map)['adId'] as int, 'onAdLoaded'));
      }
      if (call.method == 'showAdWithoutView') {
        final id = (call.arguments as Map)['adId'] as int;
        scheduleMicrotask(() async {
          await adEvent(id, 'onRewardedAdUserEarnedReward', reward: RewardItem(999, 'untrusted'));
          expect(CoinsService.instance.balanceNotifier.value, 0);
          await adEvent(id, 'onAdDismissedFullScreenContent');
        });
      }
      return const StandardMethodCodec().encodeSuccessEnvelope(null);
    });
    addTearDown(() => messenger.setMockMessageHandler(adsChannel, null));
    app_state.prismUser.coins = 0;
    CoinsService.instance.balanceNotifier.value = 0;
    final FakeAppAnalytics testAnalytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = testAnalytics;

    final List<String> spendTags = <String>[];
    final List<String> awardTags = <String>[];
    final sessionCalls = <String>[];
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      final Map<Object?, Object?> parameters = call['parameters']! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        spendTags.add(parameters['sourceTag']! as String);
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': false,
            'changed': false,
            'previousBalance': spendTags.length == 1 ? 0 : 10,
            'currentBalance': spendTags.length == 1 ? 0 : 10,
            'delta': 0,
            'insufficientBalance': true,
          },
        ]);
      }
      if (call['functionName'] == 'awardCoins') {
        awardTags.add(parameters['sourceTag']! as String);
        fail('Receipt-free awards must not be used');
      }
      if (call['functionName'] == 'beginRewardedSession') {
        sessionCalls.add('begin');
        expect(parameters['placement'], 'coins.filter.download.watch_and_retry.rewarded_ad');
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'version': 1,
            'status': 'reserved',
            'sessionId': 'filter-session',
            'userId': 'test',
            'customData': 'signed-token',
            'adUnitId': 'server-unit',
            'rewardCoins': CoinsService.instance.adsRewardNow,
            'showBeforeMs': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
            'callbackBeforeMs': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
            'adsRemaining': 3,
          },
        ]);
      }
      if (call['functionName'] == 'getRewardedSession') {
        sessionCalls.add('status');
        expect(parameters['sessionId'], 'filter-session');
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'version': 1,
            'status': 'settled',
            'sessionId': 'filter-session',
            'rewardCoins': 10,
            'currentBalance': 10,
            'adsRemaining': 3,
          },
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });

    await tester.pumpWidget(_screenHost(source.path, adsBloc: adsBloc));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(_iconButton('Download'));
    await _waitForText(tester, 'Need coins for premium filter');
    await tester.tap(find.textContaining('Watch a video'));
    await _waitForCount(tester, () => spendTags.length, 2, 'retry spend');
    await _waitForText(tester, 'Need coins for premium filter');

    expect(spendTags, <String>['coins.filter.download.spend', 'coins.filter.download.watch_and_retry.retry.spend']);
    expect(awardTags, isEmpty);
    expect(sessionCalls, <String>['begin', 'status']);
    expect(CoinsService.instance.confirmedRewardCoins('filter-session'), 10);
    expect(CoinsService.instance.balanceNotifier.value, 10);
    expect(
      nativeMethods.indexOf('setServerSideVerificationOptions'),
      lessThan(nativeMethods.indexOf('showAdWithoutView')),
    );
    expect(
      testAnalytics.events.whereType<CoinPremiumFilterSpendAttemptEvent>().map((event) => event.sourceTag),
      <String>['coins.filter.download', 'coins.filter.download.watch_and_retry.retry'],
    );
    expect(testAnalytics.events.whereType<CoinLowBalanceNudgeShownEvent>().map((event) => event.sourceTag), <String>[
      'coins.filter.download.low_balance_nudge',
      'coins.filter.download.watch_and_retry.retry.low_balance_nudge',
    ]);
    expect(
      testAnalytics.events.whereType<CoinFilterWatchAndRetryUsedEvent>().single.sourceTag,
      'coins.filter.download.watch_and_retry',
    );
    expect(settings.get<int>('settledRewardSession.test.filter-session', defaultValue: 0), 10);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the edited export while set options are open and deletes it when canceled', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_set_cancel_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);
    app_state.prismUser.premium = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(_iconButton('Set as wallpaper'));

    final Finder setButton = find.byKey(const ValueKey<String>('set-screen-set'));
    await waitForRealIo(tester, () => setButton.evaluate().isNotEmpty, reason: 'Set screen open');
    expect(setButton, findsOneWidget);

    final List<File> editedFiles = directory
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('/edited.png'))
        .toList();
    expect(editedFiles, hasLength(1));
    final File editedFile = editedFiles.single;
    expect(editedFile.existsSync(), isTrue);
    expect(tester.widget<IconButton>(_iconButton('Reset')).onPressed, isNull);
    expect(tester.widget<IconButton>(_iconButton('Set as wallpaper')).onPressed, isNull);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip(AppLocalizationsEn().setScreenClose));
    await tester.pump(const Duration(milliseconds: 300));
    final Finder resetButton = _iconButton('Reset');
    await waitForRealIo(
      tester,
      () => !editedFile.existsSync() && tester.widget<IconButton>(resetButton).onPressed != null,
      reason: 'canceled export removed and editor re-enabled',
    );

    expect(editedFile.existsSync(), isFalse);
    expect(Directory(editedFile.parent.path).existsSync(), isFalse);
    expect(tester.widget<IconButton>(resetButton).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('hides the watch-ad option on the filter coin sheet during a no-fill cooldown', (tester) async {
    final Directory directory = Directory.systemTemp.createTempSync('wallpaper_filter_no_fill_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final File source = File('${directory.path}/source.png');
    source.writeAsBytesSync((await tester.runAsync(_smallPng))!);

    app_state.prismUser.coins = 0;
    CoinsService.instance.balanceNotifier.value = 0;
    CoinGate.lastNoFillAt = DateTime.now();
    addTearDown(() => CoinGate.lastNoFillAt = null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _toastChannel,
      (_) async => true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _pathProviderChannel,
      (_) async => directory.path,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(_functionsChannel, (
      message,
    ) async {
      final List<Object?> arguments = _codec.decodeMessage(message)! as List<Object?>;
      final Map<Object?, Object?> call = arguments.single! as Map<Object?, Object?>;
      if (call['functionName'] == 'spendCoins') {
        return _codec.encodeMessage(<Object?>[
          <String, Object?>{
            'success': false,
            'changed': false,
            'insufficientBalance': true,
            'previousBalance': 0,
            'currentBalance': 0,
            'delta': 0,
          },
        ]);
      }
      fail('Unexpected callable: ${call['functionName']}');
    });

    await tester.pumpWidget(_screenHost(source.path));
    await _waitForEditorReady(tester);
    await _tapInvert(tester);
    await tester.tap(_iconButton('Download'));
    await _waitForText(tester, 'See Prism Pro');
    expect(find.textContaining('No ad is available right now.'), findsOneWidget);
    expect(find.textContaining('Watch a video'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(seconds: 1));
  });
}

Future<void> _waitForEditorReady(WidgetTester tester) async {
  await waitForRealIo(tester, () {
    expect(find.text("Couldn't open this wallpaper."), findsNothing);
    final Finder preview = find.descendant(of: find.byType(AspectRatio).first, matching: find.byType(RawImage));
    return tester.widget<PopScope>(find.byType(PopScope)).canPop &&
        tester.widget<IconButton>(_iconButton('Download')).onPressed != null &&
        preview.evaluate().isNotEmpty &&
        tester.widget<RawImage>(preview).image != null;
  }, reason: 'decoded editor preview and enabled Download');
  await tester.pumpAndSettle();
}

Future<void> _tapInvert(WidgetTester tester) async {
  final Finder filters = find.byType(ListView).first;
  for (var attempt = 0; attempt < 6 && find.text('Invert').evaluate().isEmpty; attempt++) {
    await tester.drag(filters, const Offset(-600, 0));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text('Invert'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Invert'));
  await tester.pump();
  await _waitForEditorReady(tester);
}

Future<void> _waitForSignal(WidgetTester tester, Completer<void> signal, String reason) async {
  await waitForRealIo(tester, () => signal.isCompleted, reason: reason);
  await signal.future;
}

Future<void> _waitForCount(WidgetTester tester, int Function() read, int expected, String description) async {
  await waitForRealIo(tester, () => read() >= expected, reason: description);
  expect(read(), expected, reason: description);
}

Future<void> _waitForText(WidgetTester tester, String text) async {
  await waitForRealIo(tester, () => find.text(text).evaluate().isNotEmpty, reason: 'dialog "$text"');
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.text(text), findsOneWidget);
}

class _ThrowOnDownloadAnalytics extends NoopAppAnalytics {
  @override
  Future<void> track(AnalyticsEvent event) {
    if (event is DownloadWallpaperEvent) throw StateError('analytics unavailable');
    return super.track(event);
  }
}

class _ThrowOnSetWallpaperAnalytics extends NoopAppAnalytics {
  @override
  Future<void> track(AnalyticsEvent event) {
    if (event is SetWallEvent) throw StateError('analytics unavailable');
    return super.track(event);
  }
}
