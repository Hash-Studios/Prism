import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/premium/views/pages/premium_page.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/profile_user_fixture.dart';

// Its own file: PurchasesService runs setup calls one after another on a future that belongs to the test that made it,
// so a second test in one file would wait for ever.
void main() {
  testWidgets('a restore that ends after the page closes is still recorded, without a toast', (tester) async {
    tester.view.physicalSize = const Size(393, 972);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    const MethodChannel purchasesChannel = MethodChannel('purchases_flutter');
    final FakeAppAnalytics analytics = FakeAppAnalytics();
    AnalyticsRuntime.instance = analytics;
    addTearDown(AnalyticsRuntime.reset);
    app_state.prismUser = profileUser();
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    addTearDown(getIt.reset);
    final Completer<void> store = Completer<void>();
    final List<MethodCall> toasts = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(purchasesChannel, null);
      messenger.setMockMethodCallHandler(toastChannel, null);
    });
    messenger.setMockMethodCallHandler(purchasesChannel, (_) async {
      await store.future;
      throw PlatformException(code: 'store-unavailable');
    });
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') toasts.add(call);
      return true;
    });
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PremiumPage(),
      ),
    );
    await tester.tap(find.text(AppLocalizationsEn().accountRestorePurchases));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    store.complete();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 30));

    expect(analytics.events.whereType<PremiumRestoreResultEvent>().single.result, 'error');
    expect(toasts, isEmpty);
  });
}
