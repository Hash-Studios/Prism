import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

class _FailingWriteStore extends InMemoryLocalStore {
  bool failWrite = false;

  /// Only writes to this setting fail.
  String? failKey;

  @override
  Future<void> set(String key, Object? value) async {
    if (failWrite || (failKey != null && key == PersistenceKeys.settings(failKey!))) throw StateError('disk full');
    await super.set(key, value);
  }
}

void main() {
  late _FailingWriteStore store;
  late SettingsLocalDataSource settings;
  late List<String> shown;
  late PaywallResultValue result;

  setUp(() {
    FirstWallpaperPaywall.resetSession();
    StartupModalSlot.reset();
    store = _FailingWriteStore();
    settings = SettingsLocalDataSource(store);
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    app_state.prismUser = profileUser();
    shown = <String>[];
    result = PaywallResultValue.cancelled;
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      shown.add(source);
      return result;
    };
  });

  tearDown(() async {
    FirstWallpaperPaywall.presentOverride = null;
    StartupModalSlot.reset();
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    await getIt.reset();
  });

  Future<bool> maybeShow(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    return FirstWallpaperPaywall.maybeShow(tester.element(find.byType(SizedBox)), source: 'test');
  }

  testWidgets('shows once after onboarding, and never to someone who did not go through it', (tester) async {
    expect(await maybeShow(tester), isFalse);
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isTrue);
    expect(await maybeShow(tester), isFalse);
    expect(shown, <String>['test']);
  });

  testWidgets('stays due when the plans did not load', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    for (result in <PaywallResultValue>[
      PaywallResultValue.noOffering,
      PaywallResultValue.rcError,
      PaywallResultValue.notPresented,
    ]) {
      expect(await maybeShow(tester), isFalse);
    }
    result = PaywallResultValue.purchased;
    expect(await maybeShow(tester), isTrue);
    expect(shown, hasLength(4));
  });

  testWidgets('Pro members and guests do not see it, and a guest still gets it after sign-in', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser = profileUser(id: '', loggedIn: false);
    expect(await maybeShow(tester), isFalse);
    app_state.prismUser = profileUser();
    expect(await maybeShow(tester), isTrue);

    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser = profileUser()..premium = true;
    expect(await maybeShow(tester), isFalse);
    app_state.prismUser = profileUser();
    expect(await maybeShow(tester), isFalse);
  });

  testWidgets('signing out takes it back', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    await resetOnboardingLocalState(settings);
    expect(await maybeShow(tester), isFalse);
  });

  testWidgets('overlapping calls only open one paywall and hold the startup modal slot while running', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    final Completer<PaywallResultValue> gate = Completer<PaywallResultValue>();
    FirstWallpaperPaywall.presentOverride = (_, source) {
      shown.add(source);
      return gate.future;
    };
    await tester.pumpWidget(const SizedBox());
    final BuildContext context = tester.element(find.byType(SizedBox));

    final Future<bool> first = FirstWallpaperPaywall.maybeShow(context, source: 'first');
    final Future<bool> second = FirstWallpaperPaywall.maybeShow(context, source: 'second');
    expect(await second, isFalse);
    expect(shown, <String>['first']);
    expect(StartupModalSlot.tryClaim(), isFalse, reason: 'rating or notification prompts must wait');

    gate.complete(PaywallResultValue.cancelled);
    expect(await first, isTrue);
    expect(StartupModalSlot.tryClaim(), isTrue, reason: 'later actions can claim the slot after the paywall closes');
  });

  testWidgets('does not open while another sheet holds the startup modal slot', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    final Completer<void> dailySheet = Completer<void>();
    final Future<void> held = StartupModalSlot.holdWhile(() => dailySheet.future);
    expect(await maybeShow(tester), isFalse);
    expect(shown, isEmpty);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);

    dailySheet.complete();
    await held;
    expect(await maybeShow(tester), isTrue);
    expect(shown, <String>['test']);
  });

  testWidgets('does not open when the caller route is no longer on top', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
    late BuildContext homeContext;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: Builder(
          builder: (BuildContext context) {
            homeContext = context;
            return const SizedBox();
          },
        ),
      ),
    );
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('other')));
    await tester.pumpAndSettle();

    expect(await FirstWallpaperPaywall.maybeShow(homeContext, source: 'test'), isFalse);
    expect(shown, isEmpty);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);
  });

  testWidgets('does not open when the caller page is hidden', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    await tester.pumpWidget(const TickerMode(enabled: false, child: SizedBox()));

    expect(await FirstWallpaperPaywall.maybeShow(tester.element(find.byType(SizedBox)), source: 'test'), isFalse);
    expect(shown, isEmpty);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);
  });

  testWidgets('still reports shown if clearing the flag fails after the paywall opened', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      shown.add(source);
      store.failWrite = true;
      return PaywallResultValue.cancelled;
    };

    expect(await maybeShow(tester), isTrue);
    expect(shown, <String>['test']);
  });

  testWidgets('never opens again after it was on screen, also when the purchase could not be confirmed', (
    tester,
  ) async {
    for (result in <PaywallResultValue>[
      PaywallResultValue.error,
      PaywallResultValue.guestSignInRequired,
      PaywallResultValue.paymentPending,
      PaywallResultValue.unknown,
    ]) {
      shown.clear();
      app_state.prismUser = profileUser(id: 'user-${result.name}');
      await FirstWallpaperPaywall.arm(settings);
      expect(await maybeShow(tester), isTrue, reason: result.name);
      expect(await maybeShow(tester), isFalse, reason: result.name);
      expect(shown, hasLength(1), reason: result.name);
    }
  });

  testWidgets('does not open again for the same account after another onboarding', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isTrue);

    // Signs out, starts the app again, signs in and goes through onboarding again.
    await resetOnboardingLocalState(settings);
    FirstWallpaperPaywall.resetSession();
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isFalse);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: true), isFalse);

    // A new account on the same phone still gets it once.
    app_state.prismUser = profileUser(id: 'new-account');
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isTrue);
    expect(await maybeShow(tester), isFalse);
    expect(shown, hasLength(2));
  });

  testWidgets('does not open twice in a session when the phone cannot store that it showed', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    store.failWrite = true;
    expect(await maybeShow(tester), isTrue);
    expect(await maybeShow(tester), isFalse);
    expect(shown, hasLength(1));

    // The next try stores it, without opening the paywall.
    store.failWrite = false;
    expect(await maybeShow(tester), isFalse);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: true), isFalse);

    // Another account that is still owed the paywall gets it.
    app_state.prismUser = profileUser(id: 'someone-else');
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isTrue);
  });

  testWidgets('one stored write is enough to keep it closed after the app starts again', (tester) async {
    for (final String failKey in <String>[FirstWallpaperPaywall.dueKey, FirstWallpaperPaywall.seenKey]) {
      shown.clear();
      app_state.prismUser = profileUser(id: 'user-$failKey');
      await FirstWallpaperPaywall.arm(settings);
      store.failKey = failKey;
      expect(await maybeShow(tester), isTrue, reason: failKey);

      store.failKey = null;
      FirstWallpaperPaywall.resetSession();
      expect(await maybeShow(tester), isFalse, reason: failKey);
      expect(shown, hasLength(1), reason: failKey);
    }
  });

  testWidgets('the next wallpaper stores who saw it when only that write failed', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    store.failKey = FirstWallpaperPaywall.seenKey;
    expect(await maybeShow(tester), isTrue);
    store.failKey = null;
    expect(await maybeShow(tester), isFalse);

    // The app starts again and the person goes through onboarding again.
    FirstWallpaperPaywall.resetSession();
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isFalse);
    expect(shown, hasLength(1));
  });

  testWidgets('remembers every account that saw it in this session while the phone could not store that', (
    tester,
  ) async {
    app_state.prismUser = profileUser(id: 'user-a');
    await FirstWallpaperPaywall.arm(settings);
    store.failWrite = true;
    expect(await maybeShow(tester), isTrue);

    store.failWrite = false;
    app_state.prismUser = profileUser(id: 'user-b');
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isTrue);

    app_state.prismUser = profileUser(id: 'user-a');
    await FirstWallpaperPaywall.arm(settings);
    expect(await maybeShow(tester), isFalse);
    expect(shown, hasLength(2));
  });

  testWidgets('a Pro member who never saw it is not remembered as someone who did', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    app_state.prismUser = profileUser()..premium = true;
    store.failWrite = true;
    expect(await maybeShow(tester), isFalse);

    store.failWrite = false;
    app_state.prismUser = profileUser();
    expect(await maybeShow(tester), isTrue);
    expect(shown, hasLength(1));
  });

  testWidgets('an account change that stops the load does not count as shown', (tester) async {
    for (final PaywallResultValue stopped in <PaywallResultValue>[
      PaywallResultValue.error,
      PaywallResultValue.guestSignInRequired,
    ]) {
      app_state.prismUser = profileUser(id: 'user-a');
      await FirstWallpaperPaywall.arm(settings);
      FirstWallpaperPaywall.presentOverride = (_, source) async {
        app_state.prismUser = profileUser(id: 'user-b');
        return stopped;
      };
      expect(await maybeShow(tester), isFalse, reason: stopped.name);
      expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue, reason: stopped.name);
    }
  });

  testWidgets('clears due if the same user becomes Pro during load, and never clears another account', (tester) async {
    await FirstWallpaperPaywall.arm(settings);
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      app_state.prismUser = profileUser()..premium = true;
      return PaywallResultValue.notPresented;
    };
    expect(await maybeShow(tester), isFalse);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isFalse);

    app_state.prismUser = profileUser(id: 'user-a');
    await FirstWallpaperPaywall.arm(settings);
    FirstWallpaperPaywall.presentOverride = (_, source) async {
      app_state.prismUser = profileUser(id: 'user-b');
      return PaywallResultValue.cancelled;
    };
    expect(await maybeShow(tester), isTrue);
    expect(settings.get<bool>(FirstWallpaperPaywall.dueKey, defaultValue: false), isTrue);
  });
}
