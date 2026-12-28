import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Makes the store offer its review card, and returns the calls it gets. Without it the store says that no card is
/// available, so a test that expects no card passes whatever the code does.
List<String> mockStoreReview(WidgetTester tester) {
  const MethodChannel channel = MethodChannel('dev.britannio.in_app_review');
  final List<String> calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (MethodCall call) async {
    calls.add(call.method);
    return call.method == 'isAvailable' ? true : null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return calls;
}
