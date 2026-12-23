import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/personalization/personalized_interests_catalog.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/editors_choice/biz/editors_choice_cubit.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/navigation/views/widgets/personalized_feed_settings_bottom_sheet.dart';
import 'package:Prism/features/onboarding_v2/src/domain/usecases/save_interests_usecase.dart';
import 'package:Prism/features/personalized_feed/biz/bloc/personalized_feed_bloc.j.dart';
import 'package:Prism/features/personalized_feed/domain/entities/feed_mix.dart';
import 'package:Prism/features/personalized_feed/domain/entities/home_feed_chip.dart';
import 'package:Prism/features/personalized_feed/views/pages/personalized_feed_screen.dart';
import 'package:Prism/features/personalized_feed/views/widgets/home_feed_tab_bar.dart';
import 'package:Prism/features/trending/biz/bloc/trending_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/weekly_challenges/biz/weekly_challenges_cubit.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:bloc_test/bloc_test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_remote_config_platform_interface/firebase_remote_config_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mocktail/mocktail.dart';

import '../../support/empty_editors_choice_repository.dart';
import '../../support/empty_mood_repository.dart';
import '../../support/empty_weekly_challenges_repository.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';

class _MockPersonalizedFeedBloc extends MockBloc<PersonalizedFeedEvent, PersonalizedFeedState>
    implements PersonalizedFeedBloc {}

class _MockSaveInterestsUseCase extends Mock implements SaveInterestsUseCase {}

class _MockTrendingBloc extends MockBloc<TrendingEvent, TrendingState> implements TrendingBloc {}

class _MockWotdBloc extends MockBloc<WotdEvent, WotdState> implements WotdBloc {}

class _MockNotificationsBloc extends MockBloc<InAppNotificationsEvent, InAppNotificationsState>
    implements InAppNotificationsBloc {}

class _MockCategoryFeedBloc extends MockBloc<CategoryFeedEvent, CategoryFeedState> implements CategoryFeedBloc {}

Widget _withCategoryFeedBloc(Widget child) {
  final bloc = _MockCategoryFeedBloc();
  when(() => bloc.state).thenReturn(CategoryFeedState.initial());
  return BlocProvider<CategoryFeedBloc>.value(value: bloc, child: child);
}

class _FailingClearStore extends TasteSignalStore {
  _FailingClearStore(super.settingsLocal);

  @override
  Future<void> clear({bool allowReseed = false}) async => throw StateError('disk full');
}

class _FakeFirebaseRemoteConfigPlatform extends FirebaseRemoteConfigPlatform {
  String interests = '';

  @override
  FirebaseRemoteConfigPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseRemoteConfigPlatform setInitialValues({required Map<Object?, Object?> remoteConfigValues}) => this;

  @override
  String getString(String key) => key == app_constants.personalizedInterestsRemoteConfigKey ? interests : '';
}

String _interestCatalogJson(List<String> names) => jsonEncode(<Map<String, Object>>[
  for (final name in names)
    <String, Object>{
      'name': name,
      'query': name.toLowerCase(),
      'imageUrl': 'https://example.com/$name.jpg',
      'sources': <String>['wallhaven'],
    },
]);

/// Glint loops, so a screen that shows it never settles: pump a bounded time instead.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

const List<String> _names = <String>['Nature', 'Abstract', 'Space', 'Minimal', 'Cars'];

