import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/place/views/widgets/place_drops_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/a11y_guidelines.dart';

class _FakePlaceFirestore extends Fake implements FirestoreClient {
  List<(String, Map<String, dynamic>)> canvases = const <(String, Map<String, dynamic>)>[];
  int queryCalls = 0;
  List<Completer<void>> gates = <Completer<void>>[];

  @override
  Future<List<T>> query<T>(FirestoreQuerySpec spec, T Function(Map<String, dynamic> data, String docId) map) async {
    final int call = queryCalls++;
    if (call < gates.length) await gates[call].future;
    final int take = spec.limit ?? canvases.length;
    final Iterable<(String, Map<String, dynamic>)> rows = canvases.where(
      ((String, Map<String, dynamic>) row) => spec.filters.every((FirestoreFilter f) => row.$2[f.field] == f.value),
    );
    return rows.take(take).map(((String, Map<String, dynamic>) row) => map(row.$2, row.$1)).toList();
  }
}

void main() {
  late _FakePlaceFirestore firestore;
  late PlaceRepository repository;

  setUp(() async {
    await getIt.reset();
    firestore = _FakePlaceFirestore();
    repository = PlaceRepository.withCaller(firestore, (String name, Map<String, Object?> data) async => null);
    getIt.registerSingleton<PlaceRepository>(repository);
  });

  tearDown(() async {
    PlaceConfig.override = null;
    await getIt.reset();
  });

  testWidgets('with the flag off, the section shows nothing and never reads the canvas', (tester) async {
    PlaceConfig.override = false;

    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(PlaceDropsSection),
        matching: find.byWidgetPredicate((Widget w) => w is SizedBox && w.width == 0 && w.height == 0),
      ),
      findsOneWidget,
    );
    expect(firestore.queryCalls, 0);
  });

  testWidgets('shows the frozen final wall even after the next week opens', (tester) async {
    PlaceConfig.override = true;
    firestore.canvases = <(String, Map<String, dynamic>)>[
      ('2027-W02', <String, dynamic>{'status': 'open', 'startsAt': 2000, 'endsAt': 3000}),
      (
        '2027-W01',
        <String, dynamic>{
          'status': 'frozen',
          'startsAt': 1000,
          'endsAt': 2000,
          'thumbUrl': 'https://img.test/place/2027-W01/thumb.png',
          'wallUrl': 'https://img.test/place/2027-W01/wall.png',
          'contributors': 12,
          'placements': 45,
        },
      ),
    ];

    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pumpAndSettle();

    expect(find.textContaining('12'), findsOneWidget);
    expect(find.textContaining('45'), findsOneWidget);
  });

  testWidgets('coming back to the app reads the final wall again', (tester) async {
    PlaceConfig.override = true;
    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pumpAndSettle();
    expect(firestore.queryCalls, 1);
    expect(find.textContaining('12'), findsNothing);

    firestore.canvases = <(String, Map<String, dynamic>)>[
      (
        '2027-W01',
        <String, dynamic>{
          'status': 'frozen',
          'startsAt': 1000,
          'endsAt': 2000,
          'thumbUrl': 'https://img.test/place/2027-W01/thumb.png',
          'wallUrl': 'https://img.test/place/2027-W01/wall.png',
          'contributors': 12,
          'placements': 45,
        },
      ),
    ];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(firestore.queryCalls, 2);
    expect(find.textContaining('12'), findsOneWidget);
  });

  testWidgets('a wall that is taken down goes away on the next resume', (tester) async {
    PlaceConfig.override = true;
    Map<String, dynamic> wall(String status) => <String, dynamic>{
      'status': status,
      'startsAt': 1000,
      'endsAt': 2000,
      'thumbUrl': 'https://img.test/place/2027-W01/thumb.png',
      'wallUrl': 'https://img.test/place/2027-W01/wall.png',
      'contributors': 12,
      'placements': 45,
    };
    firestore.canvases = <(String, Map<String, dynamic>)>[('2027-W01', wall('frozen'))];
    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pumpAndSettle();
    expect(find.textContaining('12'), findsOneWidget);

    firestore.canvases = <(String, Map<String, dynamic>)>[('2027-W01', wall('removed'))];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('12'), findsNothing);
  });

  testWidgets('a flag that turns on after mount loads on the next resume', (tester) async {
    PlaceConfig.override = false;
    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pumpAndSettle();
    expect(firestore.queryCalls, 0);

    PlaceConfig.override = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(firestore.queryCalls, 1);
  });

  testWidgets('with the flag off, coming back to the app still reads nothing', (tester) async {
    PlaceConfig.override = false;
    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(firestore.queryCalls, 0);
  });

  testWidgets('hides a frozen canvas that had zero placements', (tester) async {
    PlaceConfig.override = true;
    firestore.canvases = <(String, Map<String, dynamic>)>[
      (
        '2027-W01',
        <String, dynamic>{
          'status': 'frozen',
          'startsAt': 1000,
          'endsAt': 2000,
          'thumbUrl': 'https://img.test/place/2027-W01/thumb.png',
          'wallUrl': 'https://img.test/place/2027-W01/wall.png',
          'contributors': 0,
          'placements': 0,
        },
      ),
    ];

    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(PlaceDropsSection),
        matching: find.byWidgetPredicate((Widget w) => w is SizedBox && w.width == 0 && w.height == 0),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a slow earlier read cannot overwrite a newer result', (tester) async {
    PlaceConfig.override = true;
    Map<String, dynamic> wall(int contributors) => <String, dynamic>{
      'status': 'frozen',
      'startsAt': 1000,
      'endsAt': 2000,
      'thumbUrl': 'https://img.test/place/2027-W01/thumb.png',
      'wallUrl': 'https://img.test/place/2027-W01/wall.png',
      'contributors': contributors,
      'placements': 45,
    };
    final Completer<void> first = Completer<void>();
    final Completer<void> second = Completer<void>();
    firestore.gates = <Completer<void>>[first, second];
    // Both reads return the canvas as it is when they finish, so the older one finishes with the older data.
    firestore.canvases = <(String, Map<String, dynamic>)>[('2027-W01', wall(12))];
    await tester.pumpWidget(a11yApp(const Scaffold(body: PlaceDropsSection())));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(firestore.queryCalls, 2);

    // The newer read finishes first and shows 13; the older one, finishing last, must not put 12 back.
    firestore.canvases = <(String, Map<String, dynamic>)>[('2027-W01', wall(13))];
    second.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('13'), findsOneWidget);
    firestore.canvases = <(String, Map<String, dynamic>)>[('2027-W01', wall(12))];
    first.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('13'), findsOneWidget);
    expect(find.textContaining('12'), findsNothing);
  });
}
