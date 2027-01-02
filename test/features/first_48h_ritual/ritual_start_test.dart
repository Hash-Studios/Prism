import 'dart:async';

import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:Prism/features/first_48h_ritual/views/first_48h_ritual_coordinator.dart';
import 'package:Prism/features/first_48h_ritual/views/ritual_setup_card.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_app_analytics.dart';
import '../../support/in_memory_local_store.dart';
import '../../support/ritual_probe.dart';

void main() {
  late SettingsLocalDataSource settings;
  late NavigatorState navigator;
  late Completer<void> dropGate;
  late First48hRitualCubit cubit;

  setUp(() {
    AnalyticsRuntime.instance = FakeAppAnalytics();
    settings = SettingsLocalDataSource(InMemoryLocalStore());
    getIt.registerSingleton<SettingsLocalDataSource>(settings);
    app_state.prismUser
      ..loggedIn = true
      ..id = 'new-user';
  });

  tearDown(() async {
    app_state.prismUser = app_constants.createGuestPrismUser();
    StartupModalSlot.reset();
    AnalyticsRuntime.reset();
    await getIt.unregister<SettingsLocalDataSource>();
  });

  Route<void> page(String name) => MaterialPageRoute<void>(
    builder: (BuildContext context) => TextButton(
      onPressed: () => First48hRitualCoordinator.startAfterSave(context, applyTarget: 'photos', savedWallpaperId: name),
      child: Text('save $name'),
    ),
  );

  /// Opens a wallpaper page over Home and saves there. The first drop stays loading until [dropGate] completes.
  Future<void> save(WidgetTester tester) async {
    dropGate = Completer<void>();
    cubit = registerRitualProbe(settings, dropGate: dropGate);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Text('home'),
      ),
    );
    navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(page('one')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('save one'));
    await tester.pump();
  }

  /// The card can animate without end, so this does not wait for the last frame.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> loadDrop(WidgetTester tester) async {
    dropGate.complete();
    await settle(tester);
  }

  for (final (String name, void Function() leave) in <(String, void Function())>[
    ('closed', () => navigator.pop()),
    ('covered', () => navigator.push(page('two'))),
  ]) {
    testWidgets('a page that is $name while the first drop loads leaves the ritual for the next save', (tester) async {
      await save(tester);
      leave();
      await tester.pumpAndSettle();
      await loadDrop(tester);
      expect(find.byType(RitualSetupCard), findsNothing);
      expect(cubit.startsWithNextSave, isTrue);

      if (name == 'closed') unawaited(navigator.push(page('two')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('save two'));
      await settle(tester);
      expect(find.byType(RitualSetupCard), findsOneWidget);
      expect(cubit.state.firstSavedWallpaperId, 'two');
      await tester.tap(find.text('Not now'));
      await settle(tester);
    });
  }

  for (final bool cleaned in <bool>[true, false]) {
    testWidgets('a sign-out while the first drop loads opens no card (ritual reset first: $cleaned)', (tester) async {
      await save(tester);
      app_state.prismUser = app_constants.createGuestPrismUser();
      if (cleaned) await cubit.reset();
      await loadDrop(tester);
      expect(find.byType(RitualSetupCard), findsNothing);
      expect(cubit.state, First48hRitualState.initial());
      expect(First48hRitualStore(settings).read(), First48hRitualState.initial());
    });
  }

  testWidgets('the flag that turns off while the first drop loads starts nothing', (tester) async {
    await save(tester);
    First48hRitualConfig.enabledOverride = false;
    dropGate.complete();
    await settle(tester);

    expect(find.byType(RitualSetupCard), findsNothing);
    expect(cubit.state, First48hRitualState.initial());
    expect(First48hRitualStore(settings).read(), First48hRitualState.initial());
  });

  testWidgets('an answer on the setup card after a sign-out does not count for the next account', (tester) async {
    await save(tester);
    await loadDrop(tester);
    expect(find.byType(RitualSetupCard), findsOneWidget);

    app_state.prismUser = app_constants.createGuestPrismUser();
    await cubit.reset();
    await tester.tap(find.text('Not now'));
    await settle(tester);
    expect(cubit.state, First48hRitualState.initial());
    expect(First48hRitualStore(settings).read(), First48hRitualState.initial());
  });
}
