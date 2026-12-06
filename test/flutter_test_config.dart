import 'dart:async';

import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/wrapped/wrapped_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the season clock after the seasons, so the home carousel does not change with the real date.
/// Wrapped starts closed for the same reason; a test that needs it sets [WrappedConfig.override] itself.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  seasonClock = () => DateTime(2027, 2);
  setUp(() => WrappedConfig.override = (enabled: false, start: DateTime(2026, 12), end: DateTime(2027, 1, 15)));
  await testMain();
}
