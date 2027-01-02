import 'dart:convert';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/notifications_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/platform/quick_tile_config_service.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/platform/widget_channel.dart';
import 'package:Prism/core/purchases/upload_quota.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/data/notifications/notification_tombstones.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/auto_rotate/data/repositories/auto_rotate_repository_impl.dart';
import 'package:Prism/features/creator_directory/data/creator_directory_repository_impl.dart';
import 'package:Prism/features/creator_directory/domain/creator_directory_repository.dart';
import 'package:Prism/features/draw/data/repositories/draw_repository_impl.dart';
import 'package:Prism/features/favourite_walls/data/guest_favourites_store.dart';
import 'package:Prism/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart';
import 'package:Prism/features/folders/data/repositories/folders_repository_impl.dart';
import 'package:Prism/features/folders/domain/repositories/folders_repository.dart';
import 'package:Prism/features/ios_shortcuts/data/native_asset_paths_store.dart';
import 'package:Prism/features/ios_shortcuts/data/shortcuts_favourites_store.dart';
import 'package:Prism/features/ios_shortcuts/data/shortcuts_folders_store.dart';
import 'package:Prism/features/leaderboard/data/repositories/leaderboard_repository_impl.dart';
import 'package:Prism/features/onboarding_v2/src/data/starter_follows.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:Prism/features/wallpaper_detail/data/downloaded_wall_index.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_upload/data/last_submission_defaults_store.dart';
import 'package:Prism/features/wallpaper_upload/data/upload_draft_store.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef LocalClearStep = ({String name, Future<void> Function(String userId) run});

class LocalAccountDataCleaner {
  LocalAccountDataCleaner({List<LocalClearStep>? steps}) : _steps = steps ?? _defaultSteps();

  final List<LocalClearStep> _steps;

  /// Clears the data stored under [userId].
  Future<void> clearForUser(String userId) async {
    for (final LocalClearStep step in _steps) {
      await _run(step, userId);
    }
  }

  /// Clears the stores that name no owner. They belong to whoever uses the app now, so call this before the sign-out.
  /// It stops as soon as [userId] is no longer signed in.
  static Future<void> clearSharedForUser(String userId) async {
    if (!isSignedIn(userId)) return;
    WallpaperService.invalidatePendingHistoryWrites();
    for (final LocalClearStep step in _sharedSteps()) {
      if (!isSignedIn(userId)) return;
      await _run(step, userId);
    }
  }

  static bool isSignedIn(String userId) => app_state.prismUser.loggedIn && app_state.prismUser.id == userId;

  static Future<void> _run(LocalClearStep step, String userId) async {
    try {
      await step.run(userId);
    } catch (error, stackTrace) {
      logger.w('Clearing ${step.name} after account deletion failed.', error: error, stackTrace: stackTrace);
    }
  }

  static List<LocalClearStep> _sharedSteps() => <LocalClearStep>[
    (name: 'guest favourites', run: (_) => getIt<GuestFavouritesStore>().clear()),
    (name: 'wallpaper history', run: (_) => getIt<WallpaperHistoryStore>().clear()),
    (name: 'recently viewed', run: (_) => getIt<RecentlyViewedStore>().clear()),
    (name: 'synced history copy', run: (_) => getIt<SyncedHistoryStore>().clearLocal()),
  ];

  /// Leaves the widget alone when another account signed in before the deleted account's cleanup ran.
  @visibleForTesting
  static Future<void> clearWidgetStreakForUser(String userId) async {
    if (app_state.prismUser.loggedIn && app_state.prismUser.id != userId) return;
    await WidgetChannel.clearStreak();
  }

