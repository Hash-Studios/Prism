import 'dart:async';

import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/wrapped/wrapped_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the season clock after the seasons, so the home carousel does not change with the real date.
/// Wrapped reads the real date, so it is closed by default. A test that needs it sets its own override.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  seasonClock = () => DateTime(2027, 2);
  setUp(
    () => WrappedConfig.override = (enabled: false, start: WrappedConfig.defaultStart, end: WrappedConfig.defaultEnd),
  );
  await testMain();
}
