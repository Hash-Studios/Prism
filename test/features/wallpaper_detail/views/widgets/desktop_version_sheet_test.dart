import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_desktop.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/desktop_version_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/coins_test_backend.dart';
import '../../../../support/fake_app_analytics.dart';
import '../../../../support/paywall_probe.dart';
import '../../../../support/profile_user_fixture.dart';

const WallDesktopVariant _desktop = WallDesktopVariant(
  version: '0123456789abcdef',
  thumbnailUrl: 'https://img.prismwalls.com/previews/desktop-x.jpg',
  width: 2560,
  height: 1600,
);

PrismWallpaper _wall({bool withDesktop = true}) => PrismWallpaper(
  core: const WallpaperCore(
    id: 'prism-1',
    source: WallpaperSource.prism,
    fullUrl: 'https://img.test/full.jpg',
    thumbnailUrl: 'https://img.test/thumb.jpg',
    authorName: 'Akshay',
  ),
  desktop: withDesktop ? _desktop : null,
);

final DesktopVersionActionShare _originalShare = DesktopVersionActions.share;
final DesktopVersionActionApply _originalApply = DesktopVersionActions.applyOnTablet;

typedef DesktopVersionActionShare =
    Future<void> Function(BuildContext context, {required String text, required String subject});
typedef DesktopVersionActionApply = Future<void> Function(BuildContext context, PrismWallpaper wall);

Future<void> _pumpApp(WidgetTester tester, Widget home, {Size logical = const Size(390, 844)}) async {
  tester.view.physicalSize = logical * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: kLightTheme,
      themeAnimationDuration: Duration.zero,
      home: Scaffold(body: home),
    ),
  );
  await tester.pump();
}

/// Opens the sheet the way the chip does. The sheet body needs the sheet viewport that [showPrismSheet] provides.
Future<void> _openSheet(
  WidgetTester tester,
  PrismWallpaper wall, {
  bool canSendToComputer = true,
  Size logical = const Size(390, 844),
}) async {
  await _pumpApp(
    tester,
    Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => showDesktopVersionSheet(context, wall, canSendToComputer: canSendToComputer),
          child: const Text('Open'),
        ),
      ),
    ),
    logical: logical,
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

