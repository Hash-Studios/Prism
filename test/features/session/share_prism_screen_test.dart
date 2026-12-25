import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/deep_link_dispatcher.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/glint/cover_mosaic.dart';
import 'package:Prism/core/widgets/glint/glint.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/features/session/views/pages/share_prism_screen.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

class _EmptyRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => const <AutoRoute>[];
}

class _RecordingDispatcher extends DeepLinkDispatcher {
  _RecordingDispatcher(StackRouter router) : super(router: router, whenReady: () async => true);

  final List<Uri> opened = <Uri>[];

  @override
  Future<DeepLinkDispatchResult> openUri(Uri uri, {required DeepLinkSourceValue source}) async {
    opened.add(uri);
    return DeepLinkDispatchResult.navigated;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  final List<String> toasts = <String>[];
  late FakeAppAnalytics analytics;
  late Future<bool> Function(BuildContext) originalSignIn;
  late int signInPrompts;

  setUp(() {
    originalSignIn = signedInActionSignIn;
    signInPrompts = 0;
    signedInActionSignIn = (_) async {
      signInPrompts++;
      return false;
    };
    analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    toasts.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (
      call,
    ) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map<Object?, Object?>)['msg']! as String);
      return true;
    });
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  tearDown(() {
    signedInActionSignIn = originalSignIn;
    app_state.prismUser = app_constants.createGuestPrismUser();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    SharePrismScreen.createLinkForTesting = null;
    AnalyticsRuntime.reset();
  });

  Future<void> pumpPage(WidgetTester tester, {StackRouter? router}) async {
    // A phone screen: the cover mosaic header puts the action below the default 800x600 test view's fold.
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: router == null
            ? SharePrismScreen()
            : StackRouterScope(controller: router, stateHash: 0, child: SharePrismScreen()),
      ),
    );
    // Glint loops, so pump a bounded time instead of settling.
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('says what both sides get and offers to share', (tester) async {
    await pumpPage(tester);

    expect(find.text('Invite friends'), findsOneWidget);
    expect(find.text('Give 100, get 100'), findsOneWidget);
    expect(find.text('Your friend gets 100 coins when they join. You get 100 too.'), findsOneWidget);
    expect(find.text('Counts for friends who are new to Prism. Up to 3 a day and 20 in total.'), findsOneWidget);
    expect(find.text('Share invite'), findsOneWidget);
    // A short page: the action follows the link card instead of a pinned bottom bar.
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar, isNull);
    expect(tester.getSize(find.text('Give 100, get 100')).width, lessThanOrEqualTo(300));
  });

  testWidgets('the header is a wallpaper cover mosaic with a happy Glint on its corner', (tester) async {
    await pumpPage(tester);
    expect(tester.widget<CoverMosaic>(find.byType(CoverMosaic)).seed, 'Invite friends');
    final Glint glint = tester.widget<Glint>(
      find.descendant(of: find.byType(CoverMosaic), matching: find.byType(Glint)),
    );
    expect(glint.mood, GlintMood.happy);
    expect(glint.size, 56);
    expect(
      tester.getBottomLeft(find.byType(CoverMosaic)).dy,
      lessThan(tester.getTopLeft(find.text('Give 100, get 100')).dy),
    );
    expect(find.text('Share invite').hitTestable(), findsOneWidget, reason: 'the action stays above the fold');
  });

  testWidgets('without an account the link card says to sign in and sharing prompts for sign-in', (tester) async {
    await pumpPage(tester);

    expect(find.text('Sign in to get your invite link.'), findsOneWidget);
    expect(find.byTooltip('Copy link'), findsNothing);

    await tester.tap(find.text('Share invite'));
    await tester.pump();

    expect(signInPrompts, 1);
    expect(analytics.events.map((e) => e.eventName), contains('invite_share_tapped'));
    await tester.pump(const Duration(seconds: 2));
  });

  void signIn() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'uid1'
      ..loggedIn = true;
  }

  testWidgets('shows a loading state while the link is made, then offers Share invite', (tester) async {
    signIn();
    final link = Completer<String>();
    SharePrismScreen.createLinkForTesting = (_) => link.future;

    await pumpPage(tester);
    expect(tester.widget<PrismButton>(find.byType(PrismButton).first).loading, isTrue);

    link.complete('https://prismwalls.com/s/abc');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Share invite'), findsOneWidget);
    expect(tester.widget<PrismButton>(find.byType(PrismButton).first).loading, isFalse);
    expect(find.text('https://prismwalls.com/s/abc'), findsOneWidget);
    expect(find.byTooltip('Copy link'), findsOneWidget);
  });

  testWidgets('a failed link shows a retry, never a sign in message, and recovers', (tester) async {
    signIn();
    var calls = 0;
    SharePrismScreen.createLinkForTesting = (_) async {
      calls++;
      if (calls == 1) throw StateError('offline');
      return 'https://prismwalls.com/s/abc';
    };

    await pumpPage(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Could not create your invite link.'), findsOneWidget);
    expect(find.byTooltip('Try again'), findsOneWidget);
    expect(find.textContaining('Sign in'), findsNothing);
    expect(toasts.where((m) => m.contains('Sign in')), isEmpty);

    final List<Object?> played = <Object?>[];
    const MethodChannel haptics = MethodChannel('prism/haptics');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(haptics, (call) async {
      played.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(haptics, null));
    PrismHaptics.enabled = true;

    await tester.tap(find.byTooltip('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('https://prismwalls.com/s/abc'), findsOneWidget);
    expect(calls, 2);
    // PrismIconButton plays nothing itself, so the retry plays exactly one tap.
    expect(played, <Object?>['tap']);
  });

  testWidgets('a signed out user is asked to sign in and no link is requested', (tester) async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    var called = false;
    SharePrismScreen.createLinkForTesting = (_) async {
      called = true;
      return 'x';
    };

    await pumpPage(tester);
    await tester.tap(find.text('Share invite'));
    await tester.pump();

    expect(called, isFalse);
    expect(signInPrompts, 1);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('copying a retained invite after sign-out prompts without touching the clipboard', (tester) async {
    signIn();
    SharePrismScreen.createLinkForTesting = (_) async => 'https://prismwalls.com/s/abc';
    var copies = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copies++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpPage(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Copy link'), findsOneWidget);
    app_state.prismUser = app_constants.createGuestPrismUser();
    await tester.tap(find.byTooltip('Copy link'));
    await tester.pump();
    expect(signInPrompts, 1);
    expect(copies, 0);
  });

  testWidgets('I have an invite reads the clipboard only after the tap and opens a Prism link', (tester) async {
    signIn();
    SharePrismScreen.createLinkForTesting = (_) async => 'https://prismwalls.com/s/abc';
    String copied = 'just some text';
    int reads = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      reads++;
      return <String, Object?>{'text': copied};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final _EmptyRouter router = _EmptyRouter();
    addTearDown(router.dispose);
    final _RecordingDispatcher dispatcher = _RecordingDispatcher(router);
    addTearDown(dispatcher.dispose);

    await pumpPage(tester, router: router);
    await tester.pump(const Duration(milliseconds: 400));
    expect(reads, 0);

    await tester.tap(find.text('I have an invite'));
    await tester.pump();
    expect(toasts, <String>['Copy the invite link first, then tap here again.']);
    expect(dispatcher.opened, isEmpty);

    copied = 'Ana invited you to Prism https://prismwalls.com/refer/ana1';
    await tester.tap(find.text('I have an invite'));
    await tester.pump();
    expect(dispatcher.opened, <Uri>[Uri.parse('https://prismwalls.com/refer/ana1')]);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('I have an invite shows the copy hint when reading the clipboard fails', (tester) async {
    signIn();
    SharePrismScreen.createLinkForTesting = (_) async => 'https://prismwalls.com/s/abc';
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') throw PlatformException(code: 'unavailable');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final _EmptyRouter router = _EmptyRouter();
    addTearDown(router.dispose);
    final _RecordingDispatcher dispatcher = _RecordingDispatcher(router);
    addTearDown(dispatcher.dispose);

    await pumpPage(tester, router: router);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('I have an invite'));
    await tester.pump();
    expect(toasts, <String>['Copy the invite link first, then tap here again.']);
    expect(dispatcher.opened, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('copying the link reports the same source for the tap and the result', (tester) async {
    signIn();
    SharePrismScreen.createLinkForTesting = (_) async => 'https://prismwalls.com/s/abc';
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpPage(tester);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byTooltip('Copy link'));
    await tester.pump();

    expect(
      analytics.events
          .where((e) => e.eventName.startsWith('invite_share'))
          .map((e) => e.toWireParameters()['source_context']),
      <String>['share_prism_copy', 'share_prism_copy'],
    );
    await tester.pump(const Duration(seconds: 2));
  });
}
