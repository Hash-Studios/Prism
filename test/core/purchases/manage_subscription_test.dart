// ignore_for_file: depend_on_referenced_packages

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/manage_subscription.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Store;
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../support/fake_app_analytics.dart';

class _Launcher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final List<String> opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late FakeAppAnalytics analytics;
  late _Launcher launcher;
  late List<String> toasts;

  setUp(() {
    AnalyticsRuntime.instance = analytics = FakeAppAnalytics();
    final UrlLauncherPlatform original = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher = _Launcher();
    toasts = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toasts.add((call.arguments as Map)['msg'] as String);
      return true;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      PurchasesService.instance.activePlan.value = null;
      UrlLauncherPlatform.instance = original;
      messenger.setMockMethodCallHandler(toastChannel, null);
      AnalyticsRuntime.reset();
    });
  });

  Future<ManageSubscriptionResultValue> manage(Store store) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final ActivePlan plan = (period: PlanPeriod.annual, billingStore: store, endsAt: null, willRenew: true);
    PurchasesService.instance.activePlan.value = plan;
    await openManageSubscription(AppLocalizationsEn(), source: 'test');
    await pumpEventQueue();
    return analytics.events.whereType<ManageSubscriptionTappedEvent>().single.result;
  }

  test('an App Store plan on Android names the App Store and opens no store page', () async {
    expect(await manage(Store.appStore), ManageSubscriptionResultValue.otherStore);
    expect(launcher.opened, isEmpty);
    expect(toasts, <String>[AppLocalizationsEn().premiumBilledByAppStore]);
  });

  test('a Google Play plan on Android opens Google Play', () async {
    expect(await manage(Store.playStore), ManageSubscriptionResultValue.opened);
    expect(launcher.opened.single, contains('play.google.com'));
    expect(toasts, isEmpty);
  });
}
