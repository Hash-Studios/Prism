import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/core/widgets/prism_sheet/device_corner_radius.dart';
import 'package:Prism/features/live_photo/biz/bloc/live_photo_bloc.j.dart';
import 'package:Prism/features/live_photo/domain/entities/live_export.dart';
import 'package:Prism/features/live_photo/views/live_photo_sheet.dart';
import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/paywall_probe.dart';
import '../../support/profile_user_fixture.dart';
import 'fake_live_photo_repository.dart';

const String _saveLabel = 'Save Live Photo';
const String _sourceUrl = 'https://example.com/source.jpg';

final PrismThemeOption _frost = prismLightThemes.first;
final ThemeData _theme = withPrismAccent(_frost.theme, _frost.defaultAccentValue);

Widget _host(void Function(BuildContext context) open, {TextScaler? textScaler}) => MaterialApp(
  theme: _theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: textScaler == null
      ? null
      : (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')),
    ),
  ),
);

void main() {
  late FakeLivePhotoRepository repository;
  late FakeAppAnalytics analytics;

  setUp(() {
    PrismDeviceCornerRadius.setValueForTesting(48);
    repository = FakeLivePhotoRepository();
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
  });
  tearDown(AnalyticsRuntime.reset);

  LivePhotoBloc bloc({bool isPro = true}) {
    final LivePhotoBloc created = LivePhotoBloc(
      repository,
      wallId: 'wall-1',
      resolveSource: () async => _sourceUrl,
      isPro: isPro,
    );
    addTearDown(created.close);
    return created;
  }

  void Function(BuildContext context) sheetOf(LivePhotoBloc livePhotoBloc) =>
      (context) => showPrismSheet<void>(
        context,
        builder: (_) => BlocProvider<LivePhotoBloc>.value(value: livePhotoBloc, child: const LivePhotoSheet()),
      );

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> startExport(WidgetTester tester) async {
    await tester.tap(find.text(_saveLabel));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(repository.exports, hasLength(1));
  }

  testWidgets('picking shows the three styles, Save, and a lock on Breathe for a free user', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc(isPro: false))));
    await openSheet(tester);

    expect(find.text('Drift'), findsOneWidget);
    expect(find.text('Breathe'), findsOneWidget);
    expect(find.text('Shimmer'), findsOneWidget);
    expect(find.text(_saveLabel), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('live-photo-style-breathe')),
        matching: find.byIcon(Icons.lock_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('live-photo-style-drift')),
        matching: find.byIcon(Icons.lock_rounded),
      ),
      findsNothing,
    );
  });

  testWidgets('a Pro user sees no lock on Breathe', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);

    expect(find.byIcon(Icons.lock_rounded), findsNothing);
  });

  testWidgets('progress shows the status, the percent and Cancel, and Cancel stops the export', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);

    await startExport(tester);
    expect(find.text('Making your Live Photo'), findsOneWidget);

    repository.lastOnProgress!(0.4);
    await tester.pump();
    expect(find.text('40% done'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(repository.cancelCount, 1);
    expect(find.text(_saveLabel), findsOneWidget);
  });

  testWidgets('a refusal from Photos shows the access message with Open settings and Not now', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);
    await startExport(tester);

    repository.complete(const LiveExportRefused(restricted: false));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text("Prism can't add to Photos"), findsOneWidget);
    expect(find.textContaining('To save a Live Photo, allow Prism to add photos.'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('a restricted refusal shows the Screen Time message', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);
    await startExport(tester);

    repository.complete(const LiveExportRefused(restricted: true));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Photos access is blocked on this iPhone'), findsOneWidget);
  });

  testWidgets('a timeout shows the retry message with Try again', (tester) async {
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);
    await startExport(tester);

    repository.complete(const LiveExportTimedOut());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('This took too long. Try again, or pick another style.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the progress area exposes its status as a label and the percent as a value', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(_host(sheetOf(bloc())));
    await openSheet(tester);
    await startExport(tester);

    repository.lastOnProgress!(0.4);
    await tester.pump();

    final SemanticsNode node = tester.getSemantics(find.bySemanticsLabel('Making your Live Photo'));
    expect(node.value, '40%');
    repository.complete(const LiveExportCancelled());
    await tester.pump();
    semantics.dispose();
  });

  testWidgets('the picking sheet lays out at large text on a phone-sized surface', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(sheetOf(bloc()), textScaler: const TextScaler.linear(2.0)));
    await openSheet(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('at the largest text size the Save label wraps instead of being cut off', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(sheetOf(bloc()), textScaler: const TextScaler.linear(3.1)));
    await openSheet(tester);

    final RenderParagraph label = tester.renderObject<RenderParagraph>(find.text(_saveLabel));
    expect(label.didExceedMaxLines, isFalse);
  });

  testWidgets('dismissing an unlock after its export bloc closes does not add an event', (tester) async {
    app_state.prismUser = profileUser();
    final LivePhotoBloc livePhotoBloc = bloc(isPro: false);
    await tester.pumpWidget(_host(sheetOf(livePhotoBloc)));
    await openSheet(tester);
    await tester.tap(find.text('Breathe'));
    await tester.pump();
    await tester.tap(find.text(_saveLabel));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Breathe is a paid style'), findsOneWidget);

    await tester.runAsync(livePhotoBloc.close);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });

  group('LivePhotoGuideSheet', () {
    void guideSheet(BuildContext context) => showPrismSheet<void>(context, builder: (_) => const LivePhotoGuideSheet());

    testWidgets('shows the three steps, the four notes and the buttons', (tester) async {
      await tester.pumpWidget(_host(guideSheet));
      await openSheet(tester);

      expect(find.text('Set it as your Lock Screen'), findsOneWidget);
      expect(find.text('Open Photos. The new photo has a LIVE badge.'), findsOneWidget);
      expect(find.text('Tap Share, then Use as Wallpaper.'), findsOneWidget);
      expect(find.text('Make sure the Live Photo button at the bottom is on, then tap Add.'), findsOneWidget);
      expect(find.text('Good to know'), findsOneWidget);
      expect(
        find.text('Motion plays on the Lock Screen when you wake your iPhone. The Home Screen shows the still photo.'),
        findsOneWidget,
      );
      expect(find.text('Low Power Mode turns off Lock Screen motion.'), findsOneWidget);
      expect(
        find.text('If iOS says Motion not available, use it as a still wallpaper or try another style.'),
        findsOneWidget,
      );
      expect(find.text('Lock Screen motion needs iOS 17 or later.'), findsOneWidget);
      expect(find.text('Open Photos'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('lays out at large text on a phone-sized surface', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_host(guideSheet, textScaler: const TextScaler.linear(2.0)));
      await openSheet(tester);

      expect(tester.takeException(), isNull);
    });
  });

  group('showLivePhotoSheet rate prompt', () {
    final DateTime now = DateTime.utc(2026, 4, 15);
    late PrismUsersV2 previousUser;
    late Map<String, Object?> store;
    late List<AnalyticsEvent> events;
    late int requests;
    late RatePromptService ratePrompt;

    setUp(() {
      previousUser = app_state.prismUser;
      app_state.prismUser = profileUser(premium: true);
      StartupModalSlot.reset();
      store = <String, Object?>{RatePromptService.actionsKey: RatePromptService.minActions - 1};
      events = <AnalyticsEvent>[];
      requests = 0;
      ratePrompt = RatePromptService(
        read: <T>(String key, T defaultValue) => (store[key] as T?) ?? defaultValue,
        write: (String key, Object? value) async => store[key] = value,
        clock: () => now,
        firstLaunchAt: () => now.subtract(const Duration(days: 3)),
        appVersion: () => '3.36.1',
        claimStartupSlot: StartupModalSlot.tryClaim,
        isReviewAvailable: () async => true,
        requestReview: () async => requests += 1,
        wait: Future<void>.delayed,
        track: (AnalyticsEvent event) async => events.add(event),
      );
    });

    tearDown(() {
      app_state.prismUser = previousUser;
      StartupModalSlot.reset();
    });

    Future<void> openFlow(WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          (context) => showLivePhotoSheet(
            context,
            wallId: 'wall-1',
            resolveSource: (_, _) async => _sourceUrl,
            repository: repository,
            ratePrompt: ratePrompt,
          ),
        ),
      );
      await openSheet(tester);
    }

    Future<void> completeSaveToGuide(WidgetTester tester) async {
      repository.complete(const LiveExportSaved(assetId: 'asset-1', verified: null));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Set it as your Lock Screen'), findsOneWidget);
    }

    Future<void> closeGuide(WidgetTester tester) async {
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(RatePromptService.promptDelay);
    }

    testWidgets('the paywall opens after the guide of a saved Live Photo, and no rating card with it', (tester) async {
      app_state.prismUser = profileUser();
      final List<String> opened = await armPaywallProbe();
      await openFlow(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);
      expect(opened, isEmpty);

      await closeGuide(tester);
      expect(opened, <String>['first_live_save']);
      expect(requests, 0);
    });

    testWidgets('opening another sheet while the paywall loads does not stack the rating card', (tester) async {
      app_state.prismUser = profileUser();
      await armPaywallProbe();
      final Completer<PaywallResultValue> loading = Completer<PaywallResultValue>();
      FirstWallpaperPaywall.presentOverride = (_, _) => loading.future;
      await openFlow(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);
      await closeGuide(tester);

      final BuildContext hostContext = tester.element(find.text('open'));
      unawaited(showPrismSheet<void>(hostContext, builder: (_) => const Text('other sheet')));
      await tester.pumpAndSettle();
      expect(find.text('other sheet'), findsOneWidget);

      loading.complete(PaywallResultValue.notPresented);
      await tester.pumpAndSettle();

      expect(requests, 0);
    });

    testWidgets('saved Live Photo prompts only after the guide closes', (tester) async {
      await openFlow(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);

      expect(requests, 0);
      expect(store[RatePromptService.actionsKey], 2);

      await closeGuide(tester);

      expect(requests, 1);
      expect(store[RatePromptService.actionsKey], 3);
      expect(events.whereType<RatePromptShownEvent>().single.trigger, 'livePhotoSaved');
    });

    testWidgets('cancelling and dismissing the sheet does not prompt or record failure', (tester) async {
      await openFlow(tester);
      await startExport(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(find.text(_saveLabel), findsNothing);
      expect(requests, 0);
      expect(store[RatePromptService.actionsKey], 2);
      expect(store.containsKey(RatePromptService.lastFailureAtKey), isFalse);
    });

    testWidgets('popping the caller route while the guide is open does not prompt', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (homeContext) => TextButton(
                onPressed: () => Navigator.of(homeContext).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: Builder(
                        builder: (detailContext) => TextButton(
                          onPressed: () => showLivePhotoSheet(
                            detailContext,
                            wallId: 'wall-1',
                            resolveSource: (_, _) async => _sourceUrl,
                            repository: repository,
                            ratePrompt: ratePrompt,
                          ),
                          child: const Text('open'),
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('push'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('push'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await openSheet(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);

      Navigator.of(tester.element(find.text('Done'))).popUntil((route) => route.isFirst);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(requests, 0);
      expect(store[RatePromptService.actionsKey], 2);
    });

    testWidgets('unmounting the caller widget while the guide is open does not prompt', (tester) async {
      final ValueNotifier<bool> showCaller = ValueNotifier<bool>(true);
      addTearDown(showCaller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showCaller,
              builder: (_, visible, _) => visible
                  ? Builder(
                      builder: (callerContext) => TextButton(
                        onPressed: () => showLivePhotoSheet(
                          callerContext,
                          wallId: 'wall-1',
                          resolveSource: (_, _) async => _sourceUrl,
                          repository: repository,
                          ratePrompt: ratePrompt,
                        ),
                        child: const Text('open'),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await openSheet(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);

      showCaller.value = false;
      await tester.pump();
      await closeGuide(tester);

      expect(requests, 0);
      expect(store[RatePromptService.actionsKey], 2);
    });

    testWidgets('switching accounts while the guide is open does not prompt', (tester) async {
      await openFlow(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);

      app_state.prismUser = profileUser(id: 'other', premium: true);
      await closeGuide(tester);

      expect(requests, 0);
      expect(store[RatePromptService.actionsKey], 2);
    });

    testWidgets('an export failure records failure cooldown and blocks prompting after a retry save', (tester) async {
      await openFlow(tester);
      await startExport(tester);

      repository.complete(const LiveExportTimedOut());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(store.containsKey(RatePromptService.lastFailureAtKey), isTrue);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text(_saveLabel));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(repository.exports, hasLength(2));

      await completeSaveToGuide(tester);
      await closeGuide(tester);

      expect(requests, 0);
    });

    testWidgets('a Photos permission refusal does not record failure cooldown', (tester) async {
      await openFlow(tester);
      await startExport(tester);

      repository.complete(const LiveExportRefused(restricted: false));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text("Prism can't add to Photos"), findsOneWidget);
      expect(store.containsKey(RatePromptService.lastFailureAtKey), isFalse);
    });

    testWidgets('does not prompt when StartupModalSlot is already claimed', (tester) async {
      StartupModalSlot.tryClaim();
      await openFlow(tester);
      await startExport(tester);
      await completeSaveToGuide(tester);
      await closeGuide(tester);

      expect(store[RatePromptService.actionsKey], 3);
      expect(requests, 0);
    });
  });
}
