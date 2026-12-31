import 'dart:io';
import 'dart:math';

import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/premium_wall_utils.dart';
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/domain/repositories/category_feed_repository.dart';
import 'package:Prism/features/onboarding_v2/src/views/viewmodels/onboarding_wallpaper_vm.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/repositories/wall_of_the_day_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:async_wallpaper/async_wallpaper.dart' as aw;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// What the first wallpaper action did. [target] is the screen set on Android. [errorCode] explains a failure.
class FirstWallpaperResult {
  const FirstWallpaperResult({required this.success, this.errorCode, this.target, this.wallNotFree = false});

  final bool success;
  final String? errorCode;
  final WallpaperTarget? target;

  /// The server said that this wall is locked or paid, so a free save never opens it. False when only the free saves
  /// ran out, and after a network error.
  final bool wallNotFree;
}

@lazySingleton
class FirstWallpaperService {
  FirstWallpaperService(
    this._categoryFeedRepository,
    this._wallOfTheDayRepository, {
    @ignoreParam Future<aw.WallpaperCapabilities> Function()? getCapabilities,
    @ignoreParam Future<WallpaperSetResult> Function(String url, WallpaperTarget target)? setWallpaper,
    @ignoreParam Future<OperationResult> Function(SaveMediaRequest request)? saveMedia,
    @ignoreParam OriginalAccessService? originalAccess,
  }) : _getCapabilities = getCapabilities ?? aw.AsyncWallpaper.getCapabilities,
       _setWallpaper = setWallpaper,
       _saveMedia = saveMedia ?? ((request) => PrismMediaHostApi().saveMedia(request)),
       _originalAccess = originalAccess ?? OriginalAccessService.instance;

  /// The server refused the original, or could not be reached. The same wall fails again, so the caller offers another.
  static const String originalUnavailable = 'original_unavailable';

  final CategoryFeedRepository _categoryFeedRepository;
  final WallOfTheDayRepository _wallOfTheDayRepository;
  final Future<aw.WallpaperCapabilities> Function() _getCapabilities;
  final Future<WallpaperSetResult> Function(String url, WallpaperTarget target)? _setWallpaper;
  final Future<OperationResult> Function(SaveMediaRequest request) _saveMedia;
  final OriginalAccessService _originalAccess;
  final Random _random = Random();

  Future<OnboardingWallpaperVm?> recommendForOnboarding(List<String> interests) async {
    if (interests.isNotEmpty) {
      final categoriesResult = await _categoryFeedRepository.getCategories();
      if (categoriesResult.isSuccess && categoriesResult.data != null) {
        final allCategories = categoriesResult.data!;
        if (allCategories.isEmpty) {
          return _fetchWotdVm();
        }
        final shuffled = [...interests]..shuffle();
        for (final interest in shuffled) {
          final matched = allCategories.where((c) => c.name.toLowerCase() == interest.toLowerCase());
          if (matched.isEmpty) {
            continue;
          }
          final category = matched.first;

          final feedResult = await _categoryFeedRepository.fetchCategoryFeed(category: category, refresh: false);

          if (feedResult.isSuccess && feedResult.data != null) {
            final candidate = _pickRandomValidItem(feedResult.data!.items, sourceCategory: interest);
            if (candidate != null) {
              return candidate;
            }
          }
        }
      }
    }

    return _fetchWotdVm();
  }