final List<PersonalizedInterest> _catalog = <PersonalizedInterest>[
  for (final String name in _names)
    PersonalizedInterest(name: name, query: name, imageUrl: '', sources: const <WallpaperSource>[]),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TasteSignalStore store;
  late _FakeFirebaseRemoteConfigPlatform remoteConfig;
  List<String>? savedInterests;
  FeedMix? savedMix;
  bool? savedHideAi;

  setUpAll(() async {
    registerFallbackValue(const SaveInterestsParams(interests: <String>[]));
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    remoteConfig = _FakeFirebaseRemoteConfigPlatform();
    FirebaseRemoteConfigPlatform.instance = remoteConfig;
  });

  tearDown(() => toasts.overlayResolver = null);

  void showToastsInTree(WidgetTester tester) {
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
  }

  setUp(() {
    personalizedFeedSettingsRevision.value = 0;
    store = TasteSignalStore(SettingsLocalDataSource(InMemoryLocalStore()));
    savedInterests = null;
    savedMix = null;
    savedHideAi = null;
  });

  /// Opens [sheet] in a Prism sheet, the way the app does. PrismSheetBody needs the sheet around it.
  Future<void> openSheet(
    WidgetTester tester,
    Widget sheet, {
    Size size = const Size(600, 844),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme,
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: TextButton(
              onPressed: () => showPrismSheet<void>(
                context,
                detents: const <PrismSheetDetent>[PrismSheetDetent.large],
                builder: (_) => sheet,
              ),
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
    );
    showToastsInTree(tester);
    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
  }

  Future<void> pumpSheet(
    WidgetTester tester, {
    Size size = const Size(600, 844),
    Set<String> initial = const <String>{'Nature', 'Abstract'},
  }) async {
    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: initial,
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (List<String> interests, FeedMix mix, bool hideAi) async {
          savedInterests = interests;
          savedMix = mix;
          savedHideAi = hideAi;
          return true;
        },
      ),
      size: size,
    );
  }

  FilledButton saveButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));

  testWidgets('For you settings save before Firebase readiness and load remote interests when reopened', (
    tester,
  ) async {
    final previousUser = app_state.prismUser;
    final apps = MethodChannelFirebase.appInstances;
    final ready = Completer<bool>();
    FirebaseInit.setFuture(ready.future);
    final settings = SettingsLocalDataSource(InMemoryLocalStore());
    await settings.set(
      app_constants.personalizedInterestsLocalCacheKey,
      _interestCatalogJson(<String>['Alpha', 'Beta', 'Gamma', 'Delta']),
    );
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(settings));
    app_state.prismUser = app_constants.createGuestPrismUser();
    addTearDown(() async {
      app_state.prismUser = previousUser;
      MethodChannelFirebase.appInstances = apps;
      remoteConfig.interests = '';
      if (!ready.isCompleted) ready.complete(true);
      await getIt.reset();
    });
    MethodChannelFirebase.appInstances = {};
    tester.view.physicalSize = const Size(600, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: _withCategoryFeedBloc(
          DefaultTabController(
            length: HomeFeedChip.values.length,
            child: Builder(
              builder: (context) => Scaffold(
                body: HomeFeedTabBar(
                  controller: DefaultTabController.of(context),
                  selected: HomeFeedChip.forYou,
                  onSelected: (_) {},
                  onTuneTap: () => unawaited(openPersonalizedFeedSettingsBottomSheet(context)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    showToastsInTree(tester);
    await tester.tap(find.text('For you'));
    await tester.pumpAndSettle();

    expect(find.text('Tune your feed'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Interest: Delta, selected'));
    await tester.tap(find.bySemanticsLabel('Interest: Delta, selected'));
    await tester.ensureVisible(find.text('Adventurous'));
    await tester.tap(find.text('Adventurous'));
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(PersonalizedInterestsCatalog.selectedFromLocal(settings), <String>['Alpha', 'Beta', 'Gamma']);
    expect(settings.get<String>(app_constants.personalizedFeedMixLocalKey), 'adventurous');
    expect(personalizedFeedSettingsRevision.value, 1);
    expect(find.text('Tune your feed'), findsNothing);

    await settings.set(app_constants.personalizedInterestsLocalCacheKey, '');
    await settings.set('onboarding_v2_interests', '');
    await tester.tap(find.text('For you'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Interest: Space, selected'), findsOneWidget);
    await tester.ensureVisible(find.text('Familiar'));
    await tester.tap(find.text('Familiar'));
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(PersonalizedInterestsCatalog.selectedFromLocal(settings), <String>[
      'Space',
      'Scenery',
      'Vehicles',
      'Animals',
    ]);
    expect(settings.get<String>(app_constants.personalizedFeedMixLocalKey), 'familiar');
    expect(personalizedFeedSettingsRevision.value, 2);

    MethodChannelFirebase.appInstances = apps;
    remoteConfig.interests = _interestCatalogJson(<String>['Epsilon', 'Zeta', 'Eta']);
    ready.complete(true);
    await FirebaseInit.readyFuture;
    await tester.tap(find.text('For you'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Interest: Epsilon, not selected'), findsOneWidget);
    expect(find.bySemanticsLabel('Interest: Space, selected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Hide AI chip is off by default, saves on, and Reset turns it off again', (tester) async {
    await pumpSheet(tester);
    await tester.ensureVisible(find.text('Hide AI'));
    bool selected() =>
        tester
            .getSemantics(find.bySemanticsLabel('Hide AI'))
            .getSemanticsData()
            .flagsCollection
            .isSelected
            .toBoolOrNull() ==
        true;
    final SemanticsHandle handle = tester.ensureSemantics();
    expect(selected(), isFalse);

    await tester.tap(find.text('Hide AI'));
    await tester.pumpAndSettle();
    expect(selected(), isTrue);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(selected(), isFalse);

    await tester.tap(find.text('Hide AI'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(savedHideAi, isTrue);
    handle.dispose();
  });

  testWidgets('Save needs at least three interests', (tester) async {
    await pumpSheet(tester);
    expect(find.text('2 picked'), findsOneWidget);
    expect(find.text('Pick at least 3'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);

    await tester.tap(find.bySemanticsLabel('Interest: Space, not selected'));
    await tester.pumpAndSettle();

    expect(find.text('3 picked'), findsOneWidget);
    expect(find.text('Pick at least 3'), findsNothing);
    expect(find.bySemanticsLabel('Interest: Space, selected'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('interest tiles expose their tap action to accessibility', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpSheet(tester, initial: <String>{'Nature', 'Abstract', 'Space'});

    expect(
      tester.getSemantics(find.bySemanticsLabel('Interest: Nature, selected')),
      isSemantics(label: 'Interest: Nature, selected', isButton: true, isSelected: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('failed save keeps the sheet open and re-enables Save', (tester) async {
    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (List<String> _, FeedMix _, bool _) async => false,
      ),
    );

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Tune your feed'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNotNull);
    expect(find.text('Could not save feed settings. Try again.'), findsOneWidget);
  });

  testWidgets('successful save publishes a revision after an unrelated revision during persistence', (tester) async {
    await store.record(TasteSignal(action: TasteAction.set, at: DateTime.now(), terms: const <String>['neon']));
    final Completer<bool> saveResult = Completer<bool>();
    var revisionChanges = 0;
    void countRevision() => revisionChanges++;
    personalizedFeedSettingsRevision.addListener(countRevision);
    addTearDown(() => personalizedFeedSettingsRevision.removeListener(countRevision));

    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (_, _, _) => saveResult.future,
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.tap(find.text('Clear'));
    await _settle(tester);
    expect(revisionChanges, 1);

    saveResult.complete(true);
    await tester.pumpAndSettle();

    expect(revisionChanges, 2);
  });

  testWidgets('successful save publishes a revision after the sheet is dismissed during persistence', (tester) async {
    final Completer<bool> saveResult = Completer<bool>();
    var revisionChanges = 0;
    void countRevision() => revisionChanges++;
    personalizedFeedSettingsRevision.addListener(countRevision);
    addTearDown(() => personalizedFeedSettingsRevision.removeListener(countRevision));

    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (_, _, _) => saveResult.future,
      ),
    );
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    // Drops events that earlier tests left in the buffer.
    AnalyticsRuntime.reset();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    // A change during the save is not part of it.
    await tester.tap(find.text('Minimal'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    saveResult.complete(true);
    await tester.pump();

    expect(revisionChanges, 1);
    final TuneFeedSavedEvent event = analytics.events.whereType<TuneFeedSavedEvent>().single;
    expect(event.interestsCount, 3);
    expect(event.durationMs, greaterThanOrEqualTo(20));
  });

  testWidgets('failed save does not publish a revision after the sheet is dismissed during persistence', (
    tester,
  ) async {
    final Completer<bool> saveResult = Completer<bool>();
    var revisionChanges = 0;
    void countRevision() => revisionChanges++;
    personalizedFeedSettingsRevision.addListener(countRevision);
    addTearDown(() => personalizedFeedSettingsRevision.removeListener(countRevision));

    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (_, _, _) => saveResult.future,
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    saveResult.complete(false);
    await tester.pump();

    expect(revisionChanges, 0);
  });

  testWidgets('thrown save error also releases the saving state', (tester) async {
    await openSheet(
      tester,
      PersonalizedFeedSettingsSheet(
        catalog: _catalog,
        initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
        initialFeedMix: FeedMix.balanced,
        tasteSignals: store,
        onSave: (_, _, _) async => throw StateError('save failed'),
      ),
    );
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Tune your feed'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNotNull);
    expect(find.text('Could not save feed settings. Try again.'), findsOneWidget);
  });

  testWidgets('remote save failure does not overwrite local interests', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    const List<String> previous = <String>['Nature', 'Abstract', 'Space'];
    await settings.set('onboarding_v2_interests', previous.join(','));
    final _MockSaveInterestsUseCase saveInterests = _MockSaveInterestsUseCase();
    when(() => saveInterests(any())).thenAnswer((_) async => Result.error(const NetworkFailure('offline')));
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(settings));
    getIt.registerSingleton<SaveInterestsUseCase>(saveInterests);
    app_state.prismUser = app_constants.createGuestPrismUser()..loggedIn = true;
    addTearDown(() async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    tester.view.physicalSize = const Size(600, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: _withCategoryFeedBloc(
          Builder(
            builder: (BuildContext context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(openPersonalizedFeedSettingsBottomSheet(context)),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.byType(PrismSheetBody), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Interest: Nature, selected'));
    await tester.tap(find.bySemanticsLabel('Interest: Nature, selected'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.bySemanticsLabel('Interest: Aesthetic, not selected'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.bySemanticsLabel('Interest: Aesthetic, not selected'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(PersonalizedInterestsCatalog.selectedFromLocal(settings), previous);
    expect(find.text('Tune your feed'), findsOneWidget);
    expect(personalizedFeedSettingsRevision.value, 0);
    verify(() => saveInterests(any())).called(1);
  });

  for (final Brightness brightness in Brightness.values) {
    testWidgets('discovery uses the shared segmented control in ${brightness.name} mode', (tester) async {
      final ColorScheme scheme = ColorScheme.fromSeed(seedColor: const Color(0xff176b87), brightness: brightness);
      await openSheet(
        tester,
        PersonalizedFeedSettingsSheet(
          catalog: _catalog,
          initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
          initialFeedMix: FeedMix.balanced,
          tasteSignals: store,
          onSave: (_, _, _) async => true,
        ),
        theme: ThemeData(colorScheme: scheme),
      );

      expect(find.byType(PrismSegmented<FeedMix>), findsOneWidget);
      expect(find.text('Your taste, with a few surprises.'), findsOneWidget);
      await tester.ensureVisible(find.text('Familiar'));
      await tester.tap(find.text('Familiar'));
      await tester.pumpAndSettle();
      expect(find.text('Mostly what you already love.'), findsOneWidget);
    });
  }

  testWidgets('saving settings and clearing learning refresh an already-mounted feed', (tester) async {
    await store.record(TasteSignal(action: TasteAction.set, at: DateTime.now(), terms: const <String>['neon']));
    final _MockPersonalizedFeedBloc bloc = _MockPersonalizedFeedBloc();
    final PersonalizedFeedState failedState = PersonalizedFeedState.initial().copyWith(status: LoadStatus.failure);
    whenListen(bloc, const Stream<PersonalizedFeedState>.empty(), initialState: failedState);
    when(() => bloc.close()).thenAnswer((_) async {});
    getIt.registerSingleton<PersonalizedFeedBloc>(bloc);
    final _MockTrendingBloc trendingBloc = _MockTrendingBloc();
    when(() => trendingBloc.state).thenReturn(TrendingState.initial());
    when(trendingBloc.close).thenAnswer((_) async {});
    getIt.registerSingleton<TrendingBloc>(trendingBloc);
    getIt.registerSingleton<MoodsCubit>(MoodsCubit(const EmptyMoodRepository()));
    getIt.registerFactory<EditorsChoiceCubit>(() => EditorsChoiceCubit(const EmptyEditorsChoiceRepository()));
    getIt.registerFactory<WeeklyChallengesCubit>(() => WeeklyChallengesCubit(const EmptyWeeklyChallengesRepository()));
    final _MockWotdBloc wotd = _MockWotdBloc();
    when(() => wotd.state).thenReturn(WotdState.initial());
    final _MockNotificationsBloc notifications = _MockNotificationsBloc();
    when(() => notifications.state).thenReturn(InAppNotificationsState.initial());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await getIt.reset();
      personalizedFeedSettingsRevision.value = 0;
    });
    tester.view.physicalSize = const Size(600, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The failed feed shows a looping Glint state. Reduced motion lets pumpAndSettle finish.
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Scaffold(
          body: Column(
            children: <Widget>[
              Expanded(
                child: MultiBlocProvider(
                  providers: <BlocProvider<dynamic>>[
                    BlocProvider<WotdBloc>.value(value: wotd),
                    BlocProvider<InAppNotificationsBloc>.value(value: notifications),
                  ],
                  child: PersonalizedFeedScreen(onTuneTap: () {}),
                ),
              ),
              Builder(
                builder: (BuildContext context) => TextButton(
                  onPressed: () => showPrismSheet<void>(
                    context,
                    detents: const <PrismSheetDetent>[PrismSheetDetent.large],
                    builder: (_) => PersonalizedFeedSettingsSheet(
                      catalog: _catalog,
                      initialInterests: const <String>{'Nature', 'Abstract', 'Space'},
                      initialFeedMix: FeedMix.balanced,
                      tasteSignals: store,
                      onSave: (_, _, _) async => true,
                    ),
                  ),
                  child: const Text('Open settings'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('Open settings'));
    await _settle(tester);
    await tester.tap(find.text('Clear'));
    await _settle(tester);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _settle(tester);

    verify(() => bloc.add(const PersonalizedFeedEvent.settingsChanged())).called(2);
  });

  testWidgets('settings sheet remains usable on a short screen with keyboard inset', (tester) async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    const List<String> initial = <String>['Nature', 'Abstract', 'Space'];
    await settings.set('onboarding_v2_interests', initial.join(','));
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(settings));
    app_state.prismUser = app_constants.createGuestPrismUser();
    addTearDown(() async {
      app_state.prismUser = app_constants.createGuestPrismUser();
      await getIt.reset();
    });
    tester.view.physicalSize = const Size(600, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: _withCategoryFeedBloc(
          Builder(
            builder: (BuildContext context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(openPersonalizedFeedSettingsBottomSheet(context)),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final Finder save = find.widgetWithText(FilledButton, 'Save');
    expect(save, findsOneWidget);
    await tester.ensureVisible(save);
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(348));
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Tune your feed'), findsNothing);
    expect(PersonalizedInterestsCatalog.selectedFromLocal(settings), initial);
  });

  testWidgets('Save sends the chosen feed mix', (tester) async {
    await pumpSheet(tester, initial: <String>{'Nature', 'Abstract', 'Space'});

    await tester.ensureVisible(find.text('Adventurous'));
    await tester.tap(find.text('Adventurous'));
    await tester.pumpAndSettle();
    expect(find.text('More walls from outside your taste.'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(savedMix, FeedMix.adventurous);
    expect(savedMix!.name, 'adventurous');
    expect(savedInterests, unorderedEquals(<String>['Nature', 'Abstract', 'Space']));
  });

  testWidgets('learned terms show until cleared', (tester) async {
    await store.record(TasteSignal(action: TasteAction.set, at: DateTime.now(), terms: const <String>['neon']));
    await pumpSheet(tester);

    expect(find.text('Neon'), findsOneWidget);
    expect(find.text('Open, save and set walls to teach your feed.'), findsNothing);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(find.text('Neon'), findsNothing);
    expect(find.text('Open, save and set walls to teach your feed.'), findsOneWidget);
    expect(find.text('Learning history cleared'), findsOneWidget);
    expect(store.read(), isEmpty);
  });

  testWidgets('learned terms include shares and folder saves, like the feed', (tester) async {
    await store.recordAll(<TasteSignal>[
      TasteSignal(action: TasteAction.share, at: DateTime.now(), terms: const <String>['ocean']),
      TasteSignal(action: TasteAction.folderAdd, at: DateTime.now(), terms: const <String>['forest']),
    ]);
    await pumpSheet(tester);

    expect(find.text('Ocean'), findsOneWidget);
    expect(find.text('Forest'), findsOneWidget);
  });

  testWidgets('a failed clear keeps the learned terms and says so', (tester) async {
    store = _FailingClearStore(SettingsLocalDataSource(InMemoryLocalStore()));
    await store.record(TasteSignal(action: TasteAction.set, at: DateTime.now(), terms: const <String>['neon']));
    await pumpSheet(tester);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Neon'), findsOneWidget);
    expect(find.text('Could not clear history. Try again.'), findsOneWidget);
    expect(find.text('Learning history cleared'), findsNothing);
  });
}
