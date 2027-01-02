import 'dart:async';
import 'dart:io';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/first_48h_ritual_coordinator.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_reveal_card.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

class _MockFirstWallpaperService extends Mock implements FirstWallpaperService {}

class _MockWallOfTheDayRepository extends Mock implements WallOfTheDayRepository {}

class _FillingStore extends InMemoryLocalStore {
  bool full = false;

  @override
  Future<void> set(String key, Object? value) =>
      full ? Future<void>.error(StateError('disk full')) : super.set(key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockFirstWallpaperService service;
  late _MockWallOfTheDayRepository wotd;
  late RitualDropCandidateProvider provider;

  setUp(() {
    service = _MockFirstWallpaperService();
    wotd = _MockWallOfTheDayRepository();
    provider = RitualDropCandidateProvider(service, wotd);
    when(() => service.recommendForOnboarding(any())).thenAnswer((_) async => null);
    AnalyticsRuntime.instance = FakeAppAnalytics();
  });

  tearDown(() async {
    First48hRitualConfig.resetOverrides();
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  Future<RitualDropPreview?> prepare({Set<String> exclude = const <String>{}}) => provider.prepareDrop(
    ritualDay: 1,
    unlockAtUtc: DateTime.utc(2026, 12, 2, 9),
    tasteTags: const <String>[],
    fallbackStyleLabel: 'Curated',
    excludeWallpaperIds: exclude,
  );

  void stubWotd({int creatorPrice = 0, bool streakExclusive = false}) {
    when(() => wotd.fetchToday()).thenAnswer(
      (_) async => Result.success(
        WallOfTheDayEntity(
          wallId: 'today',
          url: '',
          thumbnailUrl: 'https://example.com/thumb.jpg',
          photographer: 'Ana',
          wallpaper: PrismWallpaper(
            core: const WallpaperCore(
              id: 'today',
              source: WallpaperSource.prism,
              fullUrl: '',
              thumbnailUrl: 'https://example.com/thumb.jpg',
            ),
            creatorPrice: creatorPrice,
            isStreakExclusive: streakExclusive,
          ),
        ),
      ),
    );
  }

  // The file system refuses, so the bundled wallpapers cannot load.
  Future<T> withoutStorage<T>(Future<T> Function() body) =>
      IOOverrides.runZoned(body, createDirectory: (String path) => throw FileSystemException('disk full', path));

  test('a free Wall of the Day becomes the drop', () async {
    stubWotd();
    expect((await prepare())?.wallpaperId, 'today');
  });

  test('a priced or streak-exclusive Wall of the Day never becomes the drop', () async {
    stubWotd(creatorPrice: 40);
    expect(await withoutStorage(prepare), isNull);
    stubWotd(streakExclusive: true);
    expect(await withoutStorage(prepare), isNull);
  });

  test('with no wallpaper at all there is no placeholder drop', () async {
    when(() => wotd.fetchToday()).thenThrow(const SocketException('offline'));
    expect(await withoutStorage(prepare), isNull);
  });

  test('a bundled wallpaper that the user already has is never the drop', () async {
    when(() => wotd.fetchToday()).thenThrow(const SocketException('offline'));
    expect((await prepare(exclude: <String>{'starter-sunset'}))?.wallpaperId, 'starter-prism');
    expect(await prepare(exclude: <String>{'starter-sunset', 'starter-prism'}), isNull);
  });

  /// Opens the reveal of a Prism drop that has only a thumbnail, and taps the claim button.
  Future<First48hRitualCubit> claimDrop(
    WidgetTester tester, {
    required bool success,
    bool wallNotFree = false,
    InMemoryLocalStore? store,
    VoidCallback? onReady,
  }) async {
    First48hRitualConfig.enabledOverride = true;
    registerFallbackValue(WallpaperSource.prism);
    when(
      () => service.performAction(
        any(),
        wallpaperId: any(named: 'wallpaperId'),
        wallpaperSource: any(named: 'wallpaperSource'),
      ),
    ).thenAnswer((_) async => FirstWallpaperResult(success: success, wallNotFree: wallNotFree));
    getIt.registerSingleton<FirstWallpaperService>(service);
    final First48hRitualCubit cubit = First48hRitualCubit(
      First48hRitualStore(SettingsLocalDataSource(store ?? InMemoryLocalStore())),
      provider,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    addTearDown(cubit.close);
    await cubit.recordFirstSaveCompleted(
      timeFromLaunchMs: 0,
      matchIndex: 1,
      applyTarget: 'both',
      fallbackStyleLabel: 'Curated',
      preparedDrop: RitualDropPreview(
        dropId: 'drop',
        wallpaperId: 'wall-1',
        wallpaperSource: WallpaperSource.prism,
        fullUrl: '',
        thumbnailUrl: '',
        styleLabel: 'Curated',
        paletteArgb: RitualDropCandidateProvider.defaultDarkPaletteArgb,
        unlockAtUtc: DateTime.utc(2026, 12, 2, 9),
        ritualDay: 1,
      ),
    );
    await cubit.refreshSchedule();
    expect(cubit.state.stage, RitualStage.day1Unlocked);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => First48hRitualCoordinator.openReveal(context, cubit: cubit, entrySource: 'test'),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    onReady?.call();
    final Finder claim = find.text("Set with today's free save");
    await tester.ensureVisible(claim);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(claim);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return cubit;
  }

  testWidgets('a Prism drop with only a thumbnail reaches the server claim', (WidgetTester tester) async {
    await claimDrop(tester, success: false);

    verify(() => service.performAction('', wallpaperId: 'wall-1', wallpaperSource: WallpaperSource.prism)).called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a claim that saved the wallpaper counts when the phone cannot store it', (WidgetTester tester) async {
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    when(() => service.recommendForOnboarding(any())).thenAnswer(
      (_) async => const OnboardingWallpaperVm(
        fullUrl: 'https://example.com/2.jpg',
        thumbnailUrl: '',
        sourceCategory: '',
        wallpaperId: 'wall-2',
        wallpaperSource: WallpaperSource.prism,
      ),
    );
    final _FillingStore store = _FillingStore();
    final First48hRitualCubit cubit = await claimDrop(
      tester,
      success: true,
      store: store,
      onReady: () => store.full = true,
    );
    await tester.pump(const Duration(seconds: 2));

    expect(tester.takeException(), isNull);
    expect(cubit.state.stage, RitualStage.day1Claimed);
    expect(find.text("Set with today's free save"), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final bool wallNotFree in <bool>[true, false]) {
    testWidgets(
      'a ${wallNotFree ? 'locked or paid drop is swapped, and the next tap claims the new one' : 'failed claim without a refusal keeps the drop'}',
      (WidgetTester tester) async {
        const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
        final List<Object?> toasts = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (MethodCall call) async {
          if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']);
          return true;
        });
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
        when(() => service.recommendForOnboarding(any())).thenAnswer(
          (_) async => const OnboardingWallpaperVm(
            fullUrl: '',
            thumbnailUrl: 'https://example.com/2.jpg',
            sourceCategory: '',
            wallpaperId: 'wall-2',
            wallpaperSource: WallpaperSource.prism,
          ),
        );
        final First48hRitualCubit cubit = await claimDrop(tester, success: false, wallNotFree: wallNotFree);

        final String shown = wallNotFree ? 'wall-2' : 'wall-1';
        expect(cubit.state.stage, RitualStage.day1Unlocked);
        expect(cubit.state.day1Drop!.wallpaperId, shown);
        expect(toasts, wallNotFree ? <String>["That wallpaper isn't available. Here is one you can use."] : isEmpty);
        // The new wallpaper is only shown. The user decides about it.
        verifyNever(
          () => service.performAction(
            any(),
            wallpaperId: 'wall-2',
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        );

        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text("Set with today's free save"));
        await tester.pump(const Duration(milliseconds: 500));
        verify(
          () => service.performAction(
            any(),
            wallpaperId: shown,
            wallpaperSource: any(named: 'wallpaperSource'),
          ),
        ).called(wallNotFree ? 1 : 2);
        await tester.pump(const Duration(seconds: 2));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  /// Holds the next wallpaper back, taps the claim button, then closes the sheet and opens it again.
  Future<(First48hRitualCubit, Completer<OnboardingWallpaperVm?>)> reopenDuringClaim(
    WidgetTester tester, {
    required bool success,
  }) async {
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null));
    final Completer<OnboardingWallpaperVm?> next = Completer<OnboardingWallpaperVm?>();
    when(() => service.recommendForOnboarding(any())).thenAnswer((_) => next.future);
    final First48hRitualCubit cubit = await claimDrop(tester, success: success, wallNotFree: !success);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(RitualRevealCard), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(cubit.state.stage, RitualStage.day1Unlocked);
    return (cubit, next);
  }

  const OnboardingWallpaperVm secondWall = OnboardingWallpaperVm(
    fullUrl: '',
    thumbnailUrl: 'https://example.com/2.jpg',
    sourceCategory: '',
    wallpaperId: 'wall-2',
    wallpaperSource: WallpaperSource.prism,
  );

  Future<void> tapClaim(WidgetTester tester) async {
    final Finder claim = find.text("Set with today's free save");
    await tester.ensureVisible(claim);
    await tester.pump();
    await tester.tap(claim);
    await tester.pump();
  }

  RitualRevealCard card(WidgetTester tester) => tester.widget<RitualRevealCard>(find.byType(RitualRevealCard));

  VerificationResult verifyClaims(String wallpaperId) => verify(
    () => service.performAction(
      any(),
      wallpaperId: wallpaperId,
      wallpaperSource: any(named: 'wallpaperSource'),
    ),
  );

  testWidgets('a reveal that was opened during a swap moves on to the new wallpaper', (WidgetTester tester) async {
    final (First48hRitualCubit cubit, Completer<OnboardingWallpaperVm?> next) = await reopenDuringClaim(
      tester,
      success: false,
    );
    next.complete(secondWall);
    await tester.pump();
    expect(cubit.state.day1Drop!.wallpaperId, 'wall-2');

    await tapClaim(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(card(tester).drop.wallpaperId, 'wall-2');
    verifyClaims('wall-1').called(1);
    verifyNever(
      () => service.performAction(
        any(),
        wallpaperId: 'wall-2',
        wallpaperSource: any(named: 'wallpaperSource'),
      ),
    );

    await tapClaim(tester);
    await tester.pump(const Duration(seconds: 4));
    verifyClaims('wall-2').called(1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final bool tapBeforeEnd in <bool>[true, false]) {
    testWidgets(
      'a claim is not sent again from a reveal opened during it, tapped ${tapBeforeEnd ? 'before' : 'after'} its end',
      (WidgetTester tester) async {
        final (First48hRitualCubit cubit, Completer<OnboardingWallpaperVm?> next) = await reopenDuringClaim(
          tester,
          success: true,
        );
        if (tapBeforeEnd) await tapClaim(tester);
        next.complete(secondWall);
        await tester.pump();
        if (!tapBeforeEnd) await tapClaim(tester);
        await tester.pump(const Duration(seconds: 2));

        expect(cubit.state.stage, RitualStage.day1Claimed);
        verifyClaims('wall-1').called(1);
        expect(card(tester).claimed, isTrue);
        await tester.pump(const Duration(seconds: 2));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
