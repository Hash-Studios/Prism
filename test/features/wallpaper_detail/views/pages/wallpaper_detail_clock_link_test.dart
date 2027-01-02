import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/ads/views/widgets/download_button.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/lock_screen_composer/domain/composed_save.dart';
import 'package:Prism/features/readability/domain/readability.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_bloc.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_event.dart';
import 'package:Prism/features/wallpaper_detail/biz/bloc/wallpaper_detail_state.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_detail/data/wallpaper_tint_renderer.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/recommendation_state.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/wallpaper_detail_screen.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/favourite_test_scope.dart';
import '../../../../support/in_memory_local_store.dart';
import '../../../../support/offline_asset_fixture.dart';

class _MockWallpaperDetailBloc extends MockBloc<WallpaperDetailEvent, WallpaperDetailState>
    implements WallpaperDetailBloc {}

class _FixedCopyRepository implements WallpaperPositionRepository {
  _FixedCopyRepository(this.directory);

  final Directory directory;
  int renders = 0;
  final List<String> inputs = <String>[];
  final List<Size> sizes = <Size>[];

  @override
  Future<PlacementSource> load(String url) async {
    inputs.add(url);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final image = await picture.toImage(1, 1);
    picture.dispose();
    return PlacementSource(image: image, dominantColor: const Color(0xFF000000));
  }

  @override
  Future<File> render(
    PlacementSource source,
    WallpaperPlacement placement,
    Size outputSize, {
    bool lossless = false,
  }) async {
    sizes.add(outputSize);
    final folder = Directory('${directory.path}/fixed-${renders++}')..createSync();
    return File('assets/images/prism.webp').copySync('${folder.path}/fixed.webp');
  }
}

const String _previewLink =
    'https://us-central1-123.cloudfunctions.net/wallpaperPreview?id=clock-wall&thumb=https%3A%2F%2Fimg.test%2Fthumb.jpg&fmt=webp&w=2560';

FeedItemEntity _prism() => const FeedItemEntity.prism(
  id: 'clock-wall',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'clock-wall',
      source: WallpaperSource.prism,
      fullUrl: 'https://img.test/original.jpg',
      thumbnailUrl: 'https://img.test/thumb.jpg',
    ),
  ),
);

FeedItemEntity _prismWithoutSafeThumbnail() => const FeedItemEntity.prism(
  id: 'clock-wall',
  wallpaper: PrismWallpaper(
    core: WallpaperCore(
      id: 'clock-wall',
      source: WallpaperSource.prism,
      fullUrl: 'https://img.test/original.jpg',
      thumbnailUrl: 'https://img.test/original.jpg',
    ),
  ),
);

FeedItemEntity _wallhaven() => const FeedItemEntity.wallhaven(
  id: 'wallhaven-ab',
  wallpaper: WallhavenWallpaper(
    core: WallpaperCore(
      id: 'wallhaven-ab',
      source: WallpaperSource.wallhaven,
      fullUrl: 'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg',
      thumbnailUrl: 'https://th.wallhaven.cc/small/ab/wallhaven-ab.jpg',
    ),
  ),
);

