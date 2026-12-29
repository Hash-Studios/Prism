// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:Prism/auth/google_auth.dart';
import 'package:Prism/core/account/delete_account_service.dart';
import 'package:Prism/core/account/reauth_cancelled.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_store.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/applied_wallpaper.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../support/fake_firestore_client.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';
import '../../support/test_firebase_auth.dart';

class _MockGuestFavouritesStore extends Mock implements GuestFavouritesStore {}

class _MockFeedCache extends Mock implements FeedCacheLocalDataSource {}

class _SessionStore extends InMemoryLocalStore {
  Future<void> Function()? onDelete;

  @override
  Future<void> delete(String key) async {
    await super.delete(key);
    await onDelete?.call();
  }
}

class _ProviderInfo extends Fake implements UserInfo {
  _ProviderInfo(this.providerId);

  @override
  final String providerId;
}

class _CancelledGoogle extends GoogleSignInPlatform {
  int prompts = 0;

  @override
  Future<void> init(InitParameters params) async {}
  @override
  bool supportsAuthenticate() => true;
  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) {
    prompts++;
    return Future<AuthenticationResults>.error(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User extends Fake implements User {
  _User(this.providerIds);

  final List<String> providerIds;

  @override
  List<UserInfo> get providerData => <UserInfo>[for (final String id in providerIds) _ProviderInfo(id)];
}

void main() {
  late List<String> calls;

  DeleteAccountService build({Future<void> Function()? reauthenticate, Future<void> Function()? deleteOnServer}) {
    return DeleteAccountService(
      reauthenticate: reauthenticate ?? () async => calls.add('reauth'),
      deleteOnServer: deleteOnServer ?? () async => calls.add('server'),
      signOut: () async {
        calls.add('signOut');
        return true;
      },
      clearLocalData: (String userId) async => calls.add('clear:$userId'),
    );
  }

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await TestFirebaseAuth.instance.install('user-1');
    calls = <String>[];
    app_state.prismUser = profileUser(id: 'user-1');
  });

  for (final state in <String>['empty', 'signed out', 'auth missing', 'wrong uid']) {
    test('does not start deletion when $state', () async {
      if (state == 'empty') app_state.prismUser.id = '';
      if (state == 'signed out') app_state.prismUser.loggedIn = false;
      if (state == 'auth missing') TestFirebaseAuth.instance.uid = null;
      if (state == 'wrong uid') TestFirebaseAuth.instance.uid = 'other';

      await build().deleteAccount();

      expect(calls, isEmpty);
    });
  }

  test('does not delete a different account after reauthentication', () async {
    await build(
      reauthenticate: () async {
        TestFirebaseAuth.instance.uid = 'other';
      },
    ).deleteAccount();

    expect(calls, isEmpty);
  });

  test('re-authenticates, deletes on the server, signs out, then clears this device', () async {
    await build().deleteAccount();

    expect(calls, <String>['reauth', 'server', 'signOut', 'clear:user-1']);
  });

  test('a cancelled re-authentication stops before the server and leaves local data alone', () async {
    final service = build(
      reauthenticate: () async => throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
    );

    await expectLater(service.deleteAccount(), throwsA(isA<GoogleSignInException>()));

    expect(calls, isEmpty);
  });

  test('a server failure keeps the local data', () async {
    final service = build(deleteOnServer: () async => throw StateError('server down'));

    await expectLater(service.deleteAccount(), throwsStateError);

    expect(calls, <String>['reauth']);
  });

  test('another account that signed in during the deletion stays signed in', () async {
    await build(
      deleteOnServer: () async {
        calls.add('server');
        TestFirebaseAuth.instance.uid = 'user-2';
        app_state.prismUser = profileUser(id: 'user-2');
      },
    ).deleteAccount(expectedUserId: 'user-1');

    expect(calls, <String>['reauth', 'server', 'clear:user-1']);
  });

  test('a user who logged out during the deletion is not signed out a second time', () async {
    await build(
      deleteOnServer: () async {
        calls.add('server');
        TestFirebaseAuth.instance.uid = null;
        app_state.prismUser = profileUser(id: '', loggedIn: false);
      },
    ).deleteAccount(expectedUserId: 'user-1');

    expect(calls, <String>['reauth', 'server', 'clear:user-1']);
  });

  test('a cleanup that fails on this device still counts as a deleted account', () async {
    final service = DeleteAccountService(
      reauthenticate: () async {},
      deleteOnServer: () async {},
      signOut: () async => throw StateError('sign-out failed'),
      clearLocalData: (String userId) async => calls.add('clear:$userId'),
    );

    expect(await service.deleteAccount(), isTrue);
    expect(calls, <String>['clear:user-1']);
  });

  for (final loggedOut in <bool>[true, false]) {
    test(
      'the onboarding state is ${loggedOut ? 'kept for a guest who logged out' : 'reset'} after a deletion',
      () async {
        final settings = SettingsLocalDataSource(InMemoryLocalStore());
        await settings.set(OnboardingV2Keys.onboardedNew, true);
        getIt
          ..registerSingleton<SettingsLocalDataSource>(settings)
          ..registerSingleton<SessionLocalDataSource>(SessionLocalDataSource(InMemoryLocalStore()));
        addTearDown(getIt.reset);
        final service = DeleteAccountService(
          reauthenticate: () async {},
          deleteOnServer: () async {
            if (loggedOut) app_state.prismUser = profileUser(id: '', loggedIn: false);
          },
          signOut: () async {
            app_state.prismUser = profileUser(id: '', loggedIn: false);
            return true;
          },
        );

        expect(await service.deleteAccount(), isTrue);
        expect(settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false), loggedOut);
      },
    );
  }

  group('a session that changes during the cleanup', () {
    late _SessionStore sessionStore;
    late SettingsLocalDataSource settings;
    late SessionLocalDataSource session;
    late RecentlyViewedStore recentlyViewed;
    late WallpaperHistoryStore history;
    late SyncedHistoryStore syncedHistory;
    late _MockGuestFavouritesStore guestFavourites;
    late _MockFeedCache feedCache;

    HistoryWall wall(String id) => HistoryWall.tryCreate(
      id: id,
      source: WallpaperSource.wallhaven,
      thumbnailUrl: 'https://th.wallhaven.cc/small/ab/$id.jpg',
      action: HistoryAction.set,
      at: DateTime.utc(2026, 12, 25),
    )!;

    Future<void> recordHistory(String id) async {
      await recentlyViewed.record(wall(id));
      await syncedHistory.record(wall(id));
      await history.record(
        AppliedWallpaper(
          id: id,
          source: 'prism',
          thumbnailUrl: 't',
          fullUrl: 'f',
          target: 'home',
          appliedAt: DateTime.utc(2026, 12, 25),
        ),
      );
    }

    Future<void> signInOther() async {
      TestFirebaseAuth.instance.uid = 'user-2';
      app_state.prismUser = profileUser(id: 'user-2');
      await session.writeCurrentUser(app_state.prismUser);
      await settings.set(OnboardingV2Keys.onboardedNew, true);
      await recordHistory('new-wall');
    }

    void expectOtherSessionKept() {
      expect(session.readCurrentUser().id, 'user-2');
      expect(settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false), isTrue);
      expect(recentlyViewed.items().map((HistoryWall item) => item.id), contains('new-wall'));
      expect(syncedHistory.items().map((HistoryWall item) => item.id), contains('new-wall'));
      expect(history.items().map((AppliedWallpaper item) => item.id), contains('new-wall'));
    }

    DeleteAccountService service({Future<void> Function()? afterSignOut}) => DeleteAccountService(
      reauthenticate: () async {},
      deleteOnServer: () async {},
      signOut: () async {
        TestFirebaseAuth.instance.uid = null;
        app_state.prismUser = profileUser(id: '', loggedIn: false);
        await afterSignOut?.call();
        return true;
      },
    );

    setUp(() async {
      final Directory directory = await Directory.systemTemp.createTemp('prism-delete-account-test-');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(pathChannel, (_) async => directory.path);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      sessionStore = _SessionStore();
      settings = SettingsLocalDataSource(InMemoryLocalStore());
      session = SessionLocalDataSource(sessionStore);
      recentlyViewed = RecentlyViewedStore(settings);
      history = WallpaperHistoryStore(settings);
      syncedHistory = SyncedHistoryStore(settings, FakeFirestoreClient(), ownerId: () => '');
      guestFavourites = _MockGuestFavouritesStore();
      feedCache = _MockFeedCache();
      when(guestFavourites.clear).thenAnswer((_) async {});
      when(feedCache.clearAllFeedCaches).thenAnswer((_) async {});
      getIt
        ..registerSingleton<SettingsLocalDataSource>(settings)
        ..registerSingleton<SessionLocalDataSource>(session)
        ..registerSingleton<RecentlyViewedStore>(recentlyViewed)
        ..registerSingleton<WallpaperHistoryStore>(history)
        ..registerSingleton<SyncedHistoryStore>(syncedHistory)
        ..registerSingleton<GuestFavouritesStore>(guestFavourites)
        ..registerSingleton<FeedCacheLocalDataSource>(feedCache);
      await session.writeCurrentUser(app_state.prismUser);
      await settings.set(OnboardingV2Keys.onboardedNew, true);
      await recordHistory('old-wall');
      addTearDown(() async {
        messenger.setMockMethodCallHandler(pathChannel, null);
        await getIt.reset();
        await directory.delete(recursive: true);
      });
    });

    test('a normal deletion clears the history, the guest favourites, the session and the onboarding', () async {
      expect(await service().deleteAccount(), isTrue);

      verify(guestFavourites.clear).called(1);
      expect(recentlyViewed.items(), isEmpty);
      expect(syncedHistory.items(), isEmpty);
      expect(history.items(), isEmpty);
      expect(session.readCurrentUser().id, isEmpty);
      expect(settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: true), isFalse);
    });

    for (final bool throws in <bool>[false, true]) {
      test('history saved during a sign-out that ${throws ? 'throws' : 'returns false'} is cleared too', () async {
        final service = DeleteAccountService(
          reauthenticate: () async {},
          deleteOnServer: () async {},
          signOut: () async {
            await recordHistory('late-wall');
            if (throws) throw StateError('sign-out failed');
            return false;
          },
        );

        expect(await service.deleteAccount(), isTrue);

        expect(recentlyViewed.items(), isEmpty);
        expect(syncedHistory.items(), isEmpty);
        expect(history.items(), isEmpty);
        expect(session.readCurrentUser().id, isEmpty);
      });
    }

    test('an account that signs in while the guest favourites are cleared keeps its data', () async {
      when(guestFavourites.clear).thenAnswer((_) => signInOther());

      expect(await service().deleteAccount(), isTrue);

      expectOtherSessionKept();
    });

    test('an account that signs in while the feed cache is cleared keeps its data', () async {
      when(feedCache.clearAllFeedCaches).thenAnswer((_) => signInOther());

      expect(await service().deleteAccount(), isTrue);

      expectOtherSessionKept();
    });

    test('an account that signs in while the old session is dropped keeps its onboarding', () async {
      sessionStore.onDelete = () async {
        TestFirebaseAuth.instance.uid = 'user-2';
        app_state.prismUser = profileUser(id: 'user-2');
      };

      expect(await service().deleteAccount(), isTrue);

      expect(settings.get<bool>(OnboardingV2Keys.onboardedNew, defaultValue: false), isTrue);
    });

    test('a guest who saves something right after the sign-out keeps it', () async {
      final events = <String>[];
      when(guestFavourites.clear).thenAnswer((_) async => events.add('clear guest favourites'));

      final bool deleted = await service(
        afterSignOut: () async {
          events.add('guest saves');
          await recordHistory('guest-wall');
        },
      ).deleteAccount();

      expect(deleted, isTrue);
      expect(events, <String>['clear guest favourites', 'guest saves']);
      expect(recentlyViewed.items().map((HistoryWall item) => item.id), <String>['guest-wall']);
      expect(syncedHistory.items().map((HistoryWall item) => item.id), <String>['guest-wall']);
      expect(history.items().map((AppliedWallpaper item) => item.id), <String>['guest-wall']);
    });
  });

  test('a second deletion does not start while the first one runs, and a retry after a failure does', () async {
    final Completer<void> server = Completer<void>();
    final service = build(
      deleteOnServer: () {
        calls.add('server');
        return server.future;
      },
    );
    final Future<void> first = expectLater(service.deleteAccount(), throwsStateError);

    expect(await service.deleteAccount(), isFalse);
    expect(calls, <String>['reauth', 'server']);

    server.completeError(StateError('server down'));
    await first;
    await expectLater(service.deleteAccount(), throwsStateError);
    expect(calls, <String>['reauth', 'server', 'reauth', 'server']);
  });

  test('the server call may run as long as a batch delete needs', () {
    expect(DeleteAccountService.serverTimeout, const Duration(seconds: 300));
  });

  group('isReauthCancelled', () {
    test('is true for a closed Google or Apple prompt', () {
      expect(isReauthCancelled(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled)), isTrue);
      expect(
        isReauthCancelled(
          const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.canceled, message: ''),
        ),
        isTrue,
      );
    });

    test('is false for real failures', () {
      expect(isReauthCancelled(const GoogleSignInException(code: GoogleSignInExceptionCode.unknownError)), isFalse);
      expect(
        isReauthCancelled(
          const SignInWithAppleAuthorizationException(code: AuthorizationErrorCode.failed, message: ''),
        ),
        isFalse,
      );
      expect(isReauthCancelled(StateError('no token')), isFalse);
    });
  });

  test('reads the sign-in providers only after Firebase startup restores the user', () async {
    final Completer<bool> ready = Completer<bool>();
    User? restored;
    final Future<Set<String>> providers = DeleteAccountService.signedInProviderIds(
      firebaseReady: () => ready.future,
      currentUser: () => restored,
    );

    restored = _User(<String>['apple.com']);
    ready.complete(true);

    expect(await providers, <String>{'apple.com'});
  });

  test('the reviewer account is deleted without a Google prompt', () async {
    // No Google or Apple plugin is set up here, so a prompt would throw.
    TestFirebaseAuth.instance.providerIds = <String>['google.com', 'password'];
    final service = DeleteAccountService(
      deleteOnServer: () async => calls.add('server'),
      signOut: () async => true,
      clearLocalData: (_) async {},
    );

    expect(await service.deleteAccount(), isTrue);
    expect(calls, <String>['server']);
  });

  test('a Google account still confirms with Google before the deletion', () async {
    TestFirebaseAuth.instance.providerIds = <String>['google.com'];
    final GoogleSignInPlatform original = GoogleSignInPlatform.instance;
    final google = _CancelledGoogle();
    GoogleSignInPlatform.instance = google;
    addTearDown(() => GoogleSignInPlatform.instance = original);
    final service = DeleteAccountService(deleteOnServer: () async => calls.add('server'), signOut: () async => true);

    await expectLater(service.deleteAccount(), throwsA(isA<GoogleSignInException>()));
    expect(google.prompts, 1);
    expect(calls, isEmpty);
  });

  test('a Firebase startup that never finishes stops before any reauthentication', () async {
    await expectLater(
      DeleteAccountService.signedInProviderIds(firebaseReady: () async => false, currentUser: () => null),
      throwsA(isA<FirebaseUnavailableException>()),
    );
  });
}
