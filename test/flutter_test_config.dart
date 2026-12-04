import 'dart:async';

import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/wrapped/wrapped_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the season clock after the seasons, so the home carousel does not change with the real date.
/// Closes the Wrapped window for the same reason. A test that needs Wrapped sets its own window.
/// Both are set again before each test, so a tearDown that moves them cannot leak into the next test.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  _pinClocks();
  setUp(_pinClocks);
  await testMain();
}

void _pinClocks() {
  seasonClock = () => DateTime(2027, 2);
  WrappedConfig.override = (enabled: false, start: WrappedConfig.defaultStart, end: WrappedConfig.defaultEnd);
}
