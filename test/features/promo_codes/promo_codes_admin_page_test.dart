import 'dart:async';

import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/features/promo_codes/data/promo_code_repository.dart';
import 'package:Prism/features/promo_codes/views/promo_codes_admin_page.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCallable {
  _FakeCallable({List<Map<String, Object?>>? codes, this.failFirstList = false})
    : codes = codes ?? <Map<String, Object?>>[];

  final List<Map<String, Object?>> codes;
  final bool failFirstList;
  final List<(String, Map<String, Object?>)> calls = <(String, Map<String, Object?>)>[];
  int listCalls = 0;
  final List<Completer<void>> disableGates = <Completer<void>>[];
  final List<Completer<List<Map<String, Object?>>>> listGates = <Completer<List<Map<String, Object?>>>>[];
  Object? disableError;

  Future<Object?> call(String name, Map<String, Object?> data) async {
    calls.add((name, data));
    switch (name) {
      case 'listPromoCodes':
        listCalls++;
        if (listGates.isNotEmpty) {
          final List<Map<String, Object?>> gatedCodes = await listGates.removeAt(0).future;
          return <String, Object?>{'codes': gatedCodes};
        }
        if (failFirstList && listCalls == 1) throw StateError('offline');
        return <String, Object?>{'codes': codes};
      case 'createPromoCode':
        return <String, Object?>{'code': 'NEWCODE234'};
      case 'setPromoCodeDisabled':
        if (disableGates.isNotEmpty) {
          await disableGates.removeAt(0).future;
        }
        final Object? error = disableError;
        if (error != null) throw error;
        return <String, Object?>{'ok': true};
    }
    throw StateError('Unexpected callable $name');
  }

  Map<String, Object?> dataFor(String name) => calls.lastWhere((c) => c.$1 == name).$2;
}

Map<String, Object?> _code({String code = 'ABCDEFGH23', bool disabled = false}) => <String, Object?>{
  'code': code,
  'label': '',
  'reward': <String, Object?>{'type': 'coins', 'coins': 100},
  'maxRedemptions': 10,
  'redemptionCount': 3,
  'expiresAtMs': DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
  'minAccountAgeDays': 0,
  'newUsersOnlyDays': null,
  'disabled': disabled,
};

