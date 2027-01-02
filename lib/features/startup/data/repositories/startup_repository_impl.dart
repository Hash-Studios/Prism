import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/monitoring/field_diagnostics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/personalization/ranking_rules.dart';
import 'package:Prism/core/purchases/meta_ads_flag.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/startup/remote_config_values.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/data/notifications/notifications.dart';
import 'package:Prism/features/ads/data/ad_experiment_config.dart';
import 'package:Prism/features/ads/data/ad_experiment_service.dart';
import 'package:Prism/features/coin_packs/domain/coin_packs_flag.dart';
import 'package:Prism/features/creator_walls/domain/creator_walls_flag.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/in_app_notifications/biz/bloc/in_app_notifications_bloc.j.dart';
import 'package:Prism/features/ios_shortcuts/data/ios_shortcuts_support.dart';
import 'package:Prism/features/onboarding_v2/src/utils/onboarding_v2_config.dart';
import 'package:Prism/features/startup/domain/entities/startup_config_entity.dart';
import 'package:Prism/features/startup/domain/repositories/startup_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

const Duration remoteConfigFetchBudget = Duration(seconds: 3);

/// A successful fetch newer than this is fresh enough that the splash does not wait for the next one.
const Duration remoteConfigFreshFor = Duration(hours: 24);

/// Release builds throttle Remote Config fetches to once per 12 hours.
const Duration remoteConfigReleaseMinimumFetchInterval = Duration(hours: 12);

/// Applies cached values at once and always starts a background fetch; the SDK's minimum fetch interval decides
/// whether it touches the network. The splash skips the wait while the last fetch is fresh. Otherwise it waits at most
/// [fetchBudget] for fresh values; a slow fetch keeps running and activates on its own.
@visibleForTesting
Future<RemoteConfigStatusValue> prepareRemoteConfig(
  FirebaseRemoteConfig remoteConfig, {
  required bool release,
  Duration fetchBudget = remoteConfigFetchBudget,
  DateTime Function() now = DateTime.now,
}) async {
  await remoteConfig.setConfigSettings(
    RemoteConfigSettings(
      fetchTimeout: remoteConfigFetchBudget,
      minimumFetchInterval: release ? remoteConfigReleaseMinimumFetchInterval : Duration.zero,
    ),
  );
  await remoteConfig.setDefaults(<String, dynamic>{
    'topImageLink': defaultTopImageLink,
    // Empty marks missing Remote Config copy; the feed supplies its localized default.
    'bannerText': defaultBannerText,
    'bannerTextOn': defaultBannerTextOn.toString(),
    'bannerURL': defaultBannerUrl,
    'obsoleteVersion': defaultObsoleteAppVersion,
    'premiumCollections': defaultPremiumCollections.toString(),
    'verifiedUsers': defaultVerifiedUsers.toString(),
    'ai_enabled': defaultAiEnabled,
    'ai_rollout_percent': defaultAiRolloutPercent,
    'ai_submit_enabled': defaultAiSubmitEnabled,
    'ai_variations_enabled': defaultAiVariationsEnabled,
    'use_rc_paywalls': defaultUseRcPaywalls,
    'onboarding_v2_enabled': defaultOnboardingV2Enabled,
    'min_build_android': defaultMinStoreBuild,
    'min_build_ios': defaultMinStoreBuild,
    'store_update_blocking': defaultStoreUpdateBlocking,
    OnboardingV2Config.remoteConfigStarterPackKey: defaultOnboardingStarterPack,
    personalizedInterestsRemoteConfigKey: defaultPersonalizedInterestsJson,
    AdExperimentConfig.remoteConfigKey: '{}',
    iosShortcutLinkRemoteConfigKey: '',
    FieldDiagnostics.sampleRateKey: FieldDiagnostics.defaultSampleRate,
    RankingRules.remoteConfigKey: RankingRules.defaultEnabled,
    CreatorWallsFlag.remoteConfigKey: CreatorWallsFlag.defaultEnabled,
    CoinPacksFlag.remoteConfigKey: CoinPacksFlag.defaultEnabled,
    MetaAdsFlag.remoteConfigKey: MetaAdsFlag.defaultEnabled,
  });
  try {
    await remoteConfig.activate();
  } catch (error) {
    logger.w('Remote Config activate failed; using defaults.', tag: 'StartupRepository', error: error);
  }
  FieldDiagnostics.configureSampling(remoteConfig.getDouble(FieldDiagnostics.sampleRateKey));
  final bool fresh =
      remoteConfig.lastFetchStatus == RemoteConfigFetchStatus.success &&
      now().difference(remoteConfig.lastFetchTime) < remoteConfigFreshFor;
  final Future<bool> fetch = remoteConfig.fetchAndActivate();
  unawaited(fetch.then<void>((_) {}, onError: (Object _) {}));
  HomeFit.notifyOnActivation(fetch);
  MetaAdsFlag.notifyOnActivation(fetch);
  if (fresh) return RemoteConfigStatusValue.fresh;
  try {
    await fetch.timeout(fetchBudget);
    return RemoteConfigStatusValue.fetched;
  } on TimeoutException catch (error) {
    logger.w('Remote Config fetch timed out; using cached values.', tag: 'StartupRepository', error: error);
    return RemoteConfigStatusValue.timeout;
  } catch (error) {
    // Offline, throttled or slow: keep the defaults and last activated values instead of failing startup.
    logger.w('Remote Config fetch failed; using cached values.', tag: 'StartupRepository', error: error);
    return RemoteConfigStatusValue.fetchFailed;
  }
}

