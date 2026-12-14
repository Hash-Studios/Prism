import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/place/views/widgets/place_drops_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoFirestore extends Fake implements FirestoreClient {}

class _RecordingPlaceRepository extends PlaceRepository {
  _RecordingPlaceRepository()
    : super.withCaller(_NoFirestore(), (String name, Map<String, Object?> data) async => null);

  int latestCalls = 0;

  @override
  Future<PlaceCanvas?> latest() async {
    latestCalls++;
    return null;
  }
}

void main() {
  late _RecordingPlaceRepository repository;

  setUp(() async {
    await getIt.reset();
    repository = _RecordingPlaceRepository();
    getIt.registerSingleton<PlaceRepository>(repository);
  });

  tearDown(() async {
    PlaceConfig.override = null;
    await getIt.reset();
  });

  testWidgets('with the flag off, the section shows nothing and never reads the canvas', (tester) async {
    PlaceConfig.override = false;

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PlaceDropsSection())));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(PlaceDropsSection),
        matching: find.byWidgetPredicate((Widget w) => w is SizedBox && w.width == null && w.height == null),
      ),
      findsOneWidget,
    );
    expect(repository.latestCalls, 0);
  });
}
