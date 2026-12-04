import 'dart:async';

import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/wrapped/wrapped_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the season clock after the seasons, so the home carousel does not change with the real date.
/// Closes the Wrapped window before each test for the same reason. A test that needs Wrapped sets its own window.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  seasonClock = () => DateTime(2027, 2);
  setUp(() {
    WrappedConfig.override = (enabled: false, start: WrappedConfig.defaultStart, end: WrappedConfig.defaultEnd);
  });
  await testMain();
}