/// Sets the target platform for one test body. The foundation invariant check runs before tearDown, so reset here.
void _onPlatform(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  late FakeAppAnalytics analytics;

  setUp(() {
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });

  tearDown(() {
    AnalyticsRuntime.reset();
    DesktopVersionActions.share = _originalShare;
    DesktopVersionActions.applyOnTablet = _originalApply;
    debugDefaultTargetPlatformOverride = null;
  });

  test('WallDesktopVariant.parse reads a valid map', () {
    final WallDesktopVariant? parsed = WallDesktopVariant.parse(<String, Object?>{
      'v': '0123456789abcdef',
      'thumb': 'https://img.prismwalls.com/previews/desktop-x.jpg',
      'width': 2560,
      'height': 1600,
    });

    expect(parsed, isNotNull);
    expect(parsed!.width, 2560);
    expect(parsed.height, 1600);
    expect(parsed.version, '0123456789abcdef');
  });

  test('WallDesktopVariant.parse rejects bad input', () {
    Map<String, Object?> valid() => <String, Object?>{
      'v': '0123456789abcdef',
      'thumb': 'https://img.prismwalls.com/previews/desktop-x.jpg',
      'width': 2560,
      'height': 1600,
    };

    expect(WallDesktopVariant.parse(valid()..['v'] = 'XYZ'), isNull);
    expect(WallDesktopVariant.parse(valid()..['thumb'] = 'http://img.prismwalls.com/x.jpg'), isNull);
    expect(WallDesktopVariant.parse(valid()..['width'] = 1600), isNull);
    expect(WallDesktopVariant.parse(valid()..['width'] = 1000), isNull);
    expect(WallDesktopVariant.parse('nope'), isNull);
  });

  test('desktopWebPageUrl opens the Desktop tab of the wall page', () {
    expect(desktopWebPageUrl('ABC123').toString(), 'https://prismwalls.com/wallpaper/ABC123#desktop');
  });

  testWidgets('the chip shows its label and tracks one chip-shown event', (tester) async {
    await _pumpApp(tester, DesktopVersionChip(wall: _wall(), canSendToComputer: true));

    expect(find.text('Desktop version'), findsOneWidget);
    final List<DesktopChipShownEvent> shown = analytics.events.whereType<DesktopChipShownEvent>().toList();
    expect(shown, hasLength(1));
    expect(shown.single.eventName, 'desktop_chip_shown');
    expect(shown.single.toWireParameters(), {'content_id': 'prism-1'});
  });

  testWidgets('tapping the chip opens the sheet and tracks it', (tester) async {
    await _pumpApp(tester, DesktopVersionChip(wall: _wall(), canSendToComputer: true));

    await tester.tap(find.text('Desktop version'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: find.byType(DesktopVersionSheet), matching: find.text('Desktop version')),
      findsOneWidget,
    );
    expect(find.text('The same scene, made wide for a computer screen. 2560 × 1600.'), findsOneWidget);
    expect(find.text('Send to my computer'), findsOneWidget);
    final List<DesktopSheetOpenedEvent> opened = analytics.events.whereType<DesktopSheetOpenedEvent>().toList();
    expect(opened, hasLength(1));
    expect(opened.single.eventName, 'desktop_sheet_opened');
    expect(opened.single.toWireParameters(), {'content_id': 'prism-1'});
  });

  testWidgets('Send to my computer shares the web page link and tracks the send', (tester) async {
    final List<({String text, String subject})> shared = <({String text, String subject})>[];
    DesktopVersionActions.share = (context, {required text, required subject}) async {
      shared.add((text: text, subject: subject));
    };
    await _openSheet(tester, _wall());

    await tester.tap(find.text('Send to my computer'));
    await tester.pump();

    expect(shared, hasLength(1));
    expect(
      shared.single.text,
      'Get this wallpaper for your computer: https://prismwalls.com/wallpaper/prism-1#desktop',
    );
    expect(shared.single.subject, 'Desktop wallpaper from Prism');
    final List<DesktopSendToComputerEvent> sent = analytics.events.whereType<DesktopSendToComputerEvent>().toList();
    expect(sent, hasLength(1));
    expect(sent.single.eventName, 'desktop_send_to_computer');
    expect(sent.single.toWireParameters(), {'content_id': 'prism-1'});
  });

  testWidgets('canSendToComputer false hides Send to my computer', (tester) async {
    await _openSheet(tester, _wall(), canSendToComputer: false);

    expect(find.text('Send to my computer'), findsNothing);
  });

  _onPlatform('a phone-width sheet has no tablet set or save button', TargetPlatform.android, (tester) async {
    await _openSheet(tester, _wall());

    expect(find.text('Set desktop version'), findsNothing);
    expect(find.text('Save desktop version'), findsNothing);
  });

  _onPlatform('a tablet sheet on Android shows Set desktop version and applies the wall', TargetPlatform.android, (
    tester,
  ) async {
    final List<PrismWallpaper> applied = <PrismWallpaper>[];
    DesktopVersionActions.applyOnTablet = (context, wall) async => applied.add(wall);
    final PrismWallpaper wall = _wall();
    await _openSheet(tester, wall, logical: const Size(1024, 1366));

    expect(find.text('Set desktop version'), findsOneWidget);
    expect(find.text('Save desktop version'), findsNothing);

    await tester.tap(find.text('Set desktop version'));
    await tester.pump();

    expect(applied, hasLength(1));
    expect(applied.single, same(wall));
  });

  _onPlatform('a tablet sheet on iOS shows Save desktop version', TargetPlatform.iOS, (tester) async {
    await _openSheet(tester, _wall(), logical: const Size(1024, 1366));

    expect(find.text('Save desktop version'), findsOneWidget);
    expect(find.text('Set desktop version'), findsNothing);
  });

  _onPlatform(
    'a tablet save on iOS opens the paywall only when saving succeeds for the same account',
    TargetPlatform.iOS,
    (tester) async {
      final CoinsTestBackend backend = CoinsTestBackend();
      await backend.install();
      addTearDown(() async {
        app_state.prismUser = app_constants.createGuestPrismUser();
        await getIt.reset();
      });
      backend.onCall = (name, input) async {
        if (input['mode'] == 'quote') {
          return <String, dynamic>{'status': 'quoted', 'requiredCoins': 0, 'currentBalance': 100};
        }
        return <String, dynamic>{
          'status': 'granted',
          'url': 'https://signed.test/desktop',
          'expiresAt': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'currentBalance': 100,
        };
      };
      final Directory tempDir = Directory.systemTemp.createTempSync('desktop_sheet_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final File localFile = File('${tempDir.path}/desktop.jpg')..writeAsBytesSync(<int>[1, 2, 3]);
      OfflineAssetStore.testOverride = _SingleFileAssetStore(localFile);
      addTearDown(() => OfflineAssetStore.testOverride = null);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (_) async => true,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('PonnamKarthik/fluttertoast'),
          null,
        ),
      );
      const BasicMessageChannel<Object?> downloadChannel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.Prism.PrismMediaHostApi.enqueueDownload',
        PrismMediaHostApi.pigeonChannelCodec,
      );
      Completer<OperationResult> saveDone = Completer<OperationResult>();
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        downloadChannel,
        (_) async => <Object?>[await saveDone.future],
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(downloadChannel, null),
      );

      final List<String> opened = await armPaywallProbe();
      await _openSheet(tester, _wall(), logical: const Size(1024, 1366));

      // Switching accounts while the save runs must not open the paywall for the new account.
      await tester.tap(find.text('Save desktop version'));
      await tester.pump();
      await tester.pump();
      app_state.prismUser = profileUser(id: 'other-user');
      saveDone.complete(OperationResult(success: true));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);

      // A successful save for the same account opens first_desktop_save.
      saveDone = Completer<OperationResult>()..complete(OperationResult(success: true));
      await tester.tap(find.text('Save desktop version'));
      await tester.pumpAndSettle();
      expect(opened, <String>['first_desktop_save']);
      await tester.pump(const Duration(seconds: 2));
    },
  );
}

class _SingleFileAssetStore extends OfflineAssetStore {
  _SingleFileAssetStore(this.file) : super(directory: file.parent);

  final File file;

  @override
  Future<File> resolve(String source, {bool allowNetwork = true}) async => file;
}
