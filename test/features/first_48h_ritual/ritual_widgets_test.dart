import 'dart:ui' as ui;

import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_day2_backup_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_home_strip.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_reveal_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_teaser_card.dart';
import 'package:Prism/features/onboarding_v2/src/services/first_wallpaper_service.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/in_memory_local_store.dart';

class _MockFirstWallpaperService extends Mock implements FirstWallpaperService {}

class _MockWallOfTheDayRepository extends Mock implements WallOfTheDayRepository {}

class _StubDropProvider extends RitualDropCandidateProvider {
  _StubDropProvider() : super(_MockFirstWallpaperService(), _MockWallOfTheDayRepository());

  @override
  Future<RitualDropPreview?> prepareDrop({
    required int ritualDay,
    required DateTime unlockAtUtc,
    required List<String> tasteTags,
    required String fallbackStyleLabel,
    Set<String> excludeWallpaperIds = const <String>{},
  }) async {
    return RitualDropPreview(
      dropId: 'drop_$ritualDay',
      wallpaperId: 'wall_$ritualDay',
      wallpaperSource: WallpaperSource.prism,
      fullUrl: '',
      thumbnailUrl: '',
      styleLabel: 'Dark Minimal',
      paletteArgb: RitualDropCandidateProvider.defaultDarkPaletteArgb,
      unlockAtUtc: unlockAtUtc.toUtc(),
      ritualDay: ritualDay,
    );
  }
}

RitualDropPreview _sampleDrop({int ritualDay = 1, String thumbnailUrl = ''}) => RitualDropPreview(
  dropId: 'drop_day_$ritualDay',
  wallpaperId: 'wall_$ritualDay',
  wallpaperSource: WallpaperSource.prism,
  fullUrl: '',
  thumbnailUrl: thumbnailUrl,
  styleLabel: 'Dark Minimal',
  paletteArgb: const <int>[0xFF151922, 0xFF28344A, 0xFF4B6283, 0xFF93A8C7],
  unlockAtUtc: DateTime(2026, 12, 2, 9, 0).toUtc(),
  ritualDay: ritualDay,
);

Widget _wrap(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (BuildContext context, Widget? inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
      child: inner!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Center(child: SizedBox(width: 390, child: child)),
      ),
    ),
  );
}