void main() {
  Widget app(PromoCodeRepository repository) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (BuildContext context, Widget? child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
    home: PromoCodesAdminPage(repository: repository),
  );

  Future<void> pumpPage(WidgetTester tester, _FakeCallable fake) async {
    // Tall enough that the create form and the first code rows are all built and hit-testable.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(PromoCodeRepository(call: fake.call)));
    await tester.pumpAndSettle();
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, int index, String value) async {
    await tester.enterText(find.byType(TextField).at(index), value);
    await tester.pumpAndSettle();
  }

  // Field order in the create form: amount, max redemptions, expires, minimum age, custom code, note.
  const int amountField = 0;
  const int maxField = 1;

  tearDown(() => toasts.overlayResolver = null);

  testWidgets('shows loaded codes with their usage', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable(codes: <Map<String, Object?>>[_code()]);
    await pumpPage(tester, fake);

    expect(find.text('ABCDEFGH23'), findsOneWidget);
    expect(find.textContaining('3 of 10 used'), findsOneWidget);
    expect(find.textContaining('100 coins'), findsOneWidget);
  });

  testWidgets('shows the empty state when there are no codes', (WidgetTester tester) async {
    await pumpPage(tester, _FakeCallable());

    expect(find.text('No codes yet.'), findsOneWidget);
  });

  testWidgets('shows the error state and retries the load', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable(codes: <Map<String, Object?>>[_code()], failFirstList: true);
    await pumpPage(tester, fake);

    expect(find.text("Couldn't load codes. Pull to try again."), findsOneWidget);
    expect(find.text('ABCDEFGH23'), findsNothing);

    await tapText(tester, 'Try again');

    expect(fake.listCalls, 2);
    expect(find.text('ABCDEFGH23'), findsOneWidget);
  });

  testWidgets('creates a coin code with the entered values', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable();
    await pumpPage(tester, fake);

    await enter(tester, amountField, '100');
    await enter(tester, maxField, '10');
    await tapText(tester, 'Create code');

    final Map<String, Object?> data = fake.dataFor('createPromoCode');
    expect(data['type'], 'coins');
    expect(data['amount'], 100);
    expect(data['maxRedemptions'], 10);
    expect(data.containsKey('code'), isFalse);
    final int expiresAtMs = data['expiresAtMs']! as int;
    final int sevenDaysAhead = DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
    expect((expiresAtMs - sevenDaysAhead).abs(), lessThan(60000));
    expect(find.text('NEWCODE234'), findsOneWidget);
    expect(fake.listCalls, 1);
  });

  testWidgets('Create code stays disabled until the amount is filled', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable();
    await pumpPage(tester, fake);

    await tapText(tester, 'Create code');
    expect(fake.calls.where((c) => c.$1 == 'createPromoCode'), isEmpty);

    await enter(tester, amountField, '0');
    await tapText(tester, 'Create code');
    expect(fake.calls.where((c) => c.$1 == 'createPromoCode'), isEmpty);
  });

  testWidgets('switching to Pro days sends premiumDays', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable();
    await pumpPage(tester, fake);

    await tapText(tester, 'Pro days');
    expect(find.text('1 to 366 days. Android only.'), findsOneWidget);
    await enter(tester, amountField, '365');
    await tapText(tester, 'Create code');

    expect(fake.dataFor('createPromoCode')['type'], 'premiumDays');
    expect(fake.dataFor('createPromoCode')['amount'], 365);
  });

  testWidgets('on iOS the admin form offers only coin codes', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable();
    await pumpPage(tester, fake);

    expect(find.text('Pro days'), findsNothing);
    expect(find.text('Coins'), findsOneWidget);
    await enter(tester, amountField, '100');
    await tapText(tester, 'Create code');
    expect(fake.dataFor('createPromoCode')['type'], 'coins');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('New accounts only sends newUsersOnlyDays', (WidgetTester tester) async {
    final _FakeCallable fake = _FakeCallable();
    await pumpPage(tester, fake);

    await enter(tester, amountField, '50');
    await tester.ensureVisible(find.text('New accounts only'));
    await tester.tap(find.text('New accounts only'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Create code');

    expect(fake.dataFor('createPromoCode')['newUsersOnlyDays'], 7);
  });

  testWidgets('Turn off disables the code optimistically without reloading the list', (WidgetTester tester) async {
    final Completer<void> gate = Completer<void>();
    final _FakeCallable fake = _FakeCallable(codes: <Map<String, Object?>>[_code()])..disableGates.add(gate);
    await pumpPage(tester, fake);

    await tester.ensureVisible(find.text('Turn off'));
    await tester.tap(find.text('Turn off'));
    await tester.pump();

    // Immediately flipped in UI before the RPC finishes.
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
    expect(fake.calls.where((c) => c.$1 == 'setPromoCodeDisabled').length, 1);
    expect(fake.dataFor('setPromoCodeDisabled'), <String, Object?>{'code': 'ABCDEFGH23', 'disabled': true});
    expect(fake.listCalls, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    expect(fake.listCalls, 1);
  });

  testWidgets('rapid toggles coalesce and converge to the final desired state', (WidgetTester tester) async {
    final Completer<void> gate1 = Completer<void>();
    final _FakeCallable fake = _FakeCallable(codes: <Map<String, Object?>>[_code()])..disableGates.add(gate1);
    await pumpPage(tester, fake);

    // Disable -> Enable -> Disable while the first RPC is still in-flight.
    await tester.ensureVisible(find.text('Turn off'));
    await tester.tap(find.text('Turn off'));
    await tester.pump();
    expect(find.text('Turn on'), findsOneWidget);

    await tester.tap(find.text('Turn on'));
    await tester.pump();
    expect(find.text('Turn off'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pump();
    expect(find.text('Turn on'), findsOneWidget);

    gate1.complete();
    await tester.pumpAndSettle();

    // First RPC already set disabled=true, matching final desired state, so no extra RPC is sent.
    final List<(String, Map<String, Object?>)> disableCalls = fake.calls
        .where((c) => c.$1 == 'setPromoCodeDisabled')
        .toList();
    expect(disableCalls, hasLength(1));
    expect(disableCalls.single.$2, <String, Object?>{'code': 'ABCDEFGH23', 'disabled': true});
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
  });

  testWidgets('reverts the toggle and shows an error toast when setPromoCodeDisabled fails', (
    WidgetTester tester,
  ) async {
    final Completer<void> gate = Completer<void>();
    final _FakeCallable fake = _FakeCallable(codes: <Map<String, Object?>>[_code()])
      ..disableGates.add(gate)
      ..disableError = StateError('server down');
    await pumpPage(tester, fake);

    await tester.ensureVisible(find.text('Turn off'));
    await tester.tap(find.text('Turn off'));
    await tester.pump();
    expect(find.text('Off'), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('Off'), findsNothing);
    expect(find.text('Turn off'), findsOneWidget);
    expect(find.text('Something went wrong. Try again.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('in-flight reload resolving after create preserves the newly created promo code', (
    WidgetTester tester,
  ) async {
    final Completer<List<Map<String, Object?>>> initialListGate = Completer<List<Map<String, Object?>>>();
    final _FakeCallable fake = _FakeCallable()..listGates.add(initialListGate);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(PromoCodeRepository(call: fake.call)));
    await tester.pump();
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);

    // While initial _reload() is still in-flight, create a new promo code.
    await enter(tester, amountField, '100');
    await enter(tester, maxField, '10');
    await tapText(tester, 'Create code');
    expect(find.text('NEWCODE234'), findsOneWidget);

    // Earlier _reload() resolves with the pre-creation snapshot: NEWCODE234 must stay visible!
    initialListGate.complete(<Map<String, Object?>>[_code(code: 'EXISTING01')]);
    await tester.pumpAndSettle();

    expect(find.text('NEWCODE234'), findsOneWidget);
    expect(find.text('EXISTING01'), findsOneWidget);
  });

  testWidgets('stale reload resolving after a newer reload is discarded', (WidgetTester tester) async {
    final Completer<List<Map<String, Object?>>> firstReload = Completer<List<Map<String, Object?>>>();
    final Completer<List<Map<String, Object?>>> secondReload = Completer<List<Map<String, Object?>>>();
    final _FakeCallable fake = _FakeCallable()
      ..listGates.add(firstReload)
      ..listGates.add(secondReload);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(PromoCodeRepository(call: fake.call)));
    await tester.pump();
    toasts.overlayResolver = () => tester.state<OverlayState>(find.byType(Overlay).first);

    // Pull to refresh starts reload #2 while reload #1 is still pending.
    unawaited(tester.widget<PrismRefresh>(find.byType(PrismRefresh)).onRefresh());
    await tester.pump();
    expect(fake.listCalls, 2);

    // Reload #2 completes first with fresh data.
    secondReload.complete(<Map<String, Object?>>[_code(code: 'FRESHCODE2')]);
    await tester.pumpAndSettle();
    expect(find.text('FRESHCODE2'), findsOneWidget);

    // Stale reload #1 completes later and must be discarded.
    firstReload.complete(<Map<String, Object?>>[_code(code: 'STALECODE1')]);
    await tester.pumpAndSettle();
    expect(find.text('FRESHCODE2'), findsOneWidget);
    expect(find.text('STALECODE1'), findsNothing);
  });

  testWidgets('resends the previous value after an uncertain toggle failure', (WidgetTester tester) async {
    final gate = Completer<void>();
    final fake = _FakeCallable(codes: [_code(disabled: true)])..disableGates.add(gate);
    await pumpPage(tester, fake);
    await tapText(tester, 'Turn on');
    await tapText(tester, 'Turn off');
    gate.completeError(FirebaseFunctionsException(code: 'deadline-exceeded', message: 'Timed out'));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c.$1 == 'setPromoCodeDisabled').map((c) => c.$2['disabled']), [false, true]);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('reloads the full code list after creating from the load error', (WidgetTester tester) async {
    final fake = _FakeCallable(failFirstList: true);
    await pumpPage(tester, fake);
    final reload = Completer<List<Map<String, Object?>>>();
    fake.listGates.add(reload);
    await enter(tester, amountField, '100');
    await tapText(tester, 'Create code');
    expect(find.text('NEWCODE234'), findsOneWidget);
    expect(fake.listCalls, 2);
    reload.complete([_code(code: 'NEWCODE234'), _code()]);
    await tester.pumpAndSettle();
    expect(find.text('ABCDEFGH23'), findsOneWidget);
    expect(find.text('NEWCODE234'), findsOneWidget);
  });

  testWidgets('keeps a pending toggle when retry follows a failed refresh', (WidgetTester tester) async {
    final gate = Completer<void>();
    final failedList = Completer<List<Map<String, Object?>>>();
    final fake = _FakeCallable(codes: [_code()])..disableGates.add(gate);
    await pumpPage(tester, fake);
    await tapText(tester, 'Turn off');
    fake.listGates.add(failedList);
    final refresh = tester.widget<PrismRefresh>(find.byType(PrismRefresh)).onRefresh();
    failedList.completeError(StateError('offline'));
    await refresh;
    await tester.pumpAndSettle();
    await tapText(tester, 'Try again');
    expect(find.text('Off'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('shows the same 80-character label the server stores', (WidgetTester tester) async {
    final fake = _FakeCallable();
    await pumpPage(tester, fake);
    final label = List<String>.filled(80, 'a').join();
    await enter(tester, amountField, '100');
    await enter(tester, 5, '${label}b');
    await tapText(tester, 'Create code');
    expect(find.textContaining(label), findsOneWidget);
    expect(find.textContaining('${label}b'), findsNothing);
  });

  testWidgets('reports an out-of-range expiry without calling create', (WidgetTester tester) async {
    final fake = _FakeCallable();
    await pumpPage(tester, fake);
    await enter(tester, amountField, '100');
    await enter(tester, 2, '100000001');
    await tapText(tester, 'Create code');
    expect(fake.calls.where((c) => c.$1 == 'createPromoCode'), isEmpty);
    expect(find.text('Something went wrong. Try again.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a refresh begun before toggle settlement cannot overwrite it', (WidgetTester tester) async {
    final gate = Completer<void>();
    final staleList = Completer<List<Map<String, Object?>>>();
    final fake = _FakeCallable(codes: [_code()])..disableGates.add(gate);
    await pumpPage(tester, fake);
    await tapText(tester, 'Turn off');
    fake.listGates.add(staleList);
    final refresh = tester.widget<PrismRefresh>(find.byType(PrismRefresh)).onRefresh();
    gate.complete();
    await tester.pump();
    staleList.complete([_code()]);
    await refresh;
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    await tester.widget<PrismRefresh>(find.byType(PrismRefresh)).onRefresh();
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsNothing);
  });
}
