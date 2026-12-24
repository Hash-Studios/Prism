import 'package:Prism/core/widgets/prism_sheet/prism_sheet_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens a real Prism sheet over [page] for one second of wall-clock time, then closes it. Returns the milliseconds
/// the sheet covered the page, which the page's dwell must leave out.
Future<int> coverWithSheet(WidgetTester tester, Finder page) async {
  final BuildContext context = tester.element(page);
  final NavigatorState navigator = Navigator.of(context);
  final Future<void> closed = showPrismSheet<void>(context, builder: (_) => const SizedBox(height: 100));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final Stopwatch covered = Stopwatch()..start();
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  covered.stop();
  navigator.pop();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await closed;
  return covered.elapsedMilliseconds;
}

/// [dwellMs] leaves out [coveredMs] of the [total] time the test took. The slack is for rounding.
void expectDwellExcludes(int? dwellMs, {required int coveredMs, required Stopwatch total}) {
  expect(dwellMs, isNotNull);
  expect(dwellMs, lessThanOrEqualTo(total.elapsedMilliseconds - coveredMs + 5));
}
