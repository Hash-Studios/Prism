import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/public_profile/views/widgets/prism_list.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';

const MethodChannel _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
final AppLocalizationsEn _en = AppLocalizationsEn();

void main() {
  final List<MethodCall> shareCalls = <MethodCall>[];

  setUp(() {
    shareCalls.clear();
    AnalyticsRuntime.instance = FakeAppAnalytics();
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'user'
      ..loggedIn = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_shareChannel, (
      MethodCall call,
    ) async {
      shareCalls.add(call);
      return 'shared';
    });
  });

  tearDown(() {
    app_state.prismUser = app_constants.createGuestPrismUser();
    AnalyticsRuntime.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_shareChannel, null);
  });

  Future<void> pumpPrismList(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: PrismList()),
      ),
    );
    await tester.pump();
  }

  testWidgets('sharing Prism on Android uses the Android pitch and Play Store URL', (tester) async {
    await pumpPrismList(tester);

    await tester.tap(find.text(_en.accountSharePrism));
    await tester.pump();

    expect(shareCalls, hasLength(1));
    final Map<Object?, Object?> args = shareCalls.single.arguments as Map<Object?, Object?>;
    final String sharedText = args['text']! as String;
    expect(sharedText, _en.accountAndroidSharePitch(app_constants.playStoreUrl));
    expect(sharedText, contains(app_constants.playStoreUrl));
    expect(sharedText, isNot(contains(app_constants.appStoreUrl)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('sharing Prism on iOS uses the iOS pitch and App Store URL', (tester) async {
    await pumpPrismList(tester);

    await tester.tap(find.text(_en.accountSharePrism));
    await tester.pump();

    expect(shareCalls, hasLength(1));
    final Map<Object?, Object?> args = shareCalls.single.arguments as Map<Object?, Object?>;
    final String sharedText = args['text']! as String;
    expect(sharedText, _en.accountIosSharePitch(app_constants.appStoreUrl));
    expect(sharedText, contains(app_constants.appStoreUrl));
    expect(sharedText, isNot(contains(app_constants.playStoreUrl)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