  static List<LocalClearStep> _defaultSteps() => <LocalClearStep>[
    (
      name: 'Firestore memory cache',
      run: (_) async {
        if (getIt.isRegistered<FirestoreClient>()) getIt<FirestoreClient>().invalidateQueryCache();
      },
    ),
    (name: 'private economy', run: CoinsService.instance.clearForUser),
    (name: 'draw ticket snapshots', run: DrawRepositoryImpl.clearForUser),
    (name: 'friend leaderboard snapshots', run: LeaderboardRepositoryImpl.clearForUser),
    (
      name: 'auto-rotate pass record',
      run: (String userId) =>
          AutoRotateRepositoryImpl.clearPassRecordForUser(settings: getIt<SettingsLocalDataSource>(), ownerId: userId),
    ),
    (
      name: 'onboarding starter follows',
      run: (String userId) async {
        if (getIt.isRegistered<SettingsLocalDataSource>()) {
          await StarterFollows.clearForUser(getIt<SettingsLocalDataSource>(), userId);
        }
      },
    ),
    (
      name: 'first 48h ritual state',
      run: (_) async {
        if (getIt.isRegistered<First48hRitualCubit>()) {
          await getIt<First48hRitualCubit>().reset();
        }
      },
    ),
    (name: 'favourites', run: (String userId) => getIt<FavoritesLocalDataSource>().clearUser(userId)),
    (name: 'iOS favourites mirror', run: ShortcutsFavouritesStore.clearForUser),
    (name: 'iOS folders mirror', run: ShortcutsFoldersStore.clearForUser),
    (name: 'iOS day and night snapshot', run: clearDayNightSnapshotForUser),
    (name: 'iOS widget streak', run: clearWidgetStreakForUser),
    (name: 'native favourites paths', run: NativeAssetPathsStore.clearForUser),
    (name: 'Android favourites mirror', run: _clearAndroidFavouritesForUser),
    (name: 'downloaded wallpaper index', run: (String userId) => getIt<DownloadedWallIndex>().clearOwner(userId)),
    (name: 'feed cache', run: (_) => getIt<FeedCacheLocalDataSource>().clearAllFeedCaches()),
    (
      name: 'user blocks',
      run: (String userId) async {
        if (getIt.isRegistered<UserBlockRepository>()) {
          await getIt<UserBlockRepository>().clearForUser(userId);
        } else {
          await _clearOwnerRecords('user_blocks', userId);
        }
      },
    ),
    (
      name: 'public profile snapshots',
      run: (String userId) async {
        if (getIt.isRegistered<PublicProfileRepository>()) {
          await getIt<PublicProfileRepository>().clearForUser(userId);
        } else {
          await _clearOwnerRecords('public_profiles', userId);
        }
      },
    ),
    (
      name: 'creator directory snapshots',
      run: (String userId) async {
        if (!getIt.isRegistered<CreatorDirectoryRepository>()) return;
        final CreatorDirectoryRepository directory = getIt<CreatorDirectoryRepository>();
        if (directory is CreatorDirectoryRepositoryImpl) await directory.clearForUser(userId);
      },
    ),
    for (final String store in _savedScreenStores)
      (name: store, run: (String userId) => _clearSavedScreens(store, userId)),
    (name: 'notification inbox', run: (String userId) => getIt<NotificationsLocalDataSource>().clearForUser(userId)),
    (name: 'notification tombstones', run: (String userId) => getIt<NotificationTombstones>().clearForUser(userId)),
    (name: 'upload drafts', run: (String userId) => UploadDraftStore().clearForUser(userId)),
    (name: 'upload quota operations', run: UploadQuota.clearOperationsForUser),
    (name: 'last upload details', run: (String userId) => LastSubmissionDefaultsStore().clearForUser(userId)),
    (name: 'AI history and prompts', run: (String userId) => getIt<AiGenerationRepositoryImpl>().clearForUser(userId)),
  ];

  @visibleForTesting
  static Future<void> clearDayNightSnapshotForUser(String userId) async {
    final String owner = userId.trim();
    if (owner.isEmpty) return;
    final SettingsLocalDataSource? settings = getIt.isRegistered<SettingsLocalDataSource>()
        ? getIt<SettingsLocalDataSource>()
        : null;
    String? currentPairOwner() {
      String? rawPair;
      try {
        rawPair = settings?.get<String?>('dayNight.pair');
      } on Object {
        // An unreadable owner record cannot prove that another account owns the snapshot.
      }
      if (rawPair == null) return null;
      try {
        final Object? decoded = jsonDecode(rawPair);
        return decoded is Map && decoded['ownerId'] is String ? decoded['ownerId'] as String : null;
      } on FormatException {
        return null;
      }
    }

    bool belongsToDeletedOwner() {
      final String activeOwner = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
      final String? pairOwner = currentPairOwner();
      return (activeOwner.isEmpty || activeOwner == owner) && (pairOwner == null || pairOwner == owner);
    }

    if (!belongsToDeletedOwner()) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!belongsToDeletedOwner()) return;
    await prefs.remove('shortcuts.day_night');
    if (!belongsToDeletedOwner()) return;
    if (currentPairOwner() == owner) await settings!.delete('dayNight.pair');
    if (!belongsToDeletedOwner()) return;
    await NativeAssetPathsStore.replaceGroup('daynight', const <String, String>{});
  }

  static const List<String> _savedScreenStores = <String>[
    'folders_snapshots',
    'public_folders_snapshots',
    'wall_requests_snapshots',
    'weekly_challenges_snapshots',
  ];

  /// Their keys name the owner second, such as `items:<userId>:<folderId>` or `tab:<userId>|<tab>`.
  static Future<void> _clearSavedScreens(String storeName, String userId) async {
    final String owner = userId.trim();
    if (owner.isEmpty) return;
    if (storeName == 'folders_snapshots' && getIt.isRegistered<FoldersRepository>()) {
      if (getIt<FoldersRepository>() case final FoldersRepositoryImpl repository) {
        await repository.clearCachedForUser(owner);
        return;
      }
    }
    final DurableJsonStore store = DurableJsonStore(storeName);
    final records = await store.readAll();
    await store.deleteBatch(
      records.keys.where((String key) {
        final List<String> parts = key.split(RegExp('[:|]'));
        return parts.length > 1 && parts[1] == owner;
      }),
    );
  }

  static Future<void> _clearOwnerRecords(String storeName, String userId) async {
    final DurableJsonStore store = DurableJsonStore(storeName);
    final records = await store.readAll();
    for (final key in records.keys.where((key) => key.startsWith('${userId.trim()}::'))) {
      await store.delete(key);
    }
  }

  static Future<void> _clearAndroidFavouritesForUser(String userId) async {
    final String owner = userId.trim();
    final String activeOwner = app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';
    if (owner.isEmpty || (activeOwner.isNotEmpty && activeOwner != owner)) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String savedOwner = prefs.getString(NativeAssetPathsStore.privateOwnerKey)?.trim() ?? '';
    if (savedOwner.isNotEmpty && savedOwner != owner) return;
    await QuickTileConfigService.pushFavWallUrls(const <String>[]);
  }
}
