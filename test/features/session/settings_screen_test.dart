import 'dart:async';
import 'dart:io';

import 'package:Prism/auth/badge_model.dart' as prism;
import 'package:Prism/auth/transaction_model.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/account/delete_account_service.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/cache_maintenance_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_card.dart';
import 'package:Prism/core/widgets/prism/prism_row.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/features/ads/data/ad_consent.dart';
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/views/export_favourites.dart';
import 'package:Prism/features/ios_shortcuts/data/ios_shortcuts_support.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/features/session/views/pages/settings_screen.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/main.dart' as app_main;
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:bloc_test/bloc_test.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../support/coins_test_backend.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/test_firebase_auth.dart';
import '../../support/wait_for_real_io.dart';
import '../creator_directory/creator_directory_test_support.dart';
import '../favourite_walls/support/fav_fixtures.dart';

class _MockCacheMaintenanceService extends Mock implements CacheMaintenanceService {}

class _MockSessionRepository extends Mock implements SessionRepository {}

class _MockDownloadedWallIndex extends Mock implements DownloadedWallIndex {}

class _FailingViewingPreferenceStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async {
    if (key == PersistenceKeys.settings(PersistenceKeys.viewedHistoryEnabled)) throw StateError('disk full');
    await super.set(key, value);
  }
}

class _FailingAiSettingStore extends InMemoryLocalStore {
  @override
  Future<void> set(String key, Object? value) async {
    if (key == PersistenceKeys.settings(AiContentFilter.settingKey)) throw StateError('disk full');
    await super.set(key, value);
  }
}

class _TrackingRecentlyViewedStore extends RecentlyViewedStore {
  _TrackingRecentlyViewedStore(super.settings);

  int listenersAdded = 0;
  int listenersRemoved = 0;

  @override
  void addListener(VoidCallback listener) {
    listenersAdded++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listenersRemoved++;
    super.removeListener(listener);
  }
}

class _RecordingUrlLauncher extends UrlLauncherPlatform {
  _RecordingUrlLauncher({required this.opens});

