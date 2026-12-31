import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/ios_wallpaper_guide.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/ads.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/offline_asset_fixture.dart';
import '../../support/profile_user_fixture.dart';

class _ThrowingSettings extends SettingsLocalDataSource {
  _ThrowingSettings() : super(InMemoryLocalStore());

  @override
  bool get isOpen => throw StateError('settings unavailable');
}

class _MockAdsBloc extends MockBloc<AdsEvent, AdsState> implements AdsBloc {}

class _MockDownloadedWallIndex extends Mock implements DownloadedWallIndex {}

void main() {
  late OfflineAssetFixture offlineFixture;
  const BasicMessageChannel<Object?> listDownloadsChannel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
    PrismMediaHostApi.pigeonChannelCodec,
  );

  setUp(() async {
    offlineFixture = await OfflineAssetFixture.create(cacheMissByDefault: true);
    offlineFixture.install(immediateResolver: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      listDownloadsChannel,
      (_) async => <Object?>[DownloadItemsResult(success: true, items: const <String>[])],
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      listDownloadsChannel,
      null,
    );
    await offlineFixture.dispose();
  });

  AdConsent consent({required bool canRequestAds}) => AdConsent(
    requestInfoUpdate: () async {},
    showFormIfRequired: () async {},
    canRequestAds: () async => canRequestAds,
  );

  Future<void> flushIo(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }

  List<String> recordHaptics(WidgetTester tester) {
    const MethodChannel channel = MethodChannel('prism/haptics');
    final bool wasEnabled = PrismHaptics.enabled;
    PrismHaptics.enabled = true;
    final List<String> events = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'play') events.add(call.arguments! as String);
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      PrismHaptics.enabled = wasEnabled;
    });
    return events;
  }

  for (final source in <String, bool>{
    'absolute local file': true,
    'file URI': true,
    'Android-style local file': true,
    'remote URL': false,
  }.entries) {
    testWidgets('downloads a ${source.key} with the correct native source kind', (tester) async {
      getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
      app_state.prismUser = profileUser(premium: true);
      final File image = (await tester.runAsync(() => offlineFixture.createImage('filtered wall.png')))!;
      final String link = switch (source.key) {
        'absolute local file' => image.path,
        'file URI' => image.uri.toString(),
        'Android-style local file' => image.path,
        _ => 'https://example.com/com.hash.prism/wall.jpg',
      };
      final String expectedLink = source.value ? image.path : link;
      final requests = <Object?>[];
      final channels = <BasicMessageChannel<Object?>>[
        for (final method in <String>['saveMedia', 'enqueueDownload'])
          BasicMessageChannel<Object?>(
            'dev.flutter.pigeon.Prism.PrismMediaHostApi.$method',
            PrismMediaHostApi.pigeonChannelCodec,
          ),
      ];
      for (final channel in channels) {
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
          requests.add((message! as List<Object?>).single);
          return <Object?>[OperationResult(success: true)];
        });
      }
      addTearDown(() async {
        for (final channel in channels) {
          tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
        }
        app_state.prismUser = app_constants.createGuestPrismUser();
        await getIt.reset();
      });

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: DownloadButton(wallpaperSource: source.value ? null : WallpaperSource.wallhaven, link: link),
          ),
        ),
      );
      await tester.tap(find.byType(CircularMenuButton));
      await flushIo(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(requests, hasLength(1));
      final DownloadRequest request = requests.single! as DownloadRequest;
      expect(request.link, expectedLink);
      expect(request.isLocalFile, source.value);
      expect(request.filenameWithoutExtension, source.value ? 'filtered wall' : 'wall');
    });
  }

  testWidgets('tapping the label beside the circle starts the download', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser(premium: true);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    var requestCount = 0;
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (_) async {
      requestCount++;
      return <Object?>[OperationResult(success: true)];
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(
            wallpaperSource: WallpaperSource.wallhaven,
            link: 'https://example.com/wall.jpg',
            label: 'Save',
          ),
        ),
      ),
    );
    await tester.tap(find.text('Free with Pro'));
    await flushIo(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(requestCount, 1);
  });

  testWidgets('an empty protected link refreshes saved state when the wallpaper id changes', (tester) async {
    final bool Function(String) previousCheck = CoinsService.instance.isLinkDownloaded;
    CoinsService.instance.isLinkDownloaded = (String link) => link == 'wall-a.jpg';
    app_state.prismUser = profileUser(premium: true);
    addTearDown(() async {
      CoinsService.instance.isLinkDownloaded = previousCheck;
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    const Key key = ValueKey<String>('download-variant');
    Widget button(String id) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: DownloadButton(
          key: key,
          link: '',
          contentId: id,
          wallpaperSource: WallpaperSource.prism,
          primary: true,
          label: 'Download',
        ),
      ),
    );
    await tester.pumpWidget(button('wall-a'));
    expect(find.text(AppLocalizationsEn().economyDownloadSaved), findsOneWidget);

    await tester.pumpWidget(button('wall-b'));

    expect(find.text(AppLocalizationsEn().economyDownloadSaved), findsNothing);
  });

  testWidgets('successful download records callback when permission prompt fails', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser(premium: true);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      channel,
      (_) async => <Object?>[OperationResult(success: true)],
    );
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    var callbackCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(
            wallpaperSource: WallpaperSource.wallhaven,
            link: 'https://example.com/wall.jpg',
            onDownloaded: () => callbackCount++,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await flushIo(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(callbackCount, 1);
  });

  testWidgets('maps native storage failures to localized copy instead of the native message', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser(premium: true);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final List<String> toastMessages = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      channel,
      (_) async => <Object?>[
        OperationResult(
          success: false,
          errorCode: 'STORAGE_PERMISSION_REQUIRED',
          message: 'Allow storage access to save wallpapers on this Android version',
        ),
      ],
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await flushIo(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(toastMessages, <String>['Check your storage access and try again.']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('primary draws a compact accent button instead of a round one', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(
            wallpaperSource: WallpaperSource.wallhaven,
            link: 'https://example.com/wall.jpg',
            primary: true,
          ),
        ),
      ),
    );

    expect(find.widgetWithText(FilledButton, 'Download'), findsOneWidget);
    expect(find.byType(CircularMenuButton), findsNothing);
    expect(tester.widget<PrismButton>(find.byType(PrismButton)).size, PrismButtonSize.compact);
  });

  testWidgets('labelled puts the name under the round button', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(
            wallpaperSource: WallpaperSource.wallhaven,
            link: 'https://example.com/wall.jpg',
            labelled: true,
          ),
        ),
      ),
    );

    expect(find.text('Download'), findsOneWidget);
    expect(find.byType(CircularMenuButton), findsOneWidget);
  });

  for (final bool semanticTap in <bool>[false, true]) {
    testWidgets('primary guest download requests sign-in (${semanticTap ? 'semantics' : 'touch'})', (tester) async {
      final handle = tester.ensureSemantics();
      final List<String> haptics = recordHaptics(tester);
      app_state.prismUser = app_constants.createGuestPrismUser();
      final AdConsent original = AdConsent.instance;
      AdConsent.instance = consent(canRequestAds: false);
      addTearDown(() => AdConsent.instance = original);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: DownloadButton(
              wallpaperSource: WallpaperSource.wallhaven,
              link: 'https://example.com/wall.jpg',
              primary: true,
            ),
          ),
        ),
      );

      if (semanticTap) {
        final node = tester.getSemantics(find.bySemanticsLabel('Download'));
        tester.binding.performSemanticsAction(
          SemanticsActionEvent(type: SemanticsAction.tap, viewId: tester.view.viewId, nodeId: node.id),
        );
      } else {
        await tester.tap(find.widgetWithText(FilledButton, 'Download'));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
      expect(haptics, semanticTap ? isEmpty : <String>['tap']);
      handle.dispose();
    });
  }

  testWidgets('download that finishes after leaving the page still shows the saved toast', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser(premium: true);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final Completer<void> downloadFinished = Completer<void>();
    final List<Object?> toastMessages = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (_) async {
      await downloadFinished.future;
      return <Object?>[OperationResult(success: true)];
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']);
      return true;
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await flushIo(tester);
    await tester.pump();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SizedBox(),
      ),
    );
    downloadFinished.complete();
    await tester.pump(const Duration(milliseconds: 100));

    expect(toastMessages, contains(AppLocalizationsEn().coreWallpaperDownloadedPictures));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a download that fails after leaving the page still tells the user', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser(premium: true);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final Completer<void> downloadFinished = Completer<void>();
    final List<Object?> toastMessages = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (_) async {
      await downloadFinished.future;
      return <Object?>[OperationResult(success: false, errorCode: 'ENQUEUE_FAILED')];
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']);
      return true;
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await flushIo(tester);
    await tester.pump();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SizedBox(),
      ),
    );
    downloadFinished.complete();
    await tester.pump(const Duration(milliseconds: 100));

    expect(toastMessages, <Object?>[AppLocalizationsEn().economyAiDownloadFailed]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a free saved copy still downloads when the page closes before the save starts', (tester) async {
    getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
    app_state.prismUser = profileUser();
    const String link = 'https://example.com/acquired-wall.jpg';
    const String id = 'acquired-wall';
    final File acquired = (await tester.runAsync(() => offlineFixture.createImage('acquired-wall.jpg')))!;
    final Completer<File?> savedCopy = Completer<File?>();
    var copyLookups = 0;
    final _MockDownloadedWallIndex index = _MockDownloadedWallIndex();
    when(() => index.hasAcquired(link: link, id: id, source: WallpaperSource.wallhaven)).thenReturn(true);
    // The first lookup is the "already in Downloads" check. The second finds the copy this account already has.
    when(() => index.localFileFor(link: link, id: id, source: WallpaperSource.wallhaven)).thenAnswer((_) {
      copyLookups++;
      return copyLookups == 1 ? Future<File?>.value() : savedCopy.future;
    });
    when(
      () => index.remember(
        link: link,
        id: id,
        source: WallpaperSource.wallhaven,
        ownerId: any(named: 'ownerId'),
        original: any(named: 'original'),
      ),
    ).thenAnswer((_) async {});
    getIt.registerSingleton<DownloadedWallIndex>(index);
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final List<DownloadRequest> requests = <DownloadRequest>[];
    final List<Object?> toastMessages = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
      requests.add((message! as List<Object?>).single! as DownloadRequest);
      return <Object?>[OperationResult(success: true)];
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']);
      return true;
    });
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, contentId: id, link: link),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    await tester.pump();
    expect(copyLookups, 2);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SizedBox(),
      ),
    );
    savedCopy.complete(acquired);
    // Keeping the saved copy as the offline original is many real file steps. Each needs real time, then a timed pump.
    for (int i = 0; i < 100 && toastMessages.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(requests, hasLength(1));
    expect(requests.single.link, acquired.path);
    expect(requests.single.isLocalFile, isTrue);
    expect(toastMessages, contains(AppLocalizationsEn().coreWallpaperDownloadedPictures));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a signed-out user sees sign-in, not the old ad gate', (tester) async {
    final AdConsent original = AdConsent.instance;
    AdConsent.instance = consent(canRequestAds: true);
    addTearDown(() => AdConsent.instance = original);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );

    await tester.tap(find.byType(CircularMenuButton));
    // The button shows its own spinner while the gate is open, so settle by time.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
    expect(find.text('Download this wallpaper'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Watch ad'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Buy premium'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('with ads refused guests still must sign in', (tester) async {
    final AdConsent original = AdConsent.instance;
    AdConsent.instance = consent(canRequestAds: false);
    addTearDown(() => AdConsent.instance = original);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );

    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
    expect(find.textContaining('Ads are off. Change this in Settings > Privacy.'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Watch ad'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Buy premium'), findsNothing);
  });

  testWidgets('guest download never requests an ad before sign-in', (tester) async {
    final List<String> haptics = recordHaptics(tester);
    final AdConsent original = AdConsent.instance;
    AdConsent.instance = consent(canRequestAds: true);
    addTearDown(() => AdConsent.instance = original);
    app_state.prismUser = app_constants.createGuestPrismUser();
    final _MockAdsBloc bloc = _MockAdsBloc();
    whenListen(bloc, const Stream<AdsState>.empty(), initialState: AdsState.initial());
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    await tester.pumpWidget(
      BlocProvider<AdsBloc>.value(
        value: bloc,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(haptics, isEmpty, reason: 'a guest tap must not play the download haptic');
    verifyNever(() => bloc.add(const AdsEvent.started()));
    expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('repeated taps share a pending sign-in request and retry after cancellation', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    final Future<bool> Function(BuildContext context) originalSignIn = signedInActionSignIn;
    addTearDown(() => signedInActionSignIn = originalSignIn);
    final List<Completer<bool>> signInRequests = <Completer<bool>>[];
    signedInActionSignIn = (_) {
      final Completer<bool> request = Completer<bool>();
      signInRequests.add(request);
      return request.future;
    };
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );

    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    expect(signInRequests, hasLength(1));

    signInRequests.single.complete(false);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();

    expect(signInRequests, hasLength(2));
    signInRequests.last.complete(false);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  });

  testWidgets('guest download opens sign-in without offering a purchase first', (tester) async {
    final List<String> haptics = recordHaptics(tester);
    final AdConsent original = AdConsent.instance;
    AdConsent.instance = consent(canRequestAds: false);
    addTearDown(() => AdConsent.instance = original);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: DownloadButton(wallpaperSource: WallpaperSource.wallhaven, link: 'https://example.com/wall.jpg'),
        ),
      ),
    );
    await tester.tap(find.byType(CircularMenuButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.widgetWithText(FilledButton, 'Buy premium'), findsNothing);
    expect(haptics, isEmpty, reason: 'a guest tap must not play the download haptic');
    expect(find.text('Sign in to save this wallpaper'), findsOneWidget);
  });

  group('on iOS', () {
    const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
      PrismMediaHostApi.pigeonChannelCodec,
    );
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

    final List<String> toastMessages = <String>[];

    Future<void> download(
      WidgetTester tester,
      OperationResult result, {
      WallDepthTier? depthTier,
      WallSpatialTier? spatialTier,
      bool guideShown = false,
      bool duoReveal = false,
      String link = 'https://example.com/wall.jpg',
      void Function(DownloadRequest request)? onRequest,
    }) async {
      getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
      app_state.prismUser = profileUser(premium: true);
      IosWallpaperGuideSession.shown = guideShown;
      IosWallpaperGuideSession.duoShown = false;
      toastMessages.clear();
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
        onRequest?.call((message! as List<Object?>).single! as DownloadRequest);
        return <Object?>[result];
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (call) async {
        if (call.method == 'showToast') toastMessages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
        return true;
      });
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
        app_state.prismUser = app_constants.createGuestPrismUser();
        await getIt.reset();
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: Scaffold(
            body: DownloadButton(
              wallpaperSource: WallpaperSource.wallhaven,
              link: link,
              depthTier: depthTier,
              spatialTier: spatialTier,
              duoReveal: duoReveal,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(CircularMenuButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets('a saved wallpaper opens the Set as wallpaper guide', (tester) async {
      await download(tester, OperationResult(success: true));

      expect(find.text('Open Photos'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Duo saves the full original and then opens exactly three setup steps', (tester) async {
      final File original = File('${offlineFixture.directory.path}/duo-original.png');
      await tester.runAsync(() async {
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2670, 1878), Paint()..color = const Color(0xFF123456));
        final ui.Picture picture = recorder.endRecording();
        final ui.Image image = await picture.toImage(2670, 1878);
        final ByteData bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await original.writeAsBytes(bytes.buffer.asUint8List());
        image.dispose();
        picture.dispose();
      });
      final List<int> originalBytes = original.readAsBytesSync();
      DownloadRequest? request;
      await download(
        tester,
        OperationResult(success: true),
        duoReveal: true,
        guideShown: true,
        link: original.path,
        onRequest: (value) => request = value,
      );
      expect(request, isNotNull);
      expect(request!.link, original.path);
      expect(request!.isLocalFile, isTrue);
      expect(File(request!.link).readAsBytesSync(), originalBytes);
      expect(find.text(AppLocalizationsEn().duoGuideTitle), findsOneWidget);
      expect(find.text(AppLocalizationsEn().duoGuideAlign), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a failed Duo save does not open or consume the setup guide', (tester) async {
      await download(tester, OperationResult(success: false, errorCode: photosPermissionDeniedCode), duoReveal: true);
      expect(find.text(AppLocalizationsEn().duoGuideTitle), findsNothing);
      expect(IosWallpaperGuideSession.duoShown, isFalse);
      expect(find.text('Open settings'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a saved Depth Effect wall ends the guide with the Depth Effect step', (tester) async {
      await download(tester, OperationResult(success: true), depthTier: WallDepthTier.menu);

      expect(find.text('Open Photos'), findsOneWidget);
      expect(find.text(AppLocalizationsEn().coreDepthEffectMenuShortTip), findsOneWidget);
      expect(toastMessages, <String>[AppLocalizationsEn().coreWallpaperSavedPhotos]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a saved Spatial Scene wall ends the guide with the Spatial Scene step', (tester) async {
      await download(tester, OperationResult(success: true), spatialTier: WallSpatialTier.great);

      expect(find.text('Open Photos'), findsOneWidget);
      expect(find.text(AppLocalizationsEn().wallpaperSpatialStepButton), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('once the guide has shown, the saved toast carries the Depth Effect step', (tester) async {
      await download(tester, OperationResult(success: true), depthTier: WallDepthTier.menu, guideShown: true);

      expect(find.text('Open Photos'), findsNothing);
      final AppLocalizationsEn l10n = AppLocalizationsEn();
      expect(toastMessages, <String>[
        l10n.coreWallpaperSavedWithTip(
          'Saved to Photos. To set it, open it in Photos, tap Share, then Use as Wallpaper.',
          l10n.coreDepthEffectMenuTip,
        ),
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('after the guide, a later save still says how to set the wallpaper', (tester) async {
      await download(tester, OperationResult(success: true), guideShown: true);

      expect(toastMessages, <String>[
        'Saved to Photos. To set it, open it in Photos, tap Share, then Use as Wallpaper.',
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a denied Photos permission offers Open settings', (tester) async {
      await download(tester, OperationResult(success: false, errorCode: photosPermissionDeniedCode));

      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Open Photos'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('confirm', () {
    late List<DownloadRequest> requests;
    late StateSetter rebuild;
    late DownloadButton button;

    Future<void> mount(WidgetTester tester, DownloadButton first) async {
      getIt.registerSingleton<SettingsLocalDataSource>(_ThrowingSettings());
      app_state.prismUser = profileUser(premium: true);
      requests = <DownloadRequest>[];
      const BasicMessageChannel<Object?> channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
        PrismMediaHostApi.pigeonChannelCodec,
      );
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
        requests.add((message! as List<Object?>).single! as DownloadRequest);
        return <Object?>[OperationResult(success: true)];
      });
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(channel, null);
        app_state.prismUser = app_constants.createGuestPrismUser();
        await getIt.reset();
      });
      const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
      button = first;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return button;
              },
            ),
          ),
        ),
      );
    }

    Future<void> settle(WidgetTester tester) async {
      for (int i = 0; i < 5; i++) {
        await flushIo(tester);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    DownloadButton save(String wall, String key, String file, Future<bool> Function() confirm) => DownloadButton(
      wallpaperSource: WallpaperSource.downloaded,
      contentId: wall,
      link: '/tmp/$wall.png',
      variant: DownloadVariant(key: key, prepare: () async => file),
      confirm: confirm,
    );

    testWidgets('a stop saves nothing, a double tap asks once, and the rebuilt variant is the one saved', (
      tester,
    ) async {
      final String subject = offlineFixture.createImageSync('subject.png').path;
      final String standard = offlineFixture.createImageSync('standard.png').path;
      final List<Completer<bool>> asked = <Completer<bool>>[];
      Future<bool> confirm() {
        asked.add(Completer<bool>());
        return asked.last.future;
      }

      await mount(tester, save('wall', 'lsc_subject', subject, confirm));
      await tester.tap(find.byType(CircularMenuButton));
      await tester.tap(find.byType(CircularMenuButton));
      await tester.pump();
      expect(asked, hasLength(1));
      asked.last.complete(false);
      await settle(tester);
      expect(requests, isEmpty);

      await tester.tap(find.byType(CircularMenuButton));
      await tester.pump();
      expect(asked, hasLength(2));
      rebuild(() => button = save('wall', 'lsc', standard, confirm));
      await tester.pump();
      asked.last.complete(true);
      await settle(tester);
      expect(requests.single.link, standard);
      expect(requests.single.filenameWithoutExtension, 'wall_lsc');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    });

    testWidgets('a button that moved to another wall during confirm saves nothing', (tester) async {
      final String file = offlineFixture.createImageSync('file.png').path;
      final Completer<bool> asked = Completer<bool>();
      await mount(tester, save('first', 'lsc', file, () => asked.future));
      await tester.tap(find.byType(CircularMenuButton));
      await tester.pump();
      rebuild(() => button = save('second', 'lsc', file, () => asked.future));
      await tester.pump();
      asked.complete(true);
      await settle(tester);
      expect(requests, isEmpty);
    });
  });
}