void main() {
  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  group('iOS phone preview link', () {
    setUpFavouriteCounts();

    late SettingsLocalDataSource settings;
    late OfflineAssetFixture offlineAssets;

    setUp(() async {
      app_state.prismUser = app_constants.createGuestPrismUser()
        ..id = 'signed-in-user'
        ..loggedIn = true;
      offlineAssets = await OfflineAssetFixture.create(cacheMissByDefault: true);
      offlineAssets.install();
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      getIt.registerSingleton<SettingsLocalDataSource>(settings);
      getIt.registerSingleton<FavoritesLocalDataSource>(FavoritesLocalDataSource(InMemoryLocalStore()));
      getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(settings));
      getIt.registerSingleton<DownloadedWallIndex>(DownloadedWallIndex(settings));
    });

    tearDown(() async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      await offlineAssets.dispose();
      await getIt.reset();
    });

    Future<void> pumpDetail(WidgetTester tester, FeedItemEntity entity, {File? localFile, Color? tint}) async {
      final _MockWallpaperDetailBloc bloc = _MockWallpaperDetailBloc();
      final WallpaperDetailLoaded state = WallpaperDetailLoaded(
        recommendations: const RecommendationState.exhausted(),
        entity: entity,
        paletteLoading: false,
        accent: tint,
        colorChanged: tint != null,
      );
      whenListen(bloc, const Stream<WallpaperDetailState>.empty(), initialState: state.copyWith(panelCollapsed: false));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<WallpaperDetailBloc>.value(
            value: bloc,
            child: WallpaperDetailScreen(entity: entity, localFile: localFile),
          ),
        ),
      );
      await tester.pump();
    }

    Future<ClockOverlay> openPreview(WidgetTester tester, FeedItemEntity entity, {File? localFile, Color? tint}) async {
      await pumpDetail(tester, entity, localFile: localFile, tint: tint);
      await tester.tap(find.byTooltip(AppLocalizationsEn().wallpaperPreviewOnScreen));
      await tester.pumpAndSettle();
      return tester.widget<ClockOverlay>(find.byType(ClockOverlay));
    }

    testWidgets('preparing another fixed Save leaves the first Save source readable', (tester) async {
      getIt.registerSingleton<WallpaperPositionRepository>(_FixedCopyRepository(offlineAssets.directory));
      final overlay = await openPreview(tester, _wallhaven());
      final firstSave =
          overlay.saveAction!('Save', const <ReadabilityFix>[
                ReadabilityFix(ReadabilityZone.clock, ReadabilityFixKind.dim),
              ], null)
              as DownloadButton;
      final secondSave =
          overlay.saveAction!('Save', const <ReadabilityFix>[
                ReadabilityFix(ReadabilityZone.icons, ReadabilityFixKind.dim),
              ], null)
              as DownloadButton;
      await tester.runAsync(() async {
        final first = await firstSave.variant!.prepareAuthorized!('unused');
        final second = await secondSave.variant!.prepareAuthorized!('unused');
        await Future<void>.delayed(Duration.zero);
        expect(await File(first).readAsBytes(), isNotEmpty);
        expect(await File(second).readAsBytes(), isNotEmpty);
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a composed Save has the shape of the preview, also on a tablet on its side', (tester) async {
      final repository = _FixedCopyRepository(offlineAssets.directory);
      getIt.registerSingleton<WallpaperPositionRepository>(repository);
      final overlay = await openPreview(tester, _wallhaven());
      final save =
          overlay.saveAction!(
                'Save',
                const <ReadabilityFix>[],
                ComposedSave(
                  placement: const WallpaperPlacement(topScrimStrength: 0.28),
                  frame: const Size(1024, 768),
                  confirm: () async => null,
                ),
              )
              as DownloadButton;
      await tester.runAsync(() => save.variant!.prepareAuthorized!('unused'));
      expect(repository.sizes.single, const Size(1024, 768));
      expect(save.variant!.key, 'lsc_0_0_100_28_wide');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a fixed Save discards only the folder it rendered, never its source', (tester) async {
      getIt.registerSingleton<WallpaperPositionRepository>(_FixedCopyRepository(offlineAssets.directory));
      final overlay = await openPreview(tester, _wallhaven());
      final save =
          overlay.saveAction!('Save', const <ReadabilityFix>[
                ReadabilityFix(ReadabilityZone.clock, ReadabilityFixKind.dim),
              ], null)
              as DownloadButton;
      await tester.runAsync(() async {
        final File source = File('${offlineAssets.directory.path}/source/wall.png')..createSync(recursive: true);
        final String first = await save.variant!.prepareAuthorized!(source.path);
        final String second = await save.variant!.prepareAuthorized!(source.path);

        await save.variant!.discard!(first);

        expect(await File(first).parent.exists(), isFalse);
        expect(await File(second).exists(), isTrue);
        expect(await source.exists(), isTrue);
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('discarding a fixed tint keeps the tint renderer copy and original', (tester) async {
      final repository = _FixedCopyRepository(offlineAssets.directory);
      getIt.registerSingleton<WallpaperPositionRepository>(repository);
      final File source = offlineAssets.createImageSync('original.png');
      const Color tint = Color(0xFF663399);
      final overlay = await openPreview(tester, _wallhaven(), localFile: source, tint: tint);
      final save =
          overlay.saveAction!('Save', const <ReadabilityFix>[
                ReadabilityFix(ReadabilityZone.clock, ReadabilityFixKind.dim),
              ], null)
              as DownloadButton;
      await tester.runAsync(() async {
        final String rendered = await save.variant!.prepareAuthorized!(source.path);
        final String tinted = repository.inputs.single;
        expect(tinted, contains('/prism_tint/'));
        expect(await File(tinted).exists(), isTrue);

        await save.variant!.discard!(rendered);

        expect(await File(rendered).parent.exists(), isFalse);
        expect(await File(tinted).exists(), isTrue);
        expect(await source.exists(), isTrue);
        await clearTintedWallpapers();
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('discarding a fixed saved variation keeps the Downloads file', (tester) async {
      final repository = _FixedCopyRepository(offlineAssets.directory);
      getIt.registerSingleton<WallpaperPositionRepository>(repository);
      final File source = offlineAssets.createImageSync('wall_tint-663399.png');
      final overlay = await openPreview(tester, _wallhaven(), localFile: source);
      final save =
          overlay.saveAction!('Save', const <ReadabilityFix>[
                ReadabilityFix(ReadabilityZone.clock, ReadabilityFixKind.dim),
              ], null)
              as DownloadButton;
      await tester.runAsync(() async {
        final String rendered = await save.variant!.prepare();
        expect(repository.inputs, <String>[source.path]);
        expect(save.variant!.key, startsWith('tint-663399-'));

        await save.variant!.discard!(rendered);

        expect(await File(rendered).parent.exists(), isFalse);
        expect(await source.exists(), isTrue);
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('each composition of a reopened wall is saved under its own name', (tester) async {
      final File source = offlineAssets.createImageSync('wallhaven-ab.jpg');
      await getIt<DownloadedWallIndex>().remember(
        link: 'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg',
        id: 'wallhaven-ab',
        source: WallpaperSource.wallhaven,
      );
      final overlay = await openPreview(tester, _wallhaven(), localFile: source);
      DownloadButton save(WallpaperPlacement? placement) =>
          overlay.saveAction!(
                'Save',
                const <ReadabilityFix>[],
                placement == null
                    ? null
                    : ComposedSave(placement: placement, frame: const Size(393, 852), confirm: () async => placement),
              )
              as DownloadButton;

      expect(save(null).savedIdentity, 'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg');
      final DownloadButton first = save(const WallpaperPlacement(zoom: 1.09));
      final DownloadButton second = save(const WallpaperPlacement(zoom: 1.18));
      expect(<String?>[first.savedIdentity, second.savedIdentity], <String?>[null, null]);
      expect(first.variant!.key, isNot(second.variant!.key));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the iOS phone preview of a Prism wall shows its display derivative, not the thumbnail', (
      tester,
    ) async {
      final ClockOverlay overlay = await openPreview(tester, _prism());

      expect(overlay.link, _previewLink);
      expect(overlay.link, isNot('https://img.test/thumb.jpg'));
      expect(overlay.link, isNot(contains('original.jpg')));
      expect(overlay.thumbnailUrl, 'https://img.test/thumb.jpg');
      expect(overlay.file, isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the iOS phone preview of a Wallhaven wall shows its full URL', (tester) async {
      final ClockOverlay overlay = await openPreview(tester, _wallhaven());

      expect(overlay.link, 'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the iOS phone preview never reuses a Prism original as its thumbnail', (tester) async {
      final ClockOverlay overlay = await openPreview(tester, _prismWithoutSafeThumbnail());

      expect(overlay.link, isEmpty);
      expect(overlay.thumbnailUrl, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('setScreenDisplaySource for the Android Set screen', () {
    const String thumb = 'https://img.test/thumb.jpg';
    const String previewW1 =
        'https://us-central1-123.cloudfunctions.net/wallpaperPreview?id=w1&thumb=https%3A%2F%2Fimg.test%2Fthumb.jpg&fmt=webp&w=2560';

    test('a Prism request with no url previews the display derivative', () {
      expect(
        setScreenDisplaySource(
          const SetScreenRequest(
            url: '',
            thumbnailUrl: thumb,
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.prism,
          ),
        ).bestLink,
        previewW1,
      );
    });

    test('a Prism request with the original url still previews, never the original', () {
      expect(
        setScreenDisplaySource(
          const SetScreenRequest(
            url: 'https://img.test/original.jpg',
            thumbnailUrl: thumb,
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.prism,
          ),
        ).bestLink,
        previewW1,
      );
    });

    test('a downloaded local file is passed through as is', () {
      expect(
        setScreenDisplaySource(
          const SetScreenRequest(
            url: '/tmp/wall.png',
            thumbnailUrl: thumb,
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.downloaded,
          ),
        ).bestLink,
        '/tmp/wall.png',
      );
    });

    test('a Wallhaven request uses its url', () {
      expect(
        setScreenDisplaySource(
          const SetScreenRequest(
            url: 'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg',
            thumbnailUrl: 'https://th.wallhaven.cc/small/ab/wallhaven-ab.jpg',
            wallpaperId: 'wallhaven-ab',
            wallpaperSource: WallpaperSource.wallhaven,
          ),
        ).bestLink,
        'https://w.wallhaven.cc/full/ab/wallhaven-ab.jpg',
      );
    });

    test('a non-Prism request with an empty url falls back to the thumbnail', () {
      expect(
        setScreenDisplaySource(
          const SetScreenRequest(
            url: '',
            thumbnailUrl: thumb,
            wallpaperId: 'w1',
            wallpaperSource: WallpaperSource.wallhaven,
          ),
        ).bestLink,
        thumb,
      );
    });
  });
}
