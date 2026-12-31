import 'dart:async';
import 'dart:typed_data';

import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/place/biz/place_cubit.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/views/widgets/place_canvas_view.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRepo implements PlaceRepository {
  _FakeRepo(this.canvas, {this.frozen});

  PlaceCanvas? canvas;
  PlaceCanvas? frozen;
  final List<StreamController<Map<int, Uint8List>>> controllers = <StreamController<Map<int, Uint8List>>>[];
  StreamController<Map<int, Uint8List>> get chunks => controllers.last;
  int cancelled = 0;
  final List<({int x, int y, int colour})> placed = <({int x, int y, int colour})>[];
  PlaceResult answer = PlacePlaced(DateTime(2027, 1, 4, 12, 3), const Duration(minutes: 3));
  Completer<PlaceResult>? hold;
  Completer<List<int>>? holdMine;
  int watches = 0;
  int findMineCalls = 0;
  DateTime? next;
  Completer<DateTime?>? holdNext;
  int nextCalls = 0;
  int latestCalls = 0;
  final List<String> placedWeeks = <String>[];

  @override
  Future<PlaceCanvas?> latest() async {
    latestCalls++;
    return canvas;
  }

  /// What the server has when it differs from the saved [canvas].
  PlaceCanvas? serverCanvas;

  @override
  Future<PlaceCanvas?> latestFromServer() async => serverCanvas ?? canvas;

  @override
  Future<PlaceCanvas?> canvasForWeek(String weekKey) async => canvas?.weekKey == weekKey ? canvas : null;

  @override
  Future<PlaceCanvas?> latestFrozen() async => frozen ?? (canvas?.status == PlaceStatus.frozen ? canvas : null);

  @override
  Stream<Map<int, Uint8List>> watchChunks(String weekKey) {
    watches++;
    final StreamController<Map<int, Uint8List>> c = StreamController<Map<int, Uint8List>>(onCancel: () => cancelled++);
    controllers.add(c);
    return c.stream;
  }

  bool failNext = false;

  @override
  Future<DateTime?> nextAt(String weekKey, String uid) async {
    nextCalls++;
    if (failNext) throw StateError('offline');
    return holdNext?.future ?? next;
  }

  @override
  Future<PlaceResult> place({
    required int x,
    required int y,
    required int colour,
    required String requestId,
    required String weekKey,
  }) async {
    placed.add((x: x, y: y, colour: colour));
    placedWeeks.add(weekKey);
    return hold?.future ?? answer;
  }

  @override
  Future<List<int>> findMyPixels(String weekKey) async {
    findMineCalls++;
    return holdMine?.future ?? <int>[0, 91];
  }

  @override
  Future<int> rollback({
    required String weekKey,
    required int x0,
    required int y0,
    required int x1,
    required int y1,
    required int hoursAgo,
  }) async => 0;
}

final DateTime now = DateTime(2027, 1, 4, 12);

PlaceCanvas openCanvas() => PlaceCanvas(
  weekKey: '2027-W01',
  status: PlaceStatus.open,
  startsAt: DateTime(2027, 1, 4),
  endsAt: DateTime(2027, 1, 11),
);