void main() {
  setUp(() {
    First48hRitualConfig.resetOverrides();
  });

  tearDown(() {
    First48hRitualConfig.resetOverrides();
  });

  group('RitualSetupCard', () {
    testWidgets('shows Android WOTD widget pin copy with exactly 1 Glint >= 48px and neutral dismiss', (
      WidgetTester tester,
    ) async {
      bool accepted = false;
      bool dismissed = false;
      bool switched = false;

      await tester.pumpWidget(
        _wrap(
          RitualSetupCard(
            hookType: RitualSetupHookType.androidPinWidget,
            alternateHookType: RitualSetupHookType.androidAutoRotate,
            onAccept: () => accepted = true,
            onDismiss: () => dismissed = true,
            onSwitchAlternate: () => switched = true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Fresh wallpaper on your Home Screen'), findsOneWidget);
      expect(find.text('Add widget'), findsOneWidget);
      expect(find.text('Or turn on Auto-rotate'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);

      final Finder glintFinder = find.byType(Glint);
      expect(glintFinder, findsOneWidget);
      expect(tester.widget<Glint>(glintFinder).size, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Add widget'));
      await tester.pump();
      expect(accepted, isTrue);

      await tester.tap(find.text('Or turn on Auto-rotate'));
      await tester.pump();
      expect(switched, isTrue);

      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect(dismissed, isTrue);
    });

    testWidgets('shows Android Match Accent fallback and iOS Widget / Shortcuts copy', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(RitualSetupCard(hookType: RitualSetupHookType.androidMatchAccent, onAccept: () {}, onDismiss: () {})),
      );
      await tester.pump();
      expect(find.text("Match your phone's accent colors"), findsOneWidget);
      expect(find.text('Match accent'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          RitualSetupCard(
            hookType: RitualSetupHookType.iosWidget,
            alternateHookType: RitualSetupHookType.iosShortcut,
            onAccept: () {},
            onDismiss: () {},
            onSwitchAlternate: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text("See tomorrow's pick on your Lock Screen"), findsOneWidget);
      expect(find.text('Show me how'), findsOneWidget);
      expect(find.text('Set up Day & Night pair'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          RitualSetupCard(
            hookType: RitualSetupHookType.iosShortcut,
            alternateHookType: RitualSetupHookType.iosWidget,
            onAccept: () {},
            onDismiss: () {},
            onSwitchAlternate: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Swap automatically, morning and night'), findsOneWidget);
      expect(find.text('Add Shortcut'), findsOneWidget);
      expect(find.text('Or add the widget'), findsOneWidget);
    });
  });

  group('RitualTeaserCard', () {
    testWidgets('has zero Glint widgets and requests notification permission ONLY on explicit CTA tap', (
      WidgetTester tester,
    ) async {
      int remindTaps = 0;
      int dismissTaps = 0;

      await tester.pumpWidget(
        _wrap(RitualTeaserCard(drop: _sampleDrop(), onRemindTap: () => remindTaps++, onDismiss: () => dismissTaps++)),
      );
      await tester.pump();

      expect(find.text("Tomorrow's 9 AM Drop"), findsOneWidget);
      expect(find.text('Dark Minimal · 4K'), findsOneWidget);
      expect(find.text("Free with tomorrow's daily save."), findsOneWidget);
      expect(find.text('Remind me at 9:00 AM'), findsOneWidget);
      expect(find.text("I'll check back"), findsOneWidget);
      // Zero Glint on preview/teaser canvas.
      expect(find.byType(Glint), findsNothing);
      // Blurred preview exists.
      expect(find.byType(ImageFiltered), findsOneWidget);
      // Never triggers notification permission on render.
      expect(remindTaps, 0);

      // Neutral dismiss never requests notification permission.
      await tester.tap(find.text("I'll check back"));
      await tester.pump();
      expect(dismissTaps, 1);
      expect(remindTaps, 0);

      // Explicit opt-in tap invokes notification permission callback.
      await tester.tap(find.text('Remind me at 9:00 AM'));
      await tester.pump();
      expect(remindTaps, 1);
    });
  });

  group('RitualRevealCard', () {
    testWidgets('has zero Glint widgets, respects Reduce Motion, and adapts CTA per platform', (
      WidgetTester tester,
    ) async {
      // With animations enabled, blur filter is active on initial frame.
      await tester.pumpWidget(
        _wrap(
          RitualRevealCard(
            drop: _sampleDrop(),
            targetPlatformOverride: TargetPlatform.android,
            onClaim: () {},
            onMoreLikeThis: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Glint), findsNothing);
      expect(find.text("Set with today's free save"), findsOneWidget);
      expect(find.byType(ImageFiltered), findsOneWidget);
      final ImageFiltered filtered = tester.widget<ImageFiltered>(find.byType(ImageFiltered));
      expect(filtered.imageFilter, isA<ui.ImageFilter>());

      // With Reduce Motion enabled, blur is skipped immediately on first frame.
      await tester.pumpWidget(
        _wrap(
          RitualRevealCard(
            drop: _sampleDrop(),
            targetPlatformOverride: TargetPlatform.iOS,
            onClaim: () {},
            onMoreLikeThis: () {},
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();
      expect(find.byType(Glint), findsNothing);
      expect(find.text("Save with today's free save"), findsOneWidget);
      expect(find.byType(ImageFiltered), findsNothing);

      // Claimed state displays streak progress and Day-2 teaser line.
      await tester.pumpWidget(
        _wrap(
          RitualRevealCard(
            drop: _sampleDrop(ritualDay: 1),
            claimed: true,
            streakDay: 2,
            onClaim: () {},
            onMoreLikeThis: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Day 2 streak active'), findsOneWidget);
      expect(find.text('Next drop: Tomorrow at 9:00 AM'), findsOneWidget);
    });

    testWidgets('shows a wallpaper that ships with the app from its file', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(
          RitualRevealCard(
            drop: _sampleDrop(thumbnailUrl: '/tmp/starter-sunset.jpg'),
            onClaim: () {},
            onMoreLikeThis: () {},
          ),
        ),
      );
      final Image image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<FileImage>().having((FileImage i) => i.file.path, 'path', '/tmp/starter-sunset.jpg'));
    });
  });

  group('RitualDay2BackupCard & RitualSave4Banner', () {
    testWidgets('Day-2 backup card has 1 Glint >= 48px and neutral Stay anonymous exit', (WidgetTester tester) async {
      bool signedIn = false;
      bool dismissed = false;

      await tester.pumpWidget(
        _wrap(RitualDay2BackupCard(onSignIn: () => signedIn = true, onDismiss: () => dismissed = true)),
      );
      await tester.pump();

      expect(find.text('Keep your 3-day streak'), findsOneWidget);
      expect(find.text('Continue with Apple / Google'), findsOneWidget);
      expect(find.text('Stay anonymous'), findsOneWidget);

      final Finder glintFinder = find.byType(Glint);
      expect(glintFinder, findsOneWidget);
      expect(tester.widget<Glint>(glintFinder).size, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Continue with Apple / Google'));
      await tester.pump();
      expect(signedIn, isTrue);

      await tester.tap(find.text('Stay anonymous'));
      await tester.pump();
      expect(dismissed, isTrue);
    });

    testWidgets('Save-4 banner shows notify link only when push is not enabled', (WidgetTester tester) async {
      await tester.pumpWidget(_wrap(RitualSave4Banner(pushAlreadyEnabled: false, onNotifyTap: () {})));
      await tester.pump();
      expect(find.text('Notify me at 9:00 AM'), findsOneWidget);

      await tester.pumpWidget(_wrap(RitualSave4Banner(pushAlreadyEnabled: true, onNotifyTap: () {})));
      await tester.pump();
      expect(find.text('Notify me at 9:00 AM'), findsNothing);
    });
  });

  group('RitualHomeStrip', () {
    late InMemoryLocalStore localStore;
    late First48hRitualCubit cubit;
    late DateTime now;

    setUp(() async {
      localStore = InMemoryLocalStore();
      await localStore.init();
      now = DateTime(2026, 12, 1, 18, 0);
      cubit = First48hRitualCubit(
        First48hRitualStore(SettingsLocalDataSource(localStore)),
        _StubDropProvider(),
        clock: () => now,
      );
    });

    tearDown(() async {
      await cubit.close();
    });

    testWidgets('is a no-op when ritual_48h_enabled is false', (WidgetTester tester) async {
      First48hRitualConfig.enabledOverride = false;
      await tester.pumpWidget(_wrap(RitualHomeStrip(cubit: cubit, clock: () => now)));
      await tester.pump();
      expect(find.byType(PrismCard), findsNothing);
    });

    testWidgets('renders countdown strip before 9 AM, unlocked banner at 9 AM, and backup card after Day 2', (
      WidgetTester tester,
    ) async {
      First48hRitualConfig.enabledOverride = true;
      await cubit.recordFirstSaveCompleted(
        timeFromLaunchMs: 22000,
        matchIndex: 1,
        applyTarget: 'both',
        fallbackStyleLabel: 'Curated',
      );
      await cubit.dismissSetupHook(RitualSetupHookType.androidPinWidget);
      await cubit.dismissTeaserToFeed();

      // Waiting before 9:00 AM.
      await tester.pumpWidget(_wrap(RitualHomeStrip(cubit: cubit, clock: () => now, isAnonymousOverride: true)));
      await tester.pump();
      expect(find.text("Tomorrow's 9 AM Drop"), findsOneWidget);
      expect(find.text('Unlocks in 15h'), findsOneWidget);
      expect(find.byType(Glint), findsNothing);

      // Day 1 at 9:00 AM local -> unlocked banner.
      now = DateTime(2026, 12, 2, 9, 0);
      await cubit.refreshSchedule();
      await tester.pump();
      expect(find.text('Your 9 AM wallpaper is ready'), findsOneWidget);
      expect(find.text('Reveal'), findsOneWidget);
      expect(find.byType(Glint), findsNothing);

      // Claim Day 1 -> advance to Day 2 -> claim Day 2 -> Day-2 backup card for anonymous user.
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 2, fallbackStyleLabel: 'Curated');
      now = DateTime(2026, 12, 3, 9, 0);
      await cubit.refreshSchedule();
      await cubit.claimCurrentDrop(saveBucket: 'daily_free', streakLength: 3, fallbackStyleLabel: 'Curated');
      await tester.pump();
      expect(find.text('Keep your 3-day streak'), findsOneWidget);
      expect(find.byType(Glint), findsOneWidget);
    });
  });
}
