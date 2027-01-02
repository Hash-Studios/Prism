import 'dart:async';

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/first_48h_ritual/data/android_widget_pin_channel.dart';
import 'package:Prism/features/first_48h_ritual/data/first_48h_ritual_store.dart';
import 'package:Prism/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/features/first_48h_ritual/first_48h_ritual_config.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoDrops extends Fake implements RitualDropCandidateProvider {
  _NoDrops(this.gate);

  final Completer<void>? gate;

  @override
  Future<RitualDropPreview?> prepareDrop({
    required int ritualDay,
    required DateTime unlockAtUtc,
    required List<String> tasteTags,
    required String fallbackStyleLabel,
    Set<String> excludeWallpaperIds = const <String>{},
  }) async {
    await gate?.future;
    return null;
  }
}

/// Turns the ritual on for an install of [installAge], with no drop to show after the setup card. [dropGate] holds the
/// first save open, as a slow network does.
First48hRitualCubit registerRitualProbe(
  SettingsLocalDataSource settings, {
  Duration installAge = Duration.zero,
  Completer<void>? dropGate,
}) {
  final DateTime installedAt = DateTime.now().subtract(installAge);
  final First48hRitualCubit cubit = First48hRitualCubit(
    First48hRitualStore(settings),
    _NoDrops(dropGate),
    installedAt: () => installedAt,
  );
  First48hRitualConfig.enabledOverride = true;
  AndroidWidgetPinChannel.canPinOverride = () async => false;
  getIt.registerSingleton<First48hRitualCubit>(cubit);
  addTearDown(() async {
    First48hRitualConfig.resetOverrides();
    AndroidWidgetPinChannel.canPinOverride = null;
    if (getIt.isRegistered<First48hRitualCubit>()) await getIt.unregister<First48hRitualCubit>();
    await cubit.close();
  });
  return cubit;
}