/// The activated remote value when it has text, else the cached version, else the hardcoded minimum.
String resolveObsoleteVersion(String? remote, String cached) {
  final String trimmedRemote = remote?.trim() ?? '';
  if (trimmedRemote.isNotEmpty) return trimmedRemote;
  return cached.isEmpty ? defaultObsoleteAppVersion : cached;
}

@LazySingleton(as: StartupRepository)
class StartupRepositoryImpl implements StartupRepository {
  // FirebaseRemoteConfig is intentionally NOT injected via the constructor.
  // Accessing FirebaseRemoteConfig.instance requires Firebase to be initialized,
  // which happens in the background after runApp(). Injecting it here would cause
  // the DI factory to call Firebase.instance before Firebase is ready.
  // Instead, it is accessed lazily inside bootstrap() after awaiting FirebaseInit.readyFuture.

  static bool? lastFirebaseReady;
  static RemoteConfigStatusValue? lastRemoteConfigStatus;

  /// Set while [bootstrap] runs, and completes when it ends. Onboarding can open before that, so what it reads from
  /// Remote Config waits here.
  static Future<void>? bootstrapping;

  static final Completer<void> _firstBootstrap = Completer<void>();

  /// Completes when the first [bootstrap] ended, so Remote Config has its values, or its defaults after a failure.
  static Future<void> get firstBootstrapEnded => _firstBootstrap.future;

  StartupConfigEntity? _currentConfig;

  @override
  StartupConfigEntity? get currentConfig => _currentConfig;

  List<String> _parseStringList(String raw) {
    final String normalized = raw.replaceAll(RegExp(r'["\[\]]'), '');
    if (normalized.trim().isEmpty) {
      return <String>[];
    }
    return normalized.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(growable: false);
  }

