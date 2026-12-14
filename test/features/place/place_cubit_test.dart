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
  _FakeRepo(this.canvas);

  PlaceCanvas? canvas;
  final StreamController<Map<int, Uint8List>> chunks = StreamController<Map<int, Uint8List>>();
  final List<({int x, int y, int colour})> placed = <({int x, int y, int colour})>[];
  PlaceResult answer = PlacePlaced(DateTime(2027, 1, 4, 12, 3), const Duration(minutes: 3));
  int watches = 0;
  DateTime? next;

  @override
  Future<PlaceCanvas?> latest() async => canvas;

  @override
  Stream<Map<int, Uint8List>> watchChunks(String weekKey) {
    watches++;
    return chunks.stream;
  }

  @override
  Future<DateTime?> nextAt(String weekKey, String uid) async => next;

  @override
  Future<PlaceResult> place({required int x, required int y, required int colour, required String requestId}) async {
    placed.add((x: x, y: y, colour: colour));
    return answer;
  }

  @override
  Future<List<int>> findMyPixels(String weekKey) async => <int>[0, 91];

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
}
