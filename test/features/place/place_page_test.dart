import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/place/views/place_page.dart';
import 'package:Prism/features/place/views/widgets/place_canvas_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/a11y_guidelines.dart';
import '../../support/fake_app_analytics.dart';
import '../../support/profile_user_fixture.dart';

class _NoFirestore extends Fake implements FirestoreClient {}

class _PagePlaceRepo extends PlaceRepository {
  _PagePlaceRepo(this.canvas)
    : super.withCaller(_NoFirestore(), (String name, Map<String, Object?> data) async => null);

  PlaceCanvas? canvas;
  PlaceCanvas? frozen;
  int latestCalls = 0;
  int latestFrozenCalls = 0;
  int watchCalls = 0;
  final StreamController<Map<int, Uint8List>> chunks = StreamController<Map<int, Uint8List>>.broadcast();
  final List<PlaceResult> replies = <PlaceResult>[];

  @override
  Future<PlaceCanvas?> latest() async {
    latestCalls++;
    return canvas;
  }

  @override
  Future<PlaceCanvas?> latestFrozen() async {
    latestFrozenCalls++;
    return frozen ?? (canvas?.status == PlaceStatus.frozen ? canvas : null);
  }

  @override
  Stream<Map<int, Uint8List>> watchChunks(String weekKey) {
    watchCalls++;
    return chunks.stream;
  }

  Completer<List<int>>? mine;

  @override
  Future<List<int>> findMyPixels(String weekKey) => mine!.future;

  @override
  Future<DateTime?> nextAt(String weekKey, String uid) async => null;

  @override
  Future<PlaceResult> place({
    required int x,
    required int y,
    required int colour,
    required String requestId,
    required String weekKey,
  }) async => replies.removeAt(0);
}

PlaceCanvas _openNow() => PlaceCanvas(
  weekKey: '2027-W01',
  status: PlaceStatus.open,
  startsAt: DateTime.now().subtract(const Duration(hours: 1)),
  endsAt: DateTime.now().add(const Duration(days: 3)),
);

void main() {
  const MethodChannel toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
  late PrismUsersV2 previousUser;
  late List<String> toastMessages;
  late _PagePlaceRepo repo;

  setUp(() async {
    await getIt.reset();
    previousUser = app_state.prismUser;
    app_state.prismUser = profileUser();
    toasts.overlayResolver = null;
    toastMessages = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, (
      MethodCall call,
    ) async {
      if (call.method == 'showToast') {
        final Object? msg = (call.arguments as Map<Object?, Object?>?)?['msg'];
        if (msg is String) toastMessages.add(msg);
      }
      return true;
    });
    repo = _PagePlaceRepo(_openNow());
    getIt.registerSingleton<PlaceRepository>(repo);
  });

  tearDown(() async {
    PlaceConfig.override = null;
    app_state.prismUser = previousUser;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(toastChannel, null);
    await repo.chunks.close();
    await getIt.reset();
  });

  testWidgets('with the flag off, PlacePage shows disabled state and makes no reads or listeners', (tester) async {
    PlaceConfig.override = false;

    await tester.pumpWidget(a11yApp(const PlacePage()));
    await tester.pump();

    final AppLocalizations l10n = tester.element(find.byType(PlacePage)).l10n;
    expect(find.text(l10n.placeRefusedDisabled), findsOneWidget);
    expect(repo.latestCalls, 0);
    expect(repo.latestFrozenCalls, 0);
    expect(repo.watchCalls, 0);
  });

  testWidgets('a refusal toast shows once and does not re-fire when a later placement succeeds', (tester) async {
    PlaceConfig.override = true;
    repo.replies
      ..add(const PlaceRefused(PlaceRefusal.failed))
      ..add(PlacePlaced(DateTime.now().add(const Duration(minutes: 3)), const Duration(minutes: 3)));

    await tester.pumpWidget(a11yApp(const PlacePage(source: 'home')));
    await tester.pump();
    repo.chunks.add(const <int, Uint8List>{});
    await tester.pump();

    await tester.tap(find.byType(PlaceCanvasView));
    await tester.pump();

    final AppLocalizations l10n = tester.element(find.byType(PlacePage)).l10n;
    await tester.tap(find.text(l10n.placePlacePixel));
    await tester.pump();
    expect(toastMessages, <String>[l10n.placeFailed]);

    await tester.tap(find.text(l10n.placePlacePixel));
    await tester.pump();
    expect(toastMessages, <String>[l10n.placeFailed]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('PlacePage from push loads the frozen wall instead of the new open week', (tester) async {
    PlaceConfig.override = true;
    repo.frozen = PlaceCanvas(
      weekKey: '2026-W53',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2026, 12, 28),
      endsAt: DateTime(2027, 1, 4),
      finalPixels: 'i' * placePixelCount,
      contributors: 9,
      placements: 21,
    );

    await tester.pumpWidget(a11yApp(const PlacePage(source: 'push')));
    await tester.pump();

    expect(repo.latestFrozenCalls, 1);
    expect(repo.latestCalls, 0);
    expect(repo.watchCalls, 0);
    expect(find.textContaining('9'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final int taps in <int>[1, 2]) {
    testWidgets('a failed Find mine is a find_mine refusal after $taps tap(s)', (tester) async {
      final FakeAppAnalytics analytics = FakeAppAnalytics();
      // Drops what earlier tests buffered, or it would replay into this recorder.
      AnalyticsRuntime.reset();
      AnalyticsRuntime.instance = analytics;
      addTearDown(AnalyticsRuntime.reset);
      PlaceConfig.override = true;
      repo.mine = Completer<List<int>>();
      repo.frozen = PlaceCanvas(
        weekKey: '2026-W53',
        status: PlaceStatus.frozen,
        startsAt: DateTime(2026, 12, 28),
        endsAt: DateTime(2027, 1, 4),
        finalPixels: 'i' * placePixelCount,
        contributors: 9,
        placements: 21,
      );
      await tester.pumpWidget(a11yApp(const PlacePage(source: 'push')));
      await tester.pump();
      final Finder findMine = find.text(tester.element(find.byType(PlacePage)).l10n.placeFindMine);
      for (int i = 0; i < taps; i++) {
        await tester.tap(findMine);
        await tester.pump();
      }
      repo.mine!.completeError(StateError('offline'));
      await tester.pump();
      await tester.pump();

      expect(analytics.events.whereType<PlacePixelRefusedEvent>().single.action, 'find_mine');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('PlaceCanvasView handles zero-size constraints without throwing', (tester) async {
    await tester.pumpWidget(
      a11yApp(
        Scaffold(
          body: SizedBox.shrink(child: PlaceCanvasView(pixels: Uint8List(placePixelCount))),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