  @override
  Future<Result<StartupConfigEntity>> bootstrap() {
    final Future<Result<StartupConfigEntity>> result = _bootstrap();
    late final Future<void> pending;
    pending = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(bootstrapping, pending)) bootstrapping = null;
      if (!_firstBootstrap.isCompleted) _firstBootstrap.complete();
    });
    bootstrapping = pending;
    return result;
  }

  Future<Result<StartupConfigEntity>> _bootstrap() async {
    // Wait for Firebase (started in background from main()) before touching RemoteConfig.
    final bool firebaseReady = await FirebaseInit.waitUntilReady();
    lastFirebaseReady = firebaseReady;

    final FirebaseRemoteConfig? remoteConfig = firebaseReady ? FirebaseInit.remoteConfigIfInitialized : null;

    // Home never reads economy config, so the splash does not wait for it.
    if (firebaseReady) {
      unawaited(EconomyConfig.load());
    } else {
      unawaited(
        FirebaseInit.readyFuture.then<void>((bool becameReady) {
          if (becameReady) return EconomyConfig.load();
        }),
      );
    }

    try {
      if (remoteConfig != null) {
        try {
          lastRemoteConfigStatus = await PerformanceProbe.measure(
            'startup',
            'remote_config',
            () => prepareRemoteConfig(remoteConfig, release: kReleaseMode).timeout(remoteConfigFetchBudget),
          );
        } on TimeoutException {
          lastRemoteConfigStatus = RemoteConfigStatusValue.timeout;
          logger.w('Remote Config preparation timed out; using locally activated values.', tag: 'StartupRepository');
        } catch (error) {
          lastRemoteConfigStatus = RemoteConfigStatusValue.fetchFailed;
          logger.w('Remote Config preparation failed; using local defaults.', tag: 'StartupRepository', error: error);
        }
      } else {
        lastRemoteConfigStatus = RemoteConfigStatusValue.fetchFailed;
        logger.w('Firebase not ready; using hardcoded default config values.', tag: 'StartupRepository');
      }

      final topImageLink = remoteConfig.stringOr('topImageLink', defaultTopImageLink);
      final bannerText = remoteConfig.stringOr('bannerText', defaultBannerText);
      final bannerTextOn = parseRemoteBool(
        remoteConfig.stringOr('bannerTextOn', defaultBannerTextOn.toString()),
        fallback: defaultBannerTextOn,
      );
      final bannerUrl = remoteConfig.stringOr('bannerURL', defaultBannerUrl);
      final SettingsLocalDataSource? settings = getIt.isRegistered<SettingsLocalDataSource>()
          ? getIt<SettingsLocalDataSource>()
          : null;
      final String cachedObsolete =
          settings?.get<String>(PersistenceKeys.obsoleteAppVersion, defaultValue: '').trim() ?? '';
      final String remoteObsolete = remoteConfig.stringOr('obsoleteVersion', '').trim();
      final obsoleteVersion = resolveObsoleteVersion(remoteObsolete, cachedObsolete);
      final verifiedUsers = _parseStringList(remoteConfig.stringOr('verifiedUsers', defaultVerifiedUsers.toString()));
      final premiumCollections = _parseStringList(
        remoteConfig.stringOr('premiumCollections', defaultPremiumCollections.toString()),
      );
      final aiEnabled = remoteConfig.boolOr('ai_enabled', defaultAiEnabled);
      final aiRolloutPercent = remoteConfig.intOr('ai_rollout_percent', defaultAiRolloutPercent).clamp(0, 100);
      final aiSubmitEnabled = remoteConfig.boolOr('ai_submit_enabled', defaultAiSubmitEnabled);
      final aiVariationsEnabled = remoteConfig.boolOr('ai_variations_enabled', defaultAiVariationsEnabled);
      final useRcPaywalls = remoteConfig.boolOr('use_rc_paywalls', defaultUseRcPaywalls);
      final onboardingV2Enabled = remoteConfig.boolOr('onboarding_v2_enabled', defaultOnboardingV2Enabled);
      AdExperimentService.instance.applyConfig(remoteConfig.stringOr(AdExperimentConfig.remoteConfigKey, '{}'));
      unawaited(AdExperimentService.instance.start());
      final String minBuildKey = defaultTargetPlatform == TargetPlatform.iOS ? 'min_build_ios' : 'min_build_android';
      final minStoreBuild = remoteConfig.intOr(minBuildKey, defaultMinStoreBuild);
      final storeUpdateBlocking = remoteConfig.boolOr('store_update_blocking', defaultStoreUpdateBlocking);

      final entity = StartupConfigEntity(
        topImageLink: topImageLink,
        bannerText: bannerText,
        bannerTextOn: bannerTextOn,
        bannerUrl: bannerUrl,
        obsoleteAppVersion: obsoleteVersion,
        verifiedUsers: verifiedUsers,
        premiumCollections: premiumCollections,
        aiEnabled: aiEnabled,
        aiRolloutPercent: aiRolloutPercent,
        aiSubmitEnabled: aiSubmitEnabled,
        aiVariationsEnabled: aiVariationsEnabled,
        useRcPaywalls: useRcPaywalls,
        onboardingV2Enabled: onboardingV2Enabled,
        minStoreBuild: minStoreBuild,
        storeUpdateBlocking: storeUpdateBlocking,
      );

      _currentConfig = entity;
      if (remoteObsolete.isNotEmpty && settings != null) {
        unawaited(settings.set(PersistenceKeys.obsoleteAppVersion, obsoleteVersion));
      }

      unawaited(syncInAppNotificationsFromRemote());
      if (getIt.isRegistered<InAppNotificationsBloc>()) {
        getIt<InAppNotificationsBloc>().add(const InAppNotificationsEvent.localReloadRequested());
      }

      return Result.success(entity);
    } catch (error) {
      return Result.error(ServerFailure('Startup bootstrap failed: $error'));
    }
  }
}