void main() {
  test('a frozen canvas shows its final pixels and opens no listener', () async {
    final String letters = 'i' * placePixelCount;
    final _FakeRepo repo = _FakeRepo(
      PlaceCanvas(
        weekKey: '2027-W01',
        status: PlaceStatus.frozen,
        startsAt: DateTime(2027, 1, 4),
        endsAt: DateTime(2027, 1, 11),
        finalPixels: letters,
      ),
    );
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    expect(cubit.state.status, LoadStatus.success);
    expect(cubit.state.pixels![500], 8);
    expect(repo.watches, 0);
    await cubit.toggleMine();
    expect(cubit.state.mine, <int>[0, 91]);
    expect(cubit.state.showMine, isTrue);
    await cubit.close();
  });

  test('a removed canvas shows the no-canvas state and opens no listener', () async {
    final _FakeRepo repo = _FakeRepo(
      PlaceCanvas(
        weekKey: '2027-W01',
        status: PlaceStatus.removed,
        startsAt: DateTime(2027, 1, 4),
        endsAt: DateTime(2027, 1, 11),
      ),
    );
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    expect(cubit.state.status, LoadStatus.success);
    expect(cubit.state.canvas, isNull);
    expect(repo.watches, 0);
    await cubit.close();
  });

  test('an open canvas from the saved copy leaves the page when the server took it down', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())
      ..serverCanvas = PlaceCanvas(
        weekKey: '2027-W01',
        status: PlaceStatus.removed,
        startsAt: DateTime(2027, 1, 4),
        endsAt: DateTime(2027, 1, 11),
      );
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    await pumpEventQueue();
    expect(cubit.state.status, LoadStatus.success);
    expect(cubit.state.canvas, isNull);
    expect(repo.cancelled, 1);
    expect(repo.latestCalls, 1);
    await cubit.close();
  });

  test('parsing: only open is open, removed is never open or frozen, unknown is absent', () {
    Map<String, dynamic> row(Object? status) => <String, dynamic>{'status': status, 'startsAt': 1000, 'endsAt': 2000};
    expect(PlaceCanvas.fromMap(row('open'), 'w')?.status, PlaceStatus.open);
    expect(PlaceCanvas.fromMap(row('frozen'), 'w')?.status, PlaceStatus.frozen);
    final PlaceCanvas removed = PlaceCanvas.fromMap(row('removed'), 'w')!;
    expect(removed.status, PlaceStatus.removed);
    expect(removed.isOpenAt(DateTime.fromMillisecondsSinceEpoch(1500)), isFalse);
    expect(PlaceCanvas.fromMap(row('bogus'), 'w'), isNull);
    expect(PlaceCanvas.fromMap(row(null), 'w'), isNull);
  });

  test('frozenOnly loads the latest frozen wall even while a newer week is open', () async {
    final PlaceCanvas lastWeek = PlaceCanvas(
      weekKey: '2026-W53',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2026, 12, 28),
      endsAt: DateTime(2027, 1, 4),
      finalPixels: 'i' * placePixelCount,
    );
    final _FakeRepo repo = _FakeRepo(openCanvas(), frozen: lastWeek);
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', frozenOnly: true, clock: () => now);
    await cubit.load();
    expect(cubit.state.canvas?.weekKey, '2026-W53');
    expect(cubit.state.frozen, isTrue);
    expect(repo.watches, 0);
    await cubit.close();
  });

  test('an open canvas fills from the live chunks', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..next = DateTime(2027, 1, 4, 12, 1);
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(<int, Uint8List>{1: Uint8List(placeChunkPixels)..[0] = 5});
    await pumpEventQueue();
    expect(cubit.state.status, LoadStatus.success);
    expect(cubit.state.pixels![placeChunkPixels], 5);
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 1));
    expect(repo.watches, 1);
    await cubit.close();
  });

  test('placing shows the pixel at once and starts the cooldown', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(const <int, Uint8List>{});
    await pumpEventQueue();
    cubit
      ..select(3, 2)
      ..pickColour(18);
    expect(await cubit.place(), isTrue);
    expect(repo.placed.single, (x: 3, y: 2, colour: 18));
    expect(cubit.state.pixels![2 * placeWidth + 3], 18);
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 3));
    expect(cubit.canPlaceAt(now), isFalse);
    expect(cubit.canPlaceAt(DateTime(2027, 1, 4, 12, 3)), isTrue);
    expect(cubit.pendingCount, 0);
    await cubit.close();
  });

  test('a refusal puts the pixel back and reports it once', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())
      ..answer = PlaceRefused(PlaceRefusal.cooldown, nextAt: DateTime(2027, 1, 4, 12, 2));
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    cubit.select(0, 0);
    expect(await cubit.place(), isFalse);
    expect(cubit.state.pixels![0], 0);
    expect(cubit.state.refusal, PlaceRefusal.cooldown);
    expect(cubit.state.refusalSeq, 1);
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 2));
    await cubit.close();
  });

  test('a guest can look but not place', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: '', clock: () => now);
    await cubit.load();
    cubit.select(1, 1);
    expect(await cubit.place(), isFalse);
    expect(repo.placed, isEmpty);
    await cubit.close();
  });

  PlaceCanvas nextWeek() => PlaceCanvas(
    weekKey: '2027-W02',
    status: PlaceStatus.open,
    startsAt: DateTime(2027, 1, 11),
    endsAt: DateTime(2027, 1, 18),
  );

  test('a new week drops the old cooldown, cursor and listener', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..next = DateTime(2027, 1, 4, 12, 1);
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    cubit.select(3, 2);
    expect(cubit.state.nextAt, isNotNull);
    repo.canvas = nextWeek();
    repo.next = null;
    await cubit.load();
    expect(cubit.state.canvas!.weekKey, '2027-W02');
    expect(cubit.state.nextAt, isNull);
    expect(cubit.state.cursor, isNull);
    expect(repo.cancelled, 1);
    expect(repo.watches, 2);
    await cubit.close();
  });

  test('two loads at once leave one listener', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await Future.wait(<Future<void>>[cubit.load(), cubit.load()]);
    expect(repo.watches, 1);
    await cubit.close();
    expect(repo.cancelled, 1);
  });

  test('a reload that finds a frozen canvas closes the live listener', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.canvas = PlaceCanvas(
      weekKey: '2027-W01',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2027, 1, 4),
      endsAt: DateTime(2027, 1, 11),
      finalPixels: 'i' * placePixelCount,
    );
    await cubit.load();
    expect(repo.cancelled, 1);
    expect(cubit.state.frozen, isTrue);
    await cubit.close();
  });

  test('an answer that lands after the week changed does not touch the new canvas', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..hold = Completer<PlaceResult>();
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    cubit.select(0, 0);
    final Future<bool> placing = cubit.place();
    repo.canvas = nextWeek();
    await cubit.load();
    repo.hold!.complete(PlacePlaced(DateTime(2027, 1, 4, 12, 3), const Duration(minutes: 3)));
    await placing;
    expect(cubit.state.nextAt, isNull);
    expect(cubit.state.placing, isFalse);
    expect(cubit.pendingCount, 0);
    await cubit.close();
  });

  test('a failed cooldown read does not fail the load', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..failNext = true;
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(const <int, Uint8List>{});
    await pumpEventQueue();
    expect(cubit.state.status, LoadStatus.success);
    await cubit.close();
  });

  test('a refusal after a rollback during an in-flight placement keeps the rolled-back pixel', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..hold = Completer<PlaceResult>();
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(<int, Uint8List>{0: Uint8List(placeChunkPixels)..[0] = 14});
    await pumpEventQueue();
    cubit
      ..select(0, 0)
      ..pickColour(8);
    final Future<bool> placing = cubit.place();
    repo.chunks.add(<int, Uint8List>{0: Uint8List(placeChunkPixels)});
    await pumpEventQueue();
    repo.hold!.complete(const PlaceRefused(PlaceRefusal.cooldown));
    expect(await placing, isFalse);
    expect(cubit.state.pixels![0], 0);
    await cubit.close();
  });

  test('a refusal landing after the same week freezes does not overwrite the frozen wall', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..hold = Completer<PlaceResult>();
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(<int, Uint8List>{0: Uint8List(placeChunkPixels)..[0] = 14});
    await pumpEventQueue();
    cubit
      ..select(0, 0)
      ..pickColour(8);
    final Future<bool> placing = cubit.place();
    repo.canvas = PlaceCanvas(
      weekKey: '2027-W01',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2027, 1, 4),
      endsAt: DateTime(2027, 1, 11),
      finalPixels: 'i' * placePixelCount,
    );
    await cubit.load();
    expect(cubit.state.placing, isFalse);
    expect(cubit.pendingCount, 0);
    repo.hold!.complete(const PlaceRefused(PlaceRefusal.closed));
    await placing;
    expect(cubit.state.pixels![0], 8);
    await cubit.close();
  });

  test('reloading while the same week is still open keeps the chunk listener without flashing loading', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(const <int, Uint8List>{});
    await pumpEventQueue();
    final List<LoadStatus> statuses = <LoadStatus>[];
    final StreamSubscription<PlaceState> sub = cubit.stream.listen((PlaceState s) => statuses.add(s.status));
    await cubit.load();
    await pumpEventQueue();
    expect(statuses, isNot(contains(LoadStatus.loading)));
    expect(repo.watches, 1);
    expect(repo.cancelled, 0);
    await sub.cancel();
    await cubit.close();
  });

  test('concurrent toggleMine calls query the server once', () async {
    final _FakeRepo repo = _FakeRepo(
      PlaceCanvas(
        weekKey: '2027-W01',
        status: PlaceStatus.frozen,
        startsAt: DateTime(2027, 1, 4),
        endsAt: DateTime(2027, 1, 11),
        finalPixels: 'i' * placePixelCount,
      ),
    )..holdMine = Completer<List<int>>();
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    final Future<void> first = cubit.toggleMine();
    final Future<void> second = cubit.toggleMine();
    repo.holdMine!.complete(<int>[0, 91]);
    await Future.wait(<Future<void>>[first, second]);
    expect(repo.findMineCalls, 1);
    expect(cubit.state.showMine, isTrue);
    await cubit.close();
  });

  test('a placement sends the week the user was looking at', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    cubit.select(1, 1);
    await cubit.place();
    expect(repo.placedWeeks, <String>['2027-W01']);
    await cubit.close();
  });

  test('an unconfirmed placement drops the overlay, reads the cooldown again and reports it', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..answer = const PlaceRefused(PlaceRefusal.unconfirmed);
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(const <int, Uint8List>{});
    await pumpEventQueue();
    expect(repo.nextCalls, 1);
    repo.next = DateTime(2027, 1, 4, 12, 3);
    cubit
      ..select(3, 2)
      ..pickColour(18);
    expect(await cubit.place(), isFalse);
    expect(cubit.state.pixels![2 * placeWidth + 3], 0);
    expect(cubit.pendingCount, 0);
    expect(cubit.state.refusal, PlaceRefusal.unconfirmed);
    expect(cubit.state.refusalSeq, 1);
    expect(repo.nextCalls, 2);
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 3));
    await cubit.close();
  });

  test('a definite refusal does not re-read the cooldown', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..answer = const PlaceRefused(PlaceRefusal.failed);
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    final int before = repo.nextCalls;
    cubit.select(0, 0);
    await cubit.place();
    expect(repo.nextCalls, before);
    await cubit.close();
  });

  test('a cooldown read that started before a placement answer does not overwrite its deadline', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas())..holdNext = Completer<DateTime?>();
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    final Future<void> loading = cubit.load();
    await pumpEventQueue();
    cubit.select(0, 0);
    expect(await cubit.place(), isTrue);
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 3));
    repo.holdNext!.complete(DateTime(2027, 1, 4, 12, 1));
    await loading;
    expect(cubit.state.nextAt, DateTime(2027, 1, 4, 12, 3));
    await cubit.close();
  });

  test('a chunk listener error clears the dead listener so the next load attaches a new one', () async {
    final _FakeRepo repo = _FakeRepo(openCanvas());
    final PlaceCubit cubit = PlaceCubit(repo, uid: 'u1', clock: () => now);
    await cubit.load();
    repo.chunks.add(const <int, Uint8List>{});
    await pumpEventQueue();
    expect(cubit.state.status, LoadStatus.success);
    repo.chunks.addError(StateError('permission'));
    await pumpEventQueue();
    expect(cubit.state.status, LoadStatus.failure);
    expect(repo.cancelled, 1);
    await cubit.load();
    expect(repo.watches, 2);
    await cubit.close();
  });

  test('the live page keeps looking while the newest canvas is frozen and finds the next week', () async {
    final PlaceCanvas frozen = PlaceCanvas(
      weekKey: '2027-W01',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2027, 1, 4),
      endsAt: DateTime(2027, 1, 11),
      finalPixels: 'i' * placePixelCount,
    );
    final _FakeRepo repo = _FakeRepo(frozen);
    final PlaceCubit cubit = PlaceCubit(
      repo,
      uid: 'u1',
      clock: () => now,
      recheckInterval: const Duration(milliseconds: 20),
    );
    await cubit.load();
    final List<LoadStatus> statuses = <LoadStatus>[];
    final StreamSubscription<PlaceState> sub = cubit.stream.listen((PlaceState s) => statuses.add(s.status));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(repo.latestCalls, greaterThan(1));
    expect(statuses, isNot(contains(LoadStatus.loading)));
    expect(statuses, isNot(contains(LoadStatus.loading)));
    repo.canvas = nextWeek();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(cubit.state.canvas?.weekKey, '2027-W02');
    expect(repo.watches, 1);
    await sub.cancel();
    await cubit.close();
  });

  test('the re-check of a frozen canvas is bounded and the final-wall route never re-checks', () async {
    final PlaceCanvas frozen = PlaceCanvas(
      weekKey: '2027-W01',
      status: PlaceStatus.frozen,
      startsAt: DateTime(2027, 1, 4),
      endsAt: DateTime(2027, 1, 11),
      finalPixels: 'i' * placePixelCount,
    );
    final _FakeRepo drops = _FakeRepo(frozen);
    final PlaceCubit wall = PlaceCubit(
      drops,
      uid: 'u1',
      frozenOnly: true,
      clock: () => now,
      recheckInterval: const Duration(milliseconds: 5),
    );
    await wall.load();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(drops.latestCalls, 0);
    await wall.close();

    final _FakeRepo live = _FakeRepo(frozen);
    final PlaceCubit cubit = PlaceCubit(
      live,
      uid: 'u1',
      clock: () => now,
      recheckInterval: const Duration(milliseconds: 2),
    );
    await cubit.load();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(live.latestCalls, 13);
    await cubit.close();
  });

  test('decodePlaceChunk applies the overlay and ignores bad values', () {
    final Uint8List chunk = decodePlaceChunk('bc', <String, Object?>{'0': 'x', '5': 'zz', '9999': 'c', 'q': 'c'});
    expect(chunk.length, placeChunkPixels);
    expect(chunk.sublist(0, 3), <int>[23, 2, 0]);
    expect(chunk[5], 0);
  });

  test('placeRgba dims every pixel outside the highlight', () {
    final Uint8List pixels = Uint8List(placePixelCount)..[1] = 4;
    final Uint8List rgba = placeRgba(pixels, highlight: <int>{1});
    expect(rgba.sublist(4, 8), <int>[0x11, 0x12, 0x14, 0xFF]);
    expect(rgba.sublist(0, 4), <int>[(255 + 384) ~/ 4, (255 + 384) ~/ 4, (255 + 384) ~/ 4, 0xFF]);
  });

  testWidgets('a tap on the canvas picks the pixel under the finger', (WidgetTester tester) async {
    ({int x, int y})? tapped;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 390,
            child: PlaceCanvasView(
              pixels: Uint8List(placePixelCount),
              onTapPixel: (int x, int y) => tapped = (x: x, y: y),
            ),
          ),
        ),
      ),
    );
    // 180 px wide over 90 columns: each pixel is 2 x 2.
    final Offset origin = tester.getTopLeft(find.byType(CustomPaint).last);
    await tester.tapAt(origin + const Offset(21, 7));
    expect(tapped, (x: 10, y: 3));
  });

  testWidgets('an area drag starts at the pixel where the finger went down', (WidgetTester tester) async {
    PlaceArea? area;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 390,
            child: PlaceCanvasView(
              pixels: Uint8List(placePixelCount),
              selectingArea: true,
              onArea: (PlaceArea a) => area = a,
            ),
          ),
        ),
      ),
    );
    final Offset origin = tester.getTopLeft(find.byType(CustomPaint).last);
    // Each pixel is 2 x 2: the drag goes down at pixel (5, 5) and ends at pixel (30, 30).
    await tester.timedDragFrom(origin + const Offset(11, 11), const Offset(50, 50), const Duration(milliseconds: 300));
    expect(area, (x0: 5, y0: 5, x1: 30, y1: 30));
  });
}