  final bool opens;
  final List<String> urls = <String>[];

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return opens;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockCategoryFeedBloc extends MockBloc<CategoryFeedEvent, CategoryFeedState> implements CategoryFeedBloc {}

class _MockFavouriteWallsBloc extends MockBloc<FavouriteWallsEvent, FavouriteWallsState>
    implements FavouriteWallsBloc {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final haptics = <Object?>[];
  final messages = <String>[];
  const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  const purchasesChannel = MethodChannel('purchases_flutter');

  late _MockSessionRepository sessionRepository;
  late Future<bool> Function() originalSignOut;
  late DeleteAccountService originalDeleteService;

  PrismUsersV2 testUser({bool loggedIn = true, bool premium = false}) => PrismUsersV2(
    username: 'tester',
    email: 'tester@example.com',
    id: 'user-1',
    createdAt: '',
    premium: premium,
    lastLoginAt: '',
    links: <String, String>{},
    followers: <String>[],
    following: <String>[],
    profilePhoto: '',
    bio: '',
    loggedIn: loggedIn,
    badges: <prism.Badge>[],
    subPrisms: <String>[],
    coins: 0,
    transactions: <PrismTransaction>[],
    name: 'Tester',
  );

  void signInAs({bool loggedIn = true, bool premium = false}) {
    when(() => sessionRepository.currentUser).thenReturn(testUser(loggedIn: loggedIn, premium: premium));
  }

  setUp(() async {
    await TestFirebaseAuth.instance.install('user-1');
    haptics.clear();
    messages.clear();
    PrismHaptics.enabled = true;
    AnalyticsRuntime.instance = FakeAppAnalytics();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') messages.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    await getIt.reset();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    getIt.registerSingleton<RecentlyViewedStore>(RecentlyViewedStore(getIt<SettingsLocalDataSource>()));
    final cacheMaintenance = _MockCacheMaintenanceService();
    when(cacheMaintenance.retainedAssetBytes).thenAnswer((_) async => 0);
    getIt.registerSingleton<CacheMaintenanceService>(cacheMaintenance);
    sessionRepository = _MockSessionRepository();
    when(() => sessionRepository.currentUser).thenReturn(testUser());
    getIt.registerSingleton<SessionRepository>(sessionRepository);
    registerCreatorDirectoryFakes(profileBloc: false);
    getIt.registerSingleton<FirestoreClient>(FakeFirestoreClient());
    originalSignOut = settingsSignOut;
    originalDeleteService = DeleteAccountService.instance;
  });

  tearDown(() async {
    settingsSignOut = originalSignOut;
    DeleteAccountService.instance = originalDeleteService;
    AdConsent.instance = AdConsent();
    LowDataMode.enabled.value = false;
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(toastChannel, null);
    messenger.setMockMethodCallHandler(purchasesChannel, null);
    PrismHaptics.enabled = true;
    debugDefaultTargetPlatformOverride = null;
    AnalyticsRuntime.reset();
    await getIt.reset();
  });

  Switch switchOf(WidgetTester tester, String label) => tester.widget<Switch>(
    find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(PrismRow)).first,
      matching: find.byType(Switch),
    ),
  );

  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('the AI switch goes back on and shows an error when the save fails', (tester) async {
    useTallSurface(tester);
    await getIt.unregister<SettingsLocalDataSource>();
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(_FailingAiSettingStore()));
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    expect(switchOf(tester, 'Show AI-generated wallpapers').value, isTrue);

    await tester.tap(find.text('Show AI-generated wallpapers'));
    await tester.pump();
    await tester.pump();

    expect(switchOf(tester, 'Show AI-generated wallpapers').value, isTrue);
    expect(messages, contains('Could not save feed settings. Try again.'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('haptics switch persists off and enabling it plays one selection', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    expect(haptics, isEmpty);
    await tester.tap(find.text('Haptic feedback'));
    await tester.pump();

    final settings = getIt<SettingsLocalDataSource>();
    expect(settings.get<bool>('hapticsEnabled', defaultValue: true), isFalse);
    expect(PrismHaptics.enabled, isFalse);
    expect(haptics, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    expect(switchOf(tester, 'Haptic feedback').value, isFalse);
    await tester.tap(find.text('Haptic feedback'));
    await tester.pump();
    expect(settings.get<bool>('hapticsEnabled', defaultValue: false), isTrue);
    expect(PrismHaptics.enabled, isTrue);
    expect(haptics, <String>['HapticFeedbackType.selectionClick']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a guest restore requires sign-in and cancellation leaves store access untouched', (tester) async {
    await getIt.unregister<SessionRepository>();
    final backend = CoinsTestBackend();
    await backend.install();
    app_state.prismUser = testUser(loggedIn: false)..id = '';
    app_state.prismUser.premium = true;
    var syncs = 0;
    backend.onCall = (_, _) {
      syncs++;
      throw StateError('A guest must not sync paid server access.');
    };
    final storeCalls = <String>[];
    messenger.setMockMethodCallHandler(purchasesChannel, (call) async {
      storeCalls.add(call.method);
      return null;
    });
    useTallSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.scrollUntilVisible(find.text('Restore purchases'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Restore purchases'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Restore purchases')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Continue with Google'), findsOneWidget);
    expect(storeCalls, isEmpty);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(messages, isEmpty);
    expect(app_state.prismUser.premium, isTrue);
    expect(storeCalls, isEmpty);
    expect(syncs, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('restore progress is silent and a failed restore plays only error', (tester) async {
    final pendingRestore = Completer<Object?>();
    messenger.setMockMethodCallHandler(purchasesChannel, (call) => pendingRestore.future);
    useTallSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.scrollUntilVisible(find.text('Restore purchases'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Restore purchases'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Restore purchases')));
    await tester.pump();

    expect(messages, <String>['Restoring purchases…']);
    expect(haptics, isEmpty);
    pendingRestore.completeError(PlatformException(code: 'restore_failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(messages.last, 'Could not restore purchases. Try again.');
    expect(haptics, <String>['HapticFeedbackType.errorNotification']);
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final disposed in <bool>[false, true]) {
    testWidgets('restore failure is silent after ${disposed ? 'leaving settings' : 'changing accounts'}', (
      tester,
    ) async {
      final pendingRestore = Completer<Object?>();
      unawaited(pendingRestore.future.catchError((Object _) => null));
      messenger.setMockMethodCallHandler(purchasesChannel, (call) => pendingRestore.future);
      useTallSurface(tester);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      );
      await tester.scrollUntilVisible(find.text('Restore purchases'), 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Restore purchases')));
      await tester.pump();
      if (disposed) {
        await tester.pumpWidget(const SizedBox());
      } else {
        when(() => sessionRepository.currentUser).thenReturn(testUser()..id = 'different-user');
      }
      pendingRestore.completeError(PlatformException(code: 'restore_failed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>['Restoring purchases…']);
      expect(haptics, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  for (final outcome in <String>['confirmed', 'after_sign_in', 'pending', 'empty']) {
    testWidgets('restore reports the $outcome store result', (tester) async {
      await getIt.unregister<SessionRepository>();
      final backend = CoinsTestBackend();
      await backend.install();
      app_state.prismUser.profilePhoto = '';
      if (outcome == 'after_sign_in') {
        final signedInUser = app_state.prismUser;
        app_state.prismUser = testUser(loggedIn: false)..id = '';
        final originalSignIn = signedInActionSignIn;
        addTearDown(() => signedInActionSignIn = originalSignIn);
        signedInActionSignIn = (_) async {
          app_state.prismUser = signedInUser;
          return true;
        };
      }
      final paid = outcome != 'empty';
      final entitlement = <String, Object?>{
        'identifier': 'prism_v3_pro_access',
        'isActive': true,
        'willRenew': true,
        'latestPurchaseDate': '2026-10-01T00:00:00Z',
        'originalPurchaseDate': '2026-10-01T00:00:00Z',
        'productIdentifier': 'prism_pro_yearly',
        'isSandbox': false,
        'expirationDate': '2027-10-01T00:00:00Z',
      };
      final customer = <String, Object?>{
        'entitlements': <String, Object?>{
          'all': <String, Object?>{if (paid) 'prism_v3_pro_access': entitlement},
          'active': <String, Object?>{if (paid) 'prism_v3_pro_access': entitlement},
        },
        'allPurchaseDates': <String, Object?>{},
        'activeSubscriptions': <String>[],
        'allPurchasedProductIdentifiers': <String>[],
        'nonSubscriptionTransactions': <Object?>[],
        'firstSeen': '',
        'originalAppUserId': backend.userId,
        'allExpirationDates': <String, Object?>{},
        'requestDate': '',
      };
      var restoreCalls = 0;
      messenger.setMockMethodCallHandler(purchasesChannel, (call) async {
        switch (call.method) {
          case 'logIn':
            return <String, Object?>{'customerInfo': customer, 'created': false};
          case 'restorePurchases':
            restoreCalls++;
            return customer;
          case 'getCustomerInfo':
            throw StateError('Restore must use the store result.');
          default:
            return null;
        }
      });
      messenger.setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
          StandardMessageCodec(),
        ),
        (_) async => <Object?>[
          if (outcome == 'pending')
            <String, Object?>{}
          else
            <String, Object?>{'premium': paid, 'subscriptionTier': paid ? 'pro' : 'free'},
        ],
      );
      useTallSurface(tester);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      );
      await tester.scrollUntilVisible(find.text('Restore purchases'), 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Restore purchases')));
      await waitForRealIo(tester, () => messages.length > 1, reason: '$outcome restore result');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));

      final expected = switch (outcome) {
        'confirmed' || 'after_sign_in' => 'Purchases restored.',
        'pending' => 'Purchases restored. Pro can take a minute to unlock.',
        _ => 'No purchases for this sign-in. If you bought Pro before, sign in with the account you used then.',
      };
      expect(restoreCalls, 1);
      expect(messages, <String>['Restoring purchases…', expected]);
      expect(haptics, <String>[
        if (outcome == 'empty') 'HapticFeedbackType.errorNotification' else 'HapticFeedbackType.successNotification',
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  for (final succeeds in <bool>[true, false]) {
    testWidgets('clear favourites reports the ${succeeds ? 'success' : 'failure'} outcome once', (tester) async {
      registerFallbackValue(const FavouriteWallsEvent.refreshRequested());
      final bloc = _MockFavouriteWallsBloc();
      final states = StreamController<FavouriteWallsState>.broadcast();
      addTearDown(states.close);
      final loaded = FavouriteWallsState.initial().copyWith(status: LoadStatus.success, userId: 'user-1');
      when(() => bloc.state).thenReturn(loaded);
      when(() => bloc.stream).thenAnswer((_) => states.stream);
      when(() => bloc.add(any(that: isA<FavouriteWallsEvent>()))).thenAnswer((invocation) {
        final event = invocation.positionalArguments.first as FavouriteWallsEvent;
        final outcome = loaded.copyWith(
          actionStatus: succeeds ? ActionStatus.success : ActionStatus.failure,
          completedOperationId: event.whenOrNull(clearRequested: (int operationId) => operationId) ?? 0,
        );
        when(() => bloc.state).thenReturn(outcome);
        states.add(outcome);
      });
      useTallSurface(tester);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,

          home: BlocProvider<FavouriteWallsBloc>.value(value: bloc, child: const SettingsScreen()),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Clear favourite wallpapers'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Clear favourite wallpapers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear favourite wallpapers'));
      await tester.pumpAndSettle();
      expect(find.text('Clear all favourites?'), findsOneWidget);
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.widgetWithText(PrismButton, 'Clear favourites'));
      await tester.pumpAndSettle();

      expect(messages, <String>[
        if (succeeds) 'Cleared all favourite wallpapers.' else "Couldn't clear favourite wallpapers. Try again.",
      ]);
      // The confirm button plays its own tap haptic. This test is about the outcome haptic.
      expect(haptics.where((h) => h != 'HapticFeedbackType.lightImpact'), <String>[
        if (succeeds) 'HapticFeedbackType.successNotification' else 'HapticFeedbackType.errorNotification',
      ]);
      await tester.pump(const Duration(seconds: 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('personalise section lists the Android rows and no dead download quality row', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );

    expect(find.text('Personalise'), findsOneWidget);
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('Auto-rotate wallpapers'), findsOneWidget);
    expect(find.text('Change automatically'), findsNothing);
    expect(find.text('Live wallpapers'), findsOneWidget);
    expect(find.text('Quick tiles'), findsOneWidget);
    expect(find.text('Wallpaper history'), findsOneWidget);
    expect(find.text('Default action for Set'), findsOneWidget);
    expect(find.text('ANDROID WIDGETS'), findsNothing);
    expect(find.text('Download Quality'), findsNothing);
    expect(find.text('Promotional Alerts'), findsNothing);
    expect(find.text('Notification preferences'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iOS 16 personalise section has only Change automatically, no Android rows', (tester) async {
    useTallSurface(tester);
    final Future<int?> Function() originalVersion = iosMajorVersion;
    iosMajorVersion = () async => 16;
    addTearDown(() => iosMajorVersion = originalVersion);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.pump();

    expect(find.text('Personalise'), findsOneWidget);
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('Change automatically'), findsOneWidget);
    expect(find.text('Auto-rotate wallpapers'), findsNothing);
    expect(find.text('Wallpaper history'), findsNothing);
    expect(find.text('Live wallpapers'), findsNothing);
    expect(find.text('Quick tiles'), findsNothing);
    expect(find.text('Default action for Set'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 15 hides Change automatically', (tester) async {
    useTallSurface(tester);
    final Future<int?> Function() originalVersion = iosMajorVersion;
    iosMajorVersion = () async => 15;
    addTearDown(() => iosMajorVersion = originalVersion);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.pump();

    expect(find.text('Personalise'), findsNothing);
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('Change automatically'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 17 shows the Widgets row that opens the widget guide', (tester) async {
    useTallSurface(tester);
    final Future<int?> Function() originalVersion = iosMajorVersion;
    iosMajorVersion = () async => 17;
    addTearDown(() => iosMajorVersion = originalVersion);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.pump();

    expect(find.text('Widgets'), findsOneWidget);
    await tester.tap(find.text('Widgets'));
    await tester.pumpAndSettle();
    expect(find.text('Add Prism widgets'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS hides Change automatically until the version resolves', (tester) async {
    useTallSurface(tester);
    final Completer<int?> version = Completer<int?>();
    final Future<int?> Function() originalVersion = iosMajorVersion;
    iosMajorVersion = () => version.future;
    addTearDown(() => iosMajorVersion = originalVersion);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    await tester.pump();
    expect(find.text('Change automatically'), findsNothing);

    version.complete(17);
    await tester.pump();
    await tester.pump();
    expect(find.text('Change automatically'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the default action for Set is saved from the sheet', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SettingsScreen(),
      ),
    );
    final settings = getIt<SettingsLocalDataSource>();
    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget, defaultValue: 'ask'), 'ask');
    expect(find.text('Ask every time'), findsOneWidget);

    await tester.tap(find.text('Default action for Set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lock screen'));
    await tester.pumpAndSettle();

    expect(settings.get<String>(PersistenceKeys.defaultApplyTarget, defaultValue: 'ask'), 'lock');
    expect(find.text('Lock screen'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('anime wallpapers map to 110 and any value from 110 reads as on', () {
    expect(categoriesForAnime(true), 110);
    expect(categoriesForAnime(false), 100);
    expect(animeEnabledFromCategories(100), isFalse);
    expect(animeEnabledFromCategories(110), isTrue);
    expect(animeEnabledFromCategories(111), isTrue);
  });

  testWidgets('the anime switch writes 110 and refreshes the category feed', (tester) async {
    useTallSurface(tester);
    final bloc = _MockCategoryFeedBloc();
    when(() => bloc.state).thenReturn(CategoryFeedState.initial());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: BlocProvider<CategoryFeedBloc>.value(value: bloc, child: const SettingsScreen()),
      ),
    );

    await tester.tap(find.text('Show anime wallpapers'));
    await tester.pump();

    expect(getIt<SettingsLocalDataSource>().get<int>('WHcategories', defaultValue: 100), 110);
    verify(() => bloc.add(const CategoryFeedEvent.refreshRequested())).called(1);
    expect(switchOf(tester, 'Show anime wallpapers').value, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the AI switch is on by default, stores false when turned off and shows its footnote', (tester) async {
    useTallSurface(tester);
    final bloc = _MockCategoryFeedBloc();
    when(() => bloc.state).thenReturn(CategoryFeedState.initial());
    final revision = personalizedFeedSettingsRevision.value;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<CategoryFeedBloc>.value(value: bloc, child: const SettingsScreen()),
      ),
    );

    expect(switchOf(tester, 'Show AI-generated wallpapers').value, isTrue);
    expect(
      find.text(
        'Hiding AI wallpapers never hides your own uploads or favourites.\n'
        'These choices are saved on this device only.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Show AI-generated wallpapers'));
    await tester.pump();

    expect(AiContentFilter.showsAi(getIt<SettingsLocalDataSource>()), isFalse);
    expect(personalizedFeedSettingsRevision.value, revision + 1);
    verify(() => bloc.add(const CategoryFeedEvent.refreshRequested())).called(1);
    expect(switchOf(tester, 'Show AI-generated wallpapers').value, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('storage sizes read in B, KB, MB and GB', () {
    final AppLocalizationsEn l10n = AppLocalizationsEn();
    expect(formatStorageBytes(l10n, 512), '512 B');
    expect(formatStorageBytes(l10n, 2048), '2 KB');
    expect(formatStorageBytes(l10n, 5 * 1024 * 1024 + 512 * 1024), '5.5 MB');
    expect(formatStorageBytes(l10n, 3 * 1024 * 1024 * 1024), '3.00 GB');
  });

  Future<void> pumpSettings(WidgetTester tester, {ThemeData? theme}) async {
    useTallSurface(tester);
    await tester.pumpWidget(
      app_main.RestartWidget(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openDeleteDialog(WidgetTester tester) async {
    await tester.ensureVisible(find.widgetWithText(PrismRow, 'Delete account'));
    await tester.tap(find.widgetWithText(PrismRow, 'Delete account'));
    // Glint loops, so pump a bounded time instead of settling.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('account deletion', () {
    testWidgets('a user without a loaded id has no Delete account row', (tester) async {
      when(() => sessionRepository.currentUser).thenReturn(testUser()..id = '');
      await pumpSettings(tester);
      expect(find.text('Delete account'), findsNothing);
    });

    for (final uid in <String?>[null, 'different-user']) {
      testWidgets('Firebase uid $uid cannot offer account deletion', (tester) async {
        TestFirebaseAuth.instance.uid = uid;
        await pumpSettings(tester);
        expect(find.text('Delete account'), findsNothing);
      });
    }

    testWidgets('the delete row follows Firebase auth changes while Settings stays open', (tester) async {
      TestFirebaseAuth.instance.uid = null;
      await pumpSettings(tester);
      expect(find.text('Delete account'), findsNothing);
      TestFirebaseAuth.instance.emit('user-1');
      await tester.pump();
      expect(find.text('Delete account'), findsOneWidget);
      TestFirebaseAuth.instance.emit(null);
      await tester.pump();
      expect(find.text('Delete account'), findsNothing);
    });

    testWidgets('sign-out during confirmation does not start deletion', (tester) async {
      final calls = <String>[];
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async => calls.add('reauth'),
        deleteOnServer: () async => calls.add('server'),
        signOut: () async => true,
        clearLocalData: (_) async {},
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);
      signInAs(loggedIn: false);
      TestFirebaseAuth.instance.uid = null;
      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, isEmpty);
      expect(messages, isEmpty);
      expect(find.text('Deleting your account'), findsNothing);
    });

    testWidgets('the dialog keeps the wallpaper promise and says a Google or Apple prompt follows', (tester) async {
      await pumpSettings(tester);
      await openDeleteDialog(tester);

      expect(find.textContaining('Your uploaded wallpapers will remain visible as "Deleted Account"'), findsOneWidget);
      expect(find.text(AppLocalizationsEn().accountDeleteAccountReauthNote), findsOneWidget);
      expect(find.text('You will confirm with Google or Apple next.'), findsOneWidget);
      expect(find.textContaining('setups'), findsNothing);
      expect(find.textContaining('This action cannot be undone.'), findsOneWidget);
    });

    testWidgets('an account with a password is not told that a Google or Apple prompt follows', (tester) async {
      await pumpSettings(tester);
      TestFirebaseAuth.instance.providerIds = <String>['google.com', 'password'];
      await openDeleteDialog(tester);

      expect(find.textContaining('This action cannot be undone.'), findsOneWidget);
      expect(find.textContaining('Google or Apple'), findsNothing);
    });

    testWidgets('closing the Google or Apple prompt is silent and keeps the account', (tester) async {
      final calls = <String>[];
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async => throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        deleteOnServer: () async => calls.add('server'),
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);

      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(calls, isEmpty);
      expect(messages, isEmpty);
      // The confirm button plays its own selection tap. A cancelled prompt adds no outcome haptic.
      expect(haptics.where((h) => h != 'HapticFeedbackType.selectionClick'), isEmpty);
      expect(find.text('Deleting your account'), findsNothing);
      expect(find.widgetWithText(PrismRow, 'Delete account'), findsOneWidget);
    });

    testWidgets('a real failure shows one error toast and closes the loader', (tester) async {
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async {},
        deleteOnServer: () async => throw StateError('server down'),
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);

      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(messages, <String>["Couldn't delete your account. Try again."]);
      expect(find.text('Deleting your account'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });

    Future<Completer<void>> startSlowDeletion(WidgetTester tester, {List<String>? calls}) async {
      final server = Completer<void>();
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async {},
        deleteOnServer: () {
          calls?.add('server');
          return server.future;
        },
        signOut: () async {
          signInAs(loggedIn: false);
          return true;
        },
        clearLocalData: (_) async {},
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      return server;
    }

    Future<void> leaveSheet(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(PrismButton, 'Keep using Prism'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> pushPage(WidgetTester tester) async {
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Another page')))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    for (final (String code, bool confirmed) in <(String, bool)>[
      ('unavailable', false),
      ('deadline-exceeded', false),
      ('unknown', false),
      ('internal', true),
      ('failed-precondition', true),
    ]) {
      testWidgets('a deletion that ends with $code ${confirmed ? 'failed' : 'could not be confirmed'}', (tester) async {
        final server = await startSlowDeletion(tester);

        server.completeError(FirebaseFunctionsException(code: code, message: code));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(messages, <String>[
          if (confirmed)
            "Couldn't delete your account. Try again."
          else
            "Couldn't confirm that your account was deleted. Check your connection and try again.",
        ]);
        expect(find.text('Deleting your account'), findsNothing);
      });
    }

    testWidgets('a lost connection during the Google or Apple check is a failure, not an unknown result', (
      tester,
    ) async {
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async => throw FirebaseAuthException(code: 'network-request-failed'),
        deleteOnServer: () async => fail('the server must not be called'),
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>["Couldn't delete your account. Try again."]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the progress sheet says how long it takes and can be left after 20 seconds', (tester) async {
      final server = await startSlowDeletion(tester);

      expect(find.text('This can take a few minutes. Keep Prism open until it finishes.'), findsOneWidget);
      expect(find.text('Keep using Prism'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Deleting your account'), findsOneWidget);

      await leaveSheet(tester);

      expect(find.text('Deleting your account'), findsNothing);
      expect(messages, isEmpty);
      server.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a deletion that fails after the sheet was left says so and closes no other page', (tester) async {
      final server = await startSlowDeletion(tester);
      await leaveSheet(tester);
      await pushPage(tester);

      server.completeError(StateError('server down'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>["Couldn't delete your account. Try again."]);
      expect(find.text('Another page'), findsOneWidget);
    });

    testWidgets('a deletion that finishes after the sheet was left says so and restarts the app', (tester) async {
      final server = await startSlowDeletion(tester);
      await leaveSheet(tester);

      server.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>['Your account was deleted.']);
      expect(find.text('Sign in to Prism'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the deleted message waits for the restarted app and shows as an in-app toast', (tester) async {
      final original = toasts.overlayResolver;
      addTearDown(() => toasts.overlayResolver = original);
      final server = await startSlowDeletion(tester);
      await leaveSheet(tester);
      var routerReady = false;
      toasts.overlayResolver = () => routerReady ? tester.state<OverlayState>(find.byType(Overlay).first) : null;

      server.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(messages, isEmpty);
      routerReady = true;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Your account was deleted.'), findsOneWidget);
      expect(messages, isEmpty);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a deletion that finishes after another account signed in says so and keeps the page', (tester) async {
      final server = await startSlowDeletion(tester);
      await leaveSheet(tester);
      await pushPage(tester);
      when(() => sessionRepository.currentUser).thenReturn(testUser()..id = 'user-2');
      TestFirebaseAuth.instance.uid = 'user-2';

      server.complete();
      await tester.idle();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>['Your account was deleted.']);
      expect(find.text('Another page'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a page on top of the progress sheet stays when the deletion fails', (tester) async {
      final server = await startSlowDeletion(tester);
      await pushPage(tester);

      server.completeError(StateError('server down'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Another page'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Deleting your account'), findsNothing);
      expect(find.text('Appearance'), findsOneWidget);
    });

    testWidgets('a Google or Apple prompt closed after the sheet was left reports that nothing was deleted', (
      tester,
    ) async {
      final prompt = Completer<void>();
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () => prompt.future,
        deleteOnServer: () async {},
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await leaveSheet(tester);

      prompt.completeError(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(messages, <String>["Couldn't delete your account. Try again."]);
    });

    testWidgets('a session that changes during the prompt reports that nothing was deleted', (tester) async {
      final calls = <String>[];
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async => TestFirebaseAuth.instance.uid = null,
        deleteOnServer: () async => calls.add('server'),
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));

      expect(calls, isEmpty);
      expect(messages, <String>["Couldn't delete your account. Try again."]);
      expect(find.text('Deleting your account'), findsNothing);
    });

    testWidgets('Delete account during a deletion says it is running and starts no second one', (tester) async {
      final calls = <String>[];
      final server = await startSlowDeletion(tester, calls: calls);
      await leaveSheet(tester);

      await tester.tap(find.widgetWithText(PrismRow, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(messages, <String>['Your account is still being deleted. Keep Prism open.']);
      expect(find.text('Delete your account?'), findsNothing);
      expect(calls, <String>['server']);
      server.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('after success the loader closes first and the app restarts', (tester) async {
      final cleared = <String>[];
      var signedOut = false;
      final server = Completer<void>();
      DeleteAccountService.instance = DeleteAccountService(
        reauthenticate: () async {},
        deleteOnServer: () => server.future,
        signOut: () async => signedOut = true,
        clearLocalData: (userId) async => cleared.add(userId),
      );
      await pumpSettings(tester);
      await openDeleteDialog(tester);

      await tester.tap(find.widgetWithText(PrismButton, 'Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Deleting your account'), findsOneWidget);

      server.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Deleting your account'), findsNothing);
      expect(signedOut, isTrue);
      expect(cleared, <String>['user-1']);
      expect(messages, isEmpty);
    });
  });

  group('log out', () {
    testWidgets('the dialog says what is cleared and what stays', (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsOneWidget);
      expect(
        find.text(
          'Signing out clears history and learned taste on this device. Favourites, coins and profile stay with your account.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('You can sign in again'), findsNothing);
    });

    testWidgets('a failed sign out shows the same error toast as the drawer', (tester) async {
      settingsSignOut = () async => false;
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Log out'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(messages, <String>[AppLocalizationsEn().accountLogoutFailed]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('an exception while signing out shows the error toast too', (tester) async {
      settingsSignOut = () async => throw StateError('no network');
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Log out'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(messages, <String>[AppLocalizationsEn().accountLogoutFailed]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a good sign out shows no success toast and leaves the screen to the restart', (tester) async {
      var signOuts = 0;
      settingsSignOut = () async {
        signOuts += 1;
        return true;
      };
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Log out'));
      await tester.pumpAndSettle();

      expect(signOuts, 1);
      expect(messages, isEmpty);
    });

    testWidgets('Cancel does nothing', (tester) async {
      var signOuts = 0;
      settingsSignOut = () async {
        signOuts += 1;
        return true;
      };
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsNothing);
      expect(signOuts, 0);
      expect(messages, isEmpty);
    });
  });

  group('guest', () {
    for (final platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('Manage subscription opens the ${platform.name} store and reports launch failure', (tester) async {
        signInAs(premium: true);
        final launcher = _RecordingUrlLauncher(opens: false);
        final previous = UrlLauncherPlatform.instance;
        UrlLauncherPlatform.instance = launcher;
        addTearDown(() => UrlLauncherPlatform.instance = previous);
        await pumpSettings(tester);
        await tester.tap(find.text('Manage subscription'));
        await tester.pumpAndSettle();
        expect(launcher.urls, <String>[
          if (platform == TargetPlatform.iOS)
            'https://apps.apple.com/account/subscriptions'
          else
            'https://play.google.com/store/account/subscriptions?package=com.hash.prism',
        ]);
        expect(messages, <String>[AppLocalizationsEn().accountCouldNotOpenStore]);
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(platform));
    }

    testWidgets('the sign in row names what an account keeps, and Restore purchases stays visible', (tester) async {
      signInAs(loggedIn: false);
      await pumpSettings(tester);

      expect(find.text('Sign in to keep your favourites, coins and profile'), findsOneWidget);
      expect(find.textContaining('sync data across devices'), findsNothing);
      expect(find.text('Restore purchases'), findsOneWidget);
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Log out'), findsNothing);
    });

    testWidgets('Restore purchases does not sit in the account card', (tester) async {
      await pumpSettings(tester);

      final account = find.ancestor(of: find.text('Log out'), matching: find.byType(PrismGroup));
      expect(find.descendant(of: account, matching: find.text('Restore purchases')), findsNothing);
      expect(find.text('Restore purchases'), findsOneWidget);
    });

    testWidgets('a premium user sees Manage subscription next to Restore purchases', (tester) async {
      signInAs(premium: true);
      await pumpSettings(tester);

      expect(find.text('Manage subscription'), findsOneWidget);
      expect(find.text('Buy premium'), findsNothing);
      expect(find.text('Restore purchases'), findsOneWidget);
    });
  });

  group('codes', () {
    const androidFootnote = 'Prism codes give coins or Pro days. Play codes give Pro.';
    const iosFootnote = 'Prism codes give coins. App Store codes give Pro.';

    for (final platform in <TargetPlatform>[TargetPlatform.android, TargetPlatform.iOS]) {
      for (final loggedIn in <bool>[true, false]) {
        testWidgets('the Codes group on ${platform.name} ${loggedIn ? 'for a signed-in user' : 'for a guest'}', (
          tester,
        ) async {
          signInAs(loggedIn: loggedIn);
          await pumpSettings(tester);
          final bool ios = platform == TargetPlatform.iOS;

          await tester.scrollUntilVisible(find.text('Codes'), 300, scrollable: find.byType(Scrollable).first);
          await tester.ensureVisible(find.text('Codes'));

          expect(find.text('Redeem a Prism code'), findsOneWidget);
          expect(find.text(ios ? androidFootnote : iosFootnote), findsNothing);
          expect(find.text(ios ? iosFootnote : androidFootnote), findsOneWidget);
          if (ios) {
            expect(find.text('Redeem an App Store code'), findsOneWidget);
            expect(find.text('Redeem a Play code'), findsNothing);
          } else {
            expect(find.text('Redeem a Play code'), findsOneWidget);
            expect(find.text('Redeem an App Store code'), findsNothing);
          }
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  });

  group('privacy and data', () {
    for (final switched in <bool>[false, true]) {
      testWidgets('a failed export ${switched ? 'is silent after the account changed' : 'says so'}', (tester) async {
        const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
        final path = Completer<String>();
        messenger.setMockMethodCallHandler(pathChannel, (call) => path.future);
        addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (builderContext) {
                context = builderContext;
                return const SizedBox.expand();
              },
            ),
          ),
        );

        final Future<void> export = exportFavourites(context, [prismFav('a')]);
        if (switched) when(() => sessionRepository.currentUser).thenReturn(testUser()..id = 'user-2');
        path.completeError(PlatformException(code: 'disk-full'));
        await tester.pump();
        await export;

        expect(messages, <String>[if (!switched) "Couldn't export favourites. Try again."]);
        await tester.pump(const Duration(seconds: 1));
      });
    }

    for (final (empty, guest) in <(bool, bool)>[(false, false), (true, false), (false, true)]) {
      testWidgets('Export favourites ${empty ? 'says when there are none' : 'shares the file from Settings'}'
          '${guest ? ' for a guest without a sign-in' : ''}', (tester) async {
        final String userId = guest ? '' : 'user-1';
        when(() => sessionRepository.currentUser).thenReturn(testUser(loggedIn: !guest)..id = userId);
        const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
        const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
        final dir = Directory.systemTemp.createTempSync('settings_export_test');
        final shared = <MethodCall>[];
        messenger.setMockMethodCallHandler(shareChannel, (call) async {
          shared.add(call);
          return 'shared';
        });
        messenger.setMockMethodCallHandler(pathChannel, (call) async => dir.path);
        addTearDown(() {
          messenger.setMockMethodCallHandler(shareChannel, null);
          messenger.setMockMethodCallHandler(pathChannel, null);
          dir.deleteSync(recursive: true);
        });
        final bloc = _MockFavouriteWallsBloc();
        when(() => bloc.state).thenReturn(
          FavouriteWallsState.initial().copyWith(
            status: LoadStatus.success,
            userId: userId,
            items: empty ? const [] : [prismFav('a'), pexelsFav('b')],
          ),
        );
        useTallSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BlocProvider<FavouriteWallsBloc>.value(value: bloc, child: const SettingsScreen()),
          ),
        );
        await tester.pump();

        await tester.ensureVisible(find.text('Export favourites'));
        if (empty) {
          await tester.tap(find.text('Export favourites'));
          await tester.pump();
          await tester.pump();
          expect(messages, <String>['No favourites to export yet.']);
          expect(shared, isEmpty);
          await tester.pump(const Duration(seconds: 1));
          return;
        }
        await tester.tap(find.text('Export favourites'));
        for (var i = 0; i < 100 && shared.isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        expect(find.text('Continue with Google'), findsNothing);
        expect(
          ((shared.single.arguments as Map)['paths'] as List).single,
          allOf(startsWith(dir.path), endsWith('.json')),
        );
        expect(messages, isEmpty);
        await tester.pump();
      });
    }

    group('an export while favourites load', () {
      late StreamController<FavouriteWallsState> states;
      final loading = FavouriteWallsState.initial().copyWith(status: LoadStatus.loading, userId: 'user-1');

      Future<void> pumpAndExport(WidgetTester tester, {int taps = 1}) async {
        states = StreamController<FavouriteWallsState>.broadcast();
        addTearDown(states.close);
        final bloc = _MockFavouriteWallsBloc();
        whenListen(bloc, states.stream, initialState: loading);
        useTallSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BlocProvider<FavouriteWallsBloc>.value(value: bloc, child: const SettingsScreen()),
          ),
        );
        await tester.pump();
        await tester.ensureVisible(find.text('Export favourites'));
        for (var i = 0; i < taps; i++) {
          await tester.tap(find.text('Export favourites'));
        }
        await tester.pump();
      }

      testWidgets('waits for the list and reports a failed load once after a double tap', (tester) async {
        await pumpAndExport(tester, taps: 2);
        expect(messages, isEmpty);

        states.add(loading.copyWith(status: LoadStatus.failure));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(messages, <String>["Couldn't export favourites. Try again."]);
      });

      testWidgets('stops without a sign-in prompt when the user signs out', (tester) async {
        await pumpAndExport(tester);

        when(() => sessionRepository.currentUser).thenReturn(testUser(loggedIn: false)..id = '');
        states.add(loading.copyWith(status: LoadStatus.success, items: [prismFav('a')]));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(messages, isEmpty);
        expect(find.text('Continue with Google'), findsNothing);
      });
    });

    testWidgets('lists the policy, terms, learned taste and delete account', (tester) async {
      await pumpSettings(tester);

      expect(find.text('Privacy and data'), findsOneWidget);
      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Terms of use'), findsOneWidget);
      expect(find.text('Clear learned taste'), findsOneWidget);
      expect(find.widgetWithText(PrismRow, 'Delete account'), findsOneWidget);
    });

    testWidgets('a guest has no Delete account row', (tester) async {
      signInAs(loggedIn: false);
      await pumpSettings(tester);

      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Delete account'), findsNothing);
    });

    testWidgets('Ad privacy choices is hidden when consent options are not required', (tester) async {
      AdConsent.instance = AdConsent(privacyOptionsRequired: () async => false);
      await pumpSettings(tester);
      await tester.pump();

      expect(find.text('Ad privacy choices'), findsNothing);
    });

    testWidgets('Android shows Ad privacy choices when consent options are required', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AdConsent.instance = AdConsent(privacyOptionsRequired: () async => true);

      await pumpSettings(tester);
      await tester.pump();

      expect(find.text('Ad privacy choices'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS shows Ad privacy choices when Settings opens after an ATT answer', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final consent = AdConsent(privacyOptionsRequired: () async => true, requestTracking: () async => false);
      AdConsent.instance = consent;

      expect(await consent.requestTracking(), isTrue);
      await pumpSettings(tester);
      await tester.pump();

      expect(find.text('Ad privacy choices'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Ad privacy choices shows when required and opens the privacy options form', (tester) async {
      var shown = 0;
      AdConsent.instance = AdConsent(privacyOptionsRequired: () async => true, showPrivacyOptions: () async => shown++);
      await pumpSettings(tester);
      await tester.pump();

      expect(find.text('Ad privacy choices'), findsOneWidget);
      await tester.tap(find.text('Ad privacy choices'));
      await tester.pump();

      expect(shown, 1);
    });

    testWidgets('Privacy policy and Terms open in the browser', (tester) async {
      final launcher = _RecordingUrlLauncher(opens: true);
      final previous = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      await pumpSettings(tester);

      await tester.tap(find.text('Privacy policy'));
      await tester.pump();
      await tester.tap(find.text('Terms of use'));
      await tester.pump();

      expect(launcher.urls, <String>['https://prismwalls.com/privacy', 'https://prismwalls.com/terms']);
      expect(messages, isEmpty);
    });

    testWidgets('a link that cannot open shows one error toast', (tester) async {
      final previous = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = _RecordingUrlLauncher(opens: false);
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      await pumpSettings(tester);

      await tester.tap(find.text('Privacy policy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(messages, <String>["Couldn't open the link. Try again."]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Clear learned taste says so when nothing was learned', (tester) async {
      getIt.registerSingleton<TasteSignalStore>(TasteSignalStore(getIt<SettingsLocalDataSource>()));
      await pumpSettings(tester);

      await tester.tap(find.text('Clear learned taste'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PrismSheetBody), findsNothing);
      expect(messages, <String>['Prism has not learned anything yet.']);
      await tester.pump(const Duration(seconds: 1));
    });

    Future<TasteSignalStore> storeWithSignals() async {
      final store = TasteSignalStore(getIt<SettingsLocalDataSource>());
      await store.recordAll(<TasteSignal>[
        TasteSignal(action: TasteAction.open, at: DateTime.utc(2026), terms: const <String>['forest']),
        TasteSignal(action: TasteAction.favourite, at: DateTime.utc(2026, 1, 2), terms: const <String>['sea']),
      ]);
      getIt.registerSingleton<TasteSignalStore>(store);
      return store;
    }

    testWidgets('Clear learned taste asks first, with the count, and Cancel keeps it', (tester) async {
      final store = await storeWithSignals();
      await pumpSettings(tester);

      await tester.tap(find.text('Clear learned taste'));
      await tester.pumpAndSettle();

      expect(find.text('Clear learned taste?'), findsOneWidget);
      expect(find.textContaining('the 2 things'), findsOneWidget);
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(store.read(), hasLength(2));
      expect(messages, isEmpty);
    });

    testWidgets('confirming clears the taste and refreshes the home feed', (tester) async {
      final store = await storeWithSignals();
      final revision = personalizedFeedSettingsRevision.value;
      await pumpSettings(tester);

      await tester.tap(find.text('Clear learned taste'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PrismButton, 'Clear'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(store.read(), isEmpty);
      expect(personalizedFeedSettingsRevision.value, revision + 1);
      expect(messages, <String>['Learned taste cleared.']);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('help', () {
    testWidgets('Report a problem replaces Restart App', (tester) async {
      await pumpSettings(tester);

      expect(find.text('Help'), findsOneWidget);
      expect(find.text('Report a problem'), findsOneWidget);
      expect(find.text('Restart App'), findsNothing);
      expect(find.text('Restart app'), findsNothing);
    });

    testWidgets('Report a problem opens the report form', (tester) async {
      messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/package_info'), (call) async {
        return <String, Object?>{
          'appName': 'Prism',
          'packageName': 'com.hash.prism',
          'version': '3.4.0',
          'buildNumber': '340',
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/package_info'), null),
      );
      await pumpSettings(tester);

      await tester.tap(find.text('Report a problem'));
      await tester.pump();
      await waitForRealIo(
        tester,
        () => find.text('Crash/freeze').evaluate().isNotEmpty,
        reason: 'report problem sheet finishes building in isolate',
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Tell us what went wrong. Prism never adds your email address or sign-in tokens. Check any screenshot before you send it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Crash/freeze'), findsOneWidget);
      expect(find.text('Send report'), findsOneWidget);
    });
  });

  group('storage', () {
    for (final outcome in <String>['success', 'empty', 'failure', 'exception']) {
      testWidgets('deleting downloads reports $outcome and clears the index only after native success', (tester) async {
        const channel = BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.Prism.PrismMediaHostApi.clearDownloads',
          PrismMediaHostApi.pigeonChannelCodec,
        );
        final index = _MockDownloadedWallIndex();
        when(index.clear).thenAnswer((_) async {});
        getIt.registerSingleton<DownloadedWallIndex>(index);
        var calls = 0;
        messenger.setMockDecodedMessageHandler<Object?>(channel, (_) async {
          calls++;
          if (outcome == 'exception') return <Object?>['native-error', 'unavailable', null];
          return <Object?>[
            OperationResult(success: outcome == 'success', errorCode: outcome == 'empty' ? 'NO_DOWNLOADS' : null),
          ];
        });
        addTearDown(() => messenger.setMockDecodedMessageHandler<Object?>(channel, null));
        await pumpSettings(tester);
        await tester.tap(find.text('Clear all downloads'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PrismButton, 'Delete all'));
        await tester.pumpAndSettle();

        expect(calls, 1);
        if (outcome == 'success') {
          verify(index.clear).called(1);
          expect(messages, <String>['Deleted all downloads.']);
        } else {
          verifyNever(index.clear);
          expect(messages, <String>[
            if (outcome == 'empty') 'You have no downloads to remove.' else "Couldn't delete downloads. Try again.",
          ]);
        }
        await tester.pump(const Duration(seconds: 1));
      });
    }

    Future<void> openSavedOfflineDialog(WidgetTester tester) async {
      final Finder savedOffline = find.text('Saved offline');
      await tester.scrollUntilVisible(savedOffline, 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(savedOffline);
      await tester.tap(savedOffline);
      await tester.pumpAndSettle();
    }

    testWidgets('Data saver is off by default and saves the choice', (tester) async {
      await pumpSettings(tester);

      expect(switchOf(tester, 'Data saver').value, isFalse);
      expect(find.textContaining('carousels do not autoplay'), findsOneWidget);

      await tester.tap(find.text('Data saver'));
      await tester.pump();

      expect(LowDataMode.enabled.value, isTrue);
      expect(getIt<SettingsLocalDataSource>().get<bool>(LowDataMode.settingsKey, defaultValue: false), isTrue);
      expect(switchOf(tester, 'Data saver').value, isTrue);
    });

    testWidgets('a failed viewing-history preference write leaves the switch on and shows an error', (tester) async {
      await getIt.unregister<RecentlyViewedStore>();
      final viewed = RecentlyViewedStore(SettingsLocalDataSource(_FailingViewingPreferenceStore()));
      getIt.registerSingleton<RecentlyViewedStore>(viewed);
      useTallSurface(tester);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      );
      await tester.tap(find.text('Save viewing history'));
      await tester.pump();
      expect(switchOf(tester, 'Save viewing history').value, isTrue);
      expect(viewed.enabled, isTrue);
      expect(messages, contains('Something went wrong. Try again.'));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Save viewing history is on by default, and turning it off clears the recent list', (tester) async {
      await getIt<RecentlyViewedStore>().record(
        HistoryWall.tryCreate(
          id: 'v1',
          source: WallpaperSource.prism,
          thumbnailUrl: 'https://example.com/v1-thumb.jpg',
          action: HistoryAction.view,
          at: DateTime(2026, 10, 28, 9),
        )!,
      );
      await pumpSettings(tester);

      expect(switchOf(tester, 'Save viewing history').value, isTrue);
      await tester.tap(find.text('Save viewing history'));
      await tester.pump();

      expect(getIt<RecentlyViewedStore>().enabled, isFalse);
      expect(getIt<RecentlyViewedStore>().items(), isEmpty);
      expect(switchOf(tester, 'Save viewing history').value, isFalse);

      await tester.tap(find.text('Save viewing history'));
      await tester.pump();

      expect(getIt<RecentlyViewedStore>().enabled, isTrue);
      expect(switchOf(tester, 'Save viewing history').value, isTrue);
    });

    testWidgets('Save viewing history follows a change made elsewhere, such as Turn on in History', (tester) async {
      await pumpSettings(tester);
      expect(switchOf(tester, 'Save viewing history').value, isTrue);

      await getIt<RecentlyViewedStore>().setEnabled(false);
      await tester.pump();
      expect(switchOf(tester, 'Save viewing history').value, isFalse);

      await getIt<RecentlyViewedStore>().setEnabled(true);
      await tester.pump();
      expect(switchOf(tester, 'Save viewing history').value, isTrue);
    });

    testWidgets('Save viewing history listener is removed when Settings is disposed', (tester) async {
      final _TrackingRecentlyViewedStore store = _TrackingRecentlyViewedStore(getIt<SettingsLocalDataSource>());
      await getIt.unregister<RecentlyViewedStore>();
      getIt.registerSingleton<RecentlyViewedStore>(store);
      await pumpSettings(tester);

      expect(store.listenersAdded, 1);
      await store.setEnabled(false);
      await tester.pump();
      expect(switchOf(tester, 'Save viewing history').value, isFalse);

      await tester.pumpWidget(const SizedBox());

      expect(store.listenersRemoved, 1);
      await store.setEnabled(true);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cache size counts tinted wallpapers', (tester) async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const downloadsChannel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.Prism.PrismMediaHostApi.listDownloads',
        PrismMediaHostApi.pigeonChannelCodec,
      );
      final cacheScanned = Completer<void>();
      messenger.setMockDecodedMessageHandler<Object?>(downloadsChannel, (_) async {
        if (!cacheScanned.isCompleted) cacheScanned.complete();
        return <Object?>[DownloadItemsResult(success: true, items: <String>[])];
      });
      final temp = Directory.systemTemp.createTempSync('prism_settings_temp');
      File('${temp.path}/prism_tint/1_0.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List<int>.filled(2048, 7));
      messenger.setMockMethodCallHandler(pathChannel, (_) async => temp.path);
      addTearDown(() {
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockDecodedMessageHandler<Object?>(downloadsChannel, null);
        temp.deleteSync(recursive: true);
      });

      await pumpSettings(tester);
      await waitForRealIo(
        tester,
        () => find.text('2 KB of cached images').evaluate().isNotEmpty,
        reason: 'settings cache size scan',
      );
      await tester.pump();

      expect(find.text('2 KB of cached images'), findsOneWidget);
    });

    testWidgets('Clear cache asks first, with the size, and Cancel keeps the cache', (tester) async {
      final cache = getIt<CacheMaintenanceService>();
      when(cache.clearTransientCache).thenAnswer((_) async => true);
      await pumpSettings(tester);

      await tester.tap(find.text('Clear cache'));
      await tester.pumpAndSettle();
      expect(find.text('Clear cache?'), findsOneWidget);
      expect(find.textContaining('They load again when you need them.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      verifyNever(cache.clearTransientCache);
    });

    for (final bool cleared in <bool>[true, false]) {
      testWidgets('confirming Clear cache clears it and tracks ${cleared ? 'success' : 'failure'}', (tester) async {
        final analytics = FakeAppAnalytics();
        AnalyticsRuntime.instance = analytics;
        final cache = getIt<CacheMaintenanceService>();
        when(cache.clearTransientCache).thenAnswer((_) async => cleared);
        await pumpSettings(tester);

        await tester.tap(find.text('Clear cache'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PrismButton, 'Clear cache'));
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
          await tester.pump(const Duration(milliseconds: 100));
        }

        verify(cache.clearTransientCache).called(1);
        expect(messages, <String>['Cache cleared.']);
        expect(
          analytics.events.map((e) => e.toWireParameters()).where((p) => p['action'] == 'clear_cache').single['result'],
          cleared ? 'success' : 'failure',
        );
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('Clear all downloads asks first and says it cannot be undone', (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('Clear all downloads'));
      await tester.pumpAndSettle();

      expect(find.text('Delete all downloads?'), findsOneWidget);
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(messages, isEmpty);
    });

    testWidgets('Saved offline shows retained size and limit, and cancel preserves retained originals', (tester) async {
      final cache = getIt<CacheMaintenanceService>();
      final Completer<void> retainedReadStarted = Completer<void>();
      final Completer<int> retainedBytes = Completer<int>();
      when(cache.retainedAssetBytes).thenAnswer((_) {
        if (!retainedReadStarted.isCompleted) retainedReadStarted.complete();
        return retainedBytes.future;
      });
      await pumpSettings(tester);

      await waitForRealIo(tester, () => retainedReadStarted.isCompleted, reason: 'retained offline storage size');
      retainedBytes.complete(12 * 1024 * 1024);
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Saved offline'), 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('Saved offline'));
      await waitForRealIo(
        tester,
        () => find.text('12.0 MB used · 512 MiB limit').evaluate().isNotEmpty,
        reason: 'the retained offline storage label',
      );
      expect(find.text('12.0 MB used · 512 MiB limit'), findsOneWidget);

      await openSavedOfflineDialog(tester);
      expect(find.text('Remove saved offline wallpapers?'), findsOneWidget);
      expect(find.textContaining('Downloads, drafts and catalog data stay untouched.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      verifyNever(() => cache.clearRetainedAssets());
    });

    testWidgets('confirming Saved offline removes retained assets and refreshes its size', (tester) async {
      final cache = getIt<CacheMaintenanceService>();
      var retainedBytes = 2048;
      when(cache.retainedAssetBytes).thenAnswer((_) async => retainedBytes);
      when(() => cache.clearRetainedAssets()).thenAnswer((_) {
        retainedBytes = 0;
        return Future<void>.value();
      });
      await pumpSettings(tester);
      await waitForRealIo(
        tester,
        () => find.text('2 KB used · 512 MiB limit').evaluate().isNotEmpty,
        reason: 'initial saved offline storage label',
      );

      await openSavedOfflineDialog(tester);
      await tester.tap(find.text('Remove saved offline'));
      await tester.pumpAndSettle();

      verify(() => cache.clearRetainedAssets()).called(1);
      expect(find.text('0 B used · 512 MiB limit'), findsOneWidget);
      expect(messages, <String>['Saved offline wallpapers removed.']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('failed Saved offline removal shows an error and keeps the known size', (tester) async {
      final cache = getIt<CacheMaintenanceService>();
      when(cache.retainedAssetBytes).thenAnswer((_) async => 2048);
      when(() => cache.clearRetainedAssets()).thenThrow(StateError('disk unavailable'));
      await pumpSettings(tester);
      await waitForRealIo(
        tester,
        () => find.text('2 KB used · 512 MiB limit').evaluate().isNotEmpty,
        reason: 'initial saved offline storage label',
      );

      await openSavedOfflineDialog(tester);
      await tester.tap(find.text('Remove saved offline'));
      await tester.pumpAndSettle();

      expect(find.text('2 KB used · 512 MiB limit'), findsOneWidget);
      expect(messages, <String>["Couldn't remove saved offline wallpapers. Try again."]);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Clear all downloads copy distinguishes Downloads from saved offline originals', (tester) async {
      await pumpSettings(tester);

      expect(find.textContaining('saved offline copies stay'), findsOneWidget);
      await tester.tap(find.text('Clear all downloads'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Saved offline copies are not affected.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });

  group('copy and theme', () {
    testWidgets('rows use sentence case and say wallpaper, not wall', (tester) async {
      await pumpSettings(tester);

      for (final label in <String>[
        'Haptic feedback',
        'Show anime wallpapers',
        'Clear cache',
        'Clear all downloads',
        'Review status',
        'Share your profile',
        'Clear favourite wallpapers',
        'Buy premium',
        'Restore purchases',
        'Log out',
        'Delete account',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      for (final old in <String>['Clear Cache', 'Clear all Downloads', 'Delete Account', 'Logout', 'Review Status']) {
        expect(find.text(old), findsNothing, reason: old);
      }
      // The AI row subtitle is the one fixed copy that says "walls".
      expect(find.textContaining('walls'), findsOneWidget);
      expect(find.text('Turn off to see only human-made walls'), findsOneWidget);
    });
  });

  testWidgets('a content filter switch refreshes the home feed settings', (tester) async {
    final bloc = _MockCategoryFeedBloc();
    when(() => bloc.state).thenReturn(CategoryFeedState.initial());
    final revision = personalizedFeedSettingsRevision.value;
    useTallSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: BlocProvider<CategoryFeedBloc>.value(value: bloc, child: const SettingsScreen()),
      ),
    );

    await tester.tap(find.text('Show anime wallpapers'));
    await tester.pump();

    expect(personalizedFeedSettingsRevision.value, revision + 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  group('grouped layout', () {
    testWidgets('a signed-in user sees the account card and the grouped settings', (tester) async {
      await pumpSettings(tester);

      expect(find.text('Tester'), findsOneWidget);
      expect(find.text('tester@example.com'), findsOneWidget);
      for (final String header in <String>[
        'Account',
        'Appearance',
        'Content',
        'Notifications',
        'Storage',
        'Purchases',
        'Privacy and data',
        'Help',
      ]) {
        expect(find.text(header), findsOneWidget, reason: header);
      }
      expect(find.text('APPEARANCE'), findsNothing);
      expect(find.text('Review status'), findsOneWidget);
      expect(find.text('Clear favourite wallpapers'), findsOneWidget);
      expect(find.text('Restore purchases'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);
    });

    testWidgets('Log out and Delete account end the Account group near the top', (tester) async {
      await pumpSettings(tester);

      final Finder account = find.ancestor(of: find.text('Review status'), matching: find.byType(PrismGroup));
      expect(find.descendant(of: account, matching: find.text('Log out')), findsOneWidget);
      expect(find.descendant(of: account, matching: find.text('Delete account')), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Delete account')).dy,
        lessThan(tester.getTopLeft(find.text('Appearance')).dy),
      );
    });

    testWidgets('a guest sees a sign-in card and no account actions', (tester) async {
      signInAs(loggedIn: false);
      await pumpSettings(tester);

      expect(find.text('Sign in to Prism'), findsOneWidget);
      expect(find.text('Log out'), findsNothing);
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Buy premium'), findsOneWidget);
      expect(find.text('Themes'), findsOneWidget);
    });

    testWidgets('a Pro user sees the Pro tag and no Buy premium row', (tester) async {
      signInAs(premium: true);
      await pumpSettings(tester);

      expect(find.text('Pro'), findsOneWidget);
      expect(find.text('Buy premium'), findsNothing);
    });

    testWidgets('log out asks first', (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsNothing);
    });

    testWidgets('account deletion copy describes wallpapers only', (tester) async {
      await pumpSettings(tester);
      await openDeleteDialog(tester);

      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.textContaining('Your uploaded wallpapers will remain visible'), findsOneWidget);
      expect(find.textContaining('setups'), findsNothing);
    });
  });
}