  /// A wall that ships with the app. It needs no network and no server grant. It is the onboarding art, so an empty
  /// thumbnail makes the background show that asset. Null only when the phone cannot store the file.
  Future<OnboardingWallpaperVm?> starterWallpaper() async {
    try {
      final starter = (await BundledWallpapers.load()).first;
      return OnboardingWallpaperVm(
        fullUrl: starter.fullUrl,
        thumbnailUrl: '',
        sourceCategory: '',
        wallpaperId: starter.id,
        wallpaperSource: starter.source,
      );
    } catch (error, stackTrace) {
      logger.w('Could not load the starter wallpaper.', tag: 'Onboarding', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// False for a wall that the server refuses to give away: priced, premium or streak-exclusive.
  static bool isFreeWall(PrismWallpaper wall) =>
      wall.creatorPrice <= 0 &&
      !wall.isStreakExclusive &&
      !isPremiumWall(app_state.premiumCollections, wall.collections ?? const <String>[]);

  OnboardingWallpaperVm? _pickRandomValidItem(List<FeedItemEntity> items, {required String sourceCategory}) {
    final valid = <OnboardingWallpaperVm>[];
    for (final item in items) {
      if (item is PrismFeedItem && !isFreeWall(item.wallpaper)) continue;
      final (fullUrl, thumbnailUrl) = item.when(
        prism: (_, wall) => (wall.fullUrl, wall.thumbnailUrl),
        wallhaven: (_, wall) => (wall.fullUrl, wall.thumbnailUrl),
        pexels: (_, wall) => (wall.fullUrl, wall.thumbnailUrl),
      );
      if (fullUrl.isEmpty && (item.source != WallpaperSource.prism || thumbnailUrl.isEmpty)) continue;
      valid.add(
        OnboardingWallpaperVm(
          fullUrl: fullUrl,
          thumbnailUrl: thumbnailUrl,
          sourceCategory: sourceCategory,
          wallpaperId: item.id,
          wallpaperSource: item.source,
        ),
      );
    }
    if (valid.isEmpty) return null;
    return valid[_random.nextInt(valid.length)];
  }

  Future<OnboardingWallpaperVm?> _fetchWotdVm() async {
    final result = await _wallOfTheDayRepository.fetchToday();
    final wotd = result.data;
    if (!result.isSuccess || wotd == null || (wotd.url.isEmpty && wotd.thumbnailUrl.isEmpty)) return null;
    final wall = wotd.wallpaper;
    if (wall != null && !isFreeWall(wall)) return null;
    return OnboardingWallpaperVm(
      fullUrl: wotd.url,
      thumbnailUrl: wotd.source == WallpaperSource.prism
          ? wotd.thumbnailUrl
          : (wotd.thumbnailUrl.isNotEmpty ? wotd.thumbnailUrl : wotd.url),
      sourceCategory: '',
      wallpaperId: wotd.wallId,
      wallpaperSource: wotd.source,
    );
  }

  Future<FirstWallpaperResult> performAction(
    String fullUrl, {
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
  }) async {
    if (!app_state.prismUser.loggedIn) {
      return const FirstWallpaperResult(success: false, errorCode: 'sign_in_required');
    }
    final owner = _originalAccess.ownerId;
    final String sessionOwner = app_state.prismUser.id;
    try {
      final androidTarget = defaultTargetPlatform == TargetPlatform.android ? await _androidTarget() : null;
      if (defaultTargetPlatform == TargetPlatform.android && androidTarget == null) {
        return const FirstWallpaperResult(success: false, errorCode: 'unsupported');
      }
      if (!app_state.prismUser.loggedIn || sessionOwner != app_state.prismUser.id) {
        return const FirstWallpaperResult(success: false, errorCode: 'account_changed');
      }
      final String authorizedUrl;
      try {
        authorizedUrl = await _originalAccess.resolve(
          url: fullUrl,
          wallpaperId: wallpaperId,
          wallpaperSource: wallpaperSource,
          action: defaultTargetPlatform == TargetPlatform.android
              ? OriginalAccessAction.set
              : OriginalAccessAction.download,
          maxCoins: 0,
        );
      } catch (error, stackTrace) {
        if (!app_state.prismUser.loggedIn ||
            sessionOwner != app_state.prismUser.id ||
            _originalAccess.ownerId != owner) {
          return const FirstWallpaperResult(success: false, errorCode: 'account_changed');
        }
        logger.w('First wallpaper access refused.', tag: 'Onboarding', error: error, stackTrace: stackTrace);
        return FirstWallpaperResult(success: false, errorCode: originalUnavailable, wallNotFree: _isNotFree(error));
      }
      if (!app_state.prismUser.loggedIn || sessionOwner != app_state.prismUser.id || _originalAccess.ownerId != owner) {
        return const FirstWallpaperResult(success: false, errorCode: 'account_changed');
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        final target = androidTarget!;
        final result =
            await (_setWallpaper?.call(authorizedUrl, target) ??
                WallpaperService.setWallpaper(
                  authorizedUrl,
                  target,
                  wallpaperId: wallpaperId,
                  wallpaperSource: wallpaperSource,
                ));
        if (result.isSuccess && wallpaperId != null) {
          await _originalAccess.complete(owner: owner, wallpaperId: wallpaperId, action: OriginalAccessAction.set);
        }
        return FirstWallpaperResult(success: result.isSuccess, errorCode: result.errorCode, target: target);
      } else {
        String saveLink = authorizedUrl;
        bool isLocalFile = saveLink.startsWith('/') || saveLink.startsWith('file:');
        if (!isLocalFile) {
          try {
            File? cached = await OfflineAssetStore.instance.lookup(saveLink);
            final String trimmedId = wallpaperId?.trim() ?? '';
            if (cached == null &&
                wallpaperSource == WallpaperSource.prism &&
                trimmedId.isNotEmpty &&
                owner.isNotEmpty) {
              cached = await OfflineAssetStore.instance.lookupRetained(
                OriginalAccessService.scopedAssetKey(ownerId: owner, wallpaperId: trimmedId),
              );
            }
            if (cached != null) {
              saveLink = cached.path;
              isLocalFile = true;
            }
          } catch (_) {}
          if (!app_state.prismUser.loggedIn ||
              sessionOwner != app_state.prismUser.id ||
              _originalAccess.ownerId != owner) {
            return const FirstWallpaperResult(success: false, errorCode: 'account_changed');
          }
        }
        final result = await _saveMedia(
          SaveMediaRequest(link: saveLink, isLocalFile: isLocalFile, kind: SaveMediaKind.wallpaper),
        );
        if (result.success && wallpaperId != null) {
          await _originalAccess.complete(owner: owner, wallpaperId: wallpaperId, action: OriginalAccessAction.download);
        }
        return FirstWallpaperResult(success: result.success, errorCode: result.errorCode);
      }
    } catch (_) {
      return const FirstWallpaperResult(success: false, errorCode: 'exception');
    }
  }

  /// The server quotes the premium price only for a premium wall. The standard price means that no free save is left.
  static bool _isNotFree(Object error) {
    final EconomySpend spend = EconomyConfig.current.spend;
    return switch (error) {
      OriginalAccessCreatorLocked() => true,
      OriginalAccessInsufficientBalance(:final int requiredCoins) =>
        requiredCoins == spend.premiumWallpaperDownload && requiredCoins != spend.wallpaperDownload,
      // A proxy can also answer permission-denied, so the text of functions/src/originalAccess.ts must match.
      FirebaseFunctionsException(:final String code, :final String? message) =>
        code == 'permission-denied' && message == 'This original requires a separate entitlement.',
      _ => false,
    };
  }

  /// Home and lock screens when the device can set both, else the one screen it can set.
  Future<WallpaperTarget?> _androidTarget() async {
    final aw.WallpaperCapabilities capabilities;
    try {
      capabilities = await _getCapabilities();
    } catch (_) {
      return WallpaperTarget.both;
    }
    for (final target in const <WallpaperTarget>[WallpaperTarget.both, WallpaperTarget.home, WallpaperTarget.lock]) {
      if (_supports(capabilities, target)) return target;
    }
    return null;
  }

  /// Unknown capabilities count as supported.
  static bool _supports(aw.WallpaperCapabilities capabilities, WallpaperTarget target) {
    if (!capabilities.supportsStaticWallpaper) return true;
    return switch (target) {
      WallpaperTarget.home => capabilities.supportsHomeWallpaper,
      WallpaperTarget.lock => capabilities.supportsLockWallpaper,
      WallpaperTarget.both => capabilities.supportsBothWallpapers,
    };
  }
}
