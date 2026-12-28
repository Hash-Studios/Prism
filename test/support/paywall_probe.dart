import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:flutter_test/flutter_test.dart';

import 'in_memory_local_store.dart';

/// Makes the first-wallpaper paywall due and returns the sources that open it. The user must be signed in without Pro.
Future<List<String>> armPaywallProbe() async {
  if (!getIt.isRegistered<SettingsLocalDataSource>()) {
    getIt.registerSingleton<SettingsLocalDataSource>(SettingsLocalDataSource(InMemoryLocalStore()));
    addTearDown(() async {
      if (getIt.isRegistered<SettingsLocalDataSource>()) await getIt.unregister<SettingsLocalDataSource>();
    });
  }
  FirstWallpaperPaywall.resetSession();
  await FirstWallpaperPaywall.arm(getIt<SettingsLocalDataSource>());
  final List<String> opened = <String>[];
  FirstWallpaperPaywall.presentOverride = (_, source) async {
    opened.add(source);
    return PaywallResultValue.cancelled;
  };
  addTearDown(() {
    FirstWallpaperPaywall.presentOverride = null;
    FirstWallpaperPaywall.resetSession();
  });
  return opened;
}
