import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/persistence/persistence_keys.dart';
import 'package:Prism/core/platform/wallpaper_service.dart';
import 'package:Prism/core/platform/wallpaper_set_feedback.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/rating/rate_prompt_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/original_access_service.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/original_access_prompt.dart';
import 'package:Prism/core/widgets/menu_button/pair_picker_sheet.dart';
import 'package:Prism/core/widgets/menu_button/prepare_source.dart';
import 'package:Prism/core/widgets/menu_button/primary_action_pill.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/views/first_48h_ritual_coordinator.dart';
import 'package:Prism/features/lock_screen_composer/data/lock_screen_composer_flag.dart';
import 'package:Prism/features/startup/services/notification_permission_prompt_service.dart';
import 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/contrast.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

export 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
export 'package:Prism/features/wallpaper_detail/views/widgets/clock_overlay.dart' show SetScreenRequest, showSetScreen;

bool _isSignedInOwner(String owner) => app_state.prismUser.loggedIn && owner == app_state.prismUser.id;

// ignore: avoid_classes_with_only_static_members
class SetWallpaperFlow {
  /// Opens the Set screen and returns what the user picked. Tests replace it.
  @visibleForTesting
  static Future<SetWallpaperChoice?> Function(BuildContext context, SetScreenRequest request) screenOpener =
      showSetScreen;

  /// Opens the Set screen through [screenOpener]. Screens that set the wall themselves call this.
  static Future<SetWallpaperChoice?> openScreen(BuildContext context, SetScreenRequest request) =>
      screenOpener(context, request);

  /// Opens the position studio and returns the wall as placed. Tests replace it.
  @visibleForTesting
  static Future<StudioResult?> Function(
    BuildContext context, {
    required String url,
    String? thumbnailUrl,
    String? entryPoint,
  })
  studioOpener = _openStudio;

  /// Opens the position studio through [studioOpener]. Screens that set the wall themselves call this.
  static Future<StudioResult?> openStudio(
    BuildContext context, {
    required String url,
    String? thumbnailUrl,
    String? entryPoint,
  }) => studioOpener(context, url: url, thumbnailUrl: thumbnailUrl, entryPoint: entryPoint);

  /// Opens the lock screen picker. Tests replace it.
  @visibleForTesting
  static Future<PairPick?> Function(BuildContext context, {String? excludeUrl}) pairPicker = showPairPickerSheet;

  static Future<StudioResult?> _openStudio(
    BuildContext context, {
    required String url,
    String? thumbnailUrl,
    String? entryPoint,
  }) {
    return context.router.push<StudioResult>(
      WallpaperPositionRoute(imageUrl: url, thumbnailUrl: thumbnailUrl, entryPoint: entryPoint),
    );
  }

  /// The saved default target, or null when the user wants to be asked.
  static WallpaperTarget? defaultTarget() {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
      final String saved = getIt<SettingsLocalDataSource>().get<String>(
        PersistenceKeys.defaultApplyTarget,
        defaultValue: 'ask',
      );
      for (final WallpaperTarget target in WallpaperTarget.values) {
        if (target.name == saved) return target;
      }
    } catch (error) {
      logger.w('SetWallpaperFlow: could not read default target', error: error);
    }
    return null;
  }

  /// Saves [target] as the default, so Set skips the Set screen. Null forgets it, so Set asks again.
  static void saveDefaultTarget(WallpaperTarget? target) {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return;
      unawaited(getIt<SettingsLocalDataSource>().set(PersistenceKeys.defaultApplyTarget, target?.name ?? 'ask'));
    } catch (error) {
      logger.w('SetWallpaperFlow: could not save the default target', error: error);
    }
  }

  /// The target the user last picked on the Set screen, or null.
  static WallpaperTarget? lastTarget() {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
      final String saved = getIt<SettingsLocalDataSource>().get<String>(
        PersistenceKeys.lastApplyTarget,
        defaultValue: '',
      );
      for (final WallpaperTarget target in WallpaperTarget.values) {
        if (target.name == saved) return target;
      }
    } catch (error) {
      logger.w('SetWallpaperFlow: could not read the last target', error: error);
    }
    return null;
  }

  /// Remembers [target] so the next Set screen starts on it.
  static void saveLastTarget(WallpaperTarget target) {
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return;
      unawaited(
        getIt<SettingsLocalDataSource>().set(PersistenceKeys.lastApplyTarget, target.name).catchError((Object error) {
          logger.w('SetWallpaperFlow: could not save the last target', error: error);
        }),
      );
    } catch (error) {
      logger.w('SetWallpaperFlow: could not save the last target', error: error);
    }
  }

  /// Applies straight to the default target when one is saved, else opens the Set screen.
  /// Returns null when the user closed it.
  ///
  /// [target] sets that screen without the Set screen, like a saved default. [forceScreen] still opens it.
  /// [placed] is the wall already rendered for [target]. The caller deletes it when this returns null.
  ///
  /// [notes] are short warnings for the Set screen, [entryPoint] names the screen for analytics, and [onMatchAccent]
  /// adds "Match accent" to the success snackbar. [previewTint] is the colour variation [prepareAuthorized] applies
  /// later, so the Set screen can show it now. [onRetrySuccess] runs when a retry from the snackbar worked, because
  /// this call has already returned the failure by then. [onTargetChosen] gets the screen before the set starts.
  ///
  /// [paywallSource] is for a page without a [SetWallpaperButton]: it opens the ritual on a new install, or else the
  /// paywall, after the first wallpaper, now or
  /// by a retry. It does not wait for the paywall, so the page never looks busy behind it.
  static Future<WallpaperSetResult?> run(
    BuildContext context, {
    required String url,
    String? thumbnailUrl,
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
    WallDepthTier? depthTier,
    WallSpatial? spatial,
    bool forceScreen = false,
    bool duoReveal = false,
    bool allowDuo = false,
    WallpaperTarget? target,
    PlacedWallpaper? placed,
    bool recordHistory = true,
    ValueChanged<bool>? onBusy,
    String? entryPoint,
    String? requestId,
    List<String> notes = const <String>[],
    VoidCallback? onMatchAccent,
    Future<String> Function(String source)? prepareAuthorized,
    Color? previewTint,
    bool premiumContent = false,
    bool owned = false,
    VoidCallback? onRetrySuccess,
    String? paywallSource,
    ValueChanged<WallpaperTarget>? onTargetChosen,
    bool Function()? isActive,
  }) async {
    // The widget that called can be gone after the set, so the paywall uses the page.
    final BuildContext page = ModalRoute.of(context)?.subtreeContext ?? context;
    if (!await requireSignedInAction(context, title: context.l10n.coreSignInToSetWallpaper) || !context.mounted) {
      return null;
    }
    String owner = app_state.prismUser.id;
    int ownerSession = CoinsService.instance.economySession;
    bool sameOwner() => _isSignedInOwner(owner) && CoinsService.instance.economySession == ownerSession;
    String? authorizedUrl;
    String? authorizedOriginalUrl;
    // Before the original is paid for, another wallpaper under the button, or no button at all, stops the set. After that
    // it always finishes.
    bool stillActive() =>
        _isSignedInOwner(owner) && (authorizedOriginalUrl != null || (context.mounted && (isActive?.call() ?? true)));
    if (!stillActive()) return null;
    WallpaperTarget? chosenTarget;
    Future<void> startRitualOrOfferPro(String source) async {
      final bool ritual = await First48hRitualCoordinator.startAfterSave(
        page,
        applyTarget: chosenTarget?.name ?? 'unspecified',
        savedWallpaperId: wallpaperId,
      );
      if (ritual || !page.mounted || !sameOwner()) return;
      await FirstWallpaperPaywall.maybeShow(page, source: source, canPresent: sameOwner);
    }

    void offerPro() {
      if (paywallSource == null || !page.mounted || !sameOwner()) return;
      unawaited(startRitualOrOfferPro(paywallSource));
    }

    void retried() {
      onRetrySuccess?.call();
      offerPro();
    }

    Future<WallpaperSetResult?> thenOfferPro(Future<WallpaperSetResult?> set) async {
      final WallpaperSetResult? result = await set;
      if (result?.isSuccess ?? false) offerPro();
      return result;
    }

    final String? historyOriginalIdentity =
        prepareAuthorized == null &&
            wallpaperSource == WallpaperSource.prism &&
            (wallpaperId?.isNotEmpty ?? false) &&
            !url.startsWith('/') &&
            !url.startsWith('file:')
        ? 'prism:$wallpaperId'
        : null;
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    if (!context.mounted) return null;
    SetWallpaperChoice? choice;
    final WallpaperTarget? saved = forceScreen ? null : target ?? defaultTarget();
    bool usedDefault = false;
    if (saved != null && await supportsTarget(saved)) {
      choice = SetWallpaperChoice(saved, placed: placed);
      usedDefault = target == null;
    }
    // The Set screen would start again from the plain wall, so a rendered wall with no target stops here.
    if (placed != null && choice == null) return null;
    if (!context.mounted || !stillActive()) return null;
    // Consent and the colour variation run once, on Adjust or on Set, whichever comes first.
    Future<String?>? authorization;
    WallpaperSetResult? authorizationFailure;
    Future<String?> authorizeOnce(BuildContext context) async {
      onBusy?.call(true);
      authorizationFailure = null;
      try {
        final bool wasLoggedIn = app_state.prismUser.loggedIn;
        final bool requiresSignIn = OriginalAccessService.requiresGrant(url, wallpaperId, wallpaperSource);
        if (!await signInForOriginal(
              context,
              url: url,
              wallpaperId: wallpaperId,
              wallpaperSource: wallpaperSource,
              action: OriginalAccessAction.set,
            ) ||
            !context.mounted ||
            (!_isSignedInOwner(owner) && (wasLoggedIn || !requiresSignIn))) {
          return null;
        }
        if (!wasLoggedIn && requiresSignIn) {
          owner = app_state.prismUser.id;
          ownerSession = CoinsService.instance.economySession;
        }
        if (!stillActive()) return null;
        final String? authorized = await resolveOriginalWithConsent(
          context,
          url: url,
          wallpaperId: wallpaperId,
          wallpaperSource: wallpaperSource,
          action: OriginalAccessAction.set,
          requestId: requestId,
          label: l10n.coreSetWallpaper,
          premiumContent: premiumContent,
          owned: owned,
          isActive: stillActive,
        );
        if (!_isSignedInOwner(owner)) return null;
        authorizedOriginalUrl = authorized;
        if (authorized == null || prepareAuthorized == null) return authorizedUrl = authorized;
        return authorizedUrl = await runPrepareSource(() => prepareAuthorized(authorized), l10n: l10n);
      } catch (error, stackTrace) {
        if (!stillActive()) return null;
        authorizationFailure = await _reportPreparationFailure(error, stackTrace, l10n, owner: owner);
        return null;
      } finally {
        onBusy?.call(false);
      }
    }

    Future<String?> authorize(BuildContext context) async {
      if (!stillActive()) return null;
      final String? source = await (authorization ??= authorizeOnce(context));
      // An access failure is not kept, so the next Adjust or Set tries again. The composer keeps the Set screen open
      // after a cancel too, so there the next Set asks again.
      if (authorizationFailure != null || (source == null && LockScreenComposerFlag.enabled)) authorization = null;
      return source;
    }

    // A colour variation sets a rendered copy, so the picture itself is not what Set will use.
    if (choice == null && prepareAuthorized == null) {
      unawaited(WallpaperService.prewarm(url, wallpaperId: wallpaperId, wallpaperSource: wallpaperSource));
    }
    choice ??= await openScreen(
      context,
      SetScreenRequest(
        url: url,
        thumbnailUrl: thumbnailUrl,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        depthTier: depthTier,
        spatial: spatial,
        tint: previewTint,
        duoReveal: duoReveal,
        allowDuo: allowDuo,
        notes: notes,
        onAdjust: (screenContext) async {
          final String? source = await authorize(screenContext);
          if (source == null || !screenContext.mounted || !stillActive()) return null;
          return studioOpener(screenContext, url: source, thumbnailUrl: thumbnailUrl, entryPoint: entryPoint);
        },
        onApplyFixes: (screenContext, placement) async {
          final String? source = await authorize(screenContext);
          if (source == null || !screenContext.mounted || !stillActive()) return null;
          return PlacedWallpaper.render(source, placement, screenPixels(screenContext));
        },
      ),
    );
    if (choice == null || !stillActive()) {
      await choice?.placed?.discard();
      return null;
    }
    // A refresh can replace the button after the original is paid for, also under the pair picker, so what is left uses
    // the page. Before that, [stillActive] stops a set whose button is gone.
    final BuildContext host = page.mounted ? page : context;
    final WallpaperTarget used = choice.kind == SetChoiceKind.pair ? WallpaperTarget.both : choice.target;
    chosenTarget = used;
    onTargetChosen?.call(used);
    if (choice.kind == SetChoiceKind.pair) {
      if (!host.mounted) return null;
      return thenOfferPro(
        _pair(
          host,
          url: url,
          thumbnailUrl: thumbnailUrl,
          recordHistory: recordHistory,
          onBusy: onBusy,
          entryPoint: entryPoint,
          messenger: messenger,
          onMatchAccent: onMatchAccent,
          l10n: l10n,
          wallpaperId: wallpaperId,
          wallpaperSource: wallpaperSource,
          prepareAuthorized: prepareAuthorized,
          authorizedHomeUrl: authorizedOriginalUrl,
          preparedHomeSource: authorizedUrl,
          onRetrySuccess: retried,
          isActive: stillActive,
        ),
      );
    }
    // A kept authorization needs no page.
    final String? source = host.mounted ? await authorize(host) : await authorization;
    if (source == null || !stillActive()) {
      await choice.placed?.discard();
      return authorizationFailure;
    }
    String? originalHistorySource;
    if (choice.placed != null || prepareAuthorized != null) {
      final String original = authorizedOriginalUrl ?? source;
      if (wallpaperSource == WallpaperSource.prism && (wallpaperId?.isNotEmpty ?? false)) {
        try {
          originalHistorySource = (await WallpaperService.resolveToLocalFile(
            original,
            wallpaperId: wallpaperId,
            wallpaperSource: wallpaperSource,
          )).path;
        } catch (error, stackTrace) {
          final PlacedWallpaper? placed = choice.placed;
          if (placed != null) await placed.discard();
          if (!_isSignedInOwner(owner)) return null;
          return _reportPreparationFailure(error, stackTrace, l10n, owner: owner);
        }
      } else {
        originalHistorySource = original;
      }
      if (!_isSignedInOwner(owner)) {
        await choice.placed?.discard();
        return null;
      }
    }
    return thenOfferPro(
      apply(
        // The page can be gone after the original is paid for; apply then reports through the messenger.
        // ignore: use_build_context_synchronously
        context.mounted ? context : page,
        url: source,
        choice: choice,
        localizations: l10n,
        thumbnailUrl: thumbnailUrl,
        recordHistory: recordHistory,
        onBusy: onBusy,
        entryPoint: entryPoint,
        requestId: requestId,
        usedDefault: usedDefault,
        messenger: messenger,
        onMatchAccent: onMatchAccent,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        historySource: originalHistorySource,
        historyOriginalIdentity:
            originalHistorySource != null &&
                wallpaperSource == WallpaperSource.prism &&
                (wallpaperId?.isNotEmpty ?? false)
            ? 'prism:$wallpaperId'
            : historyOriginalIdentity,
        onRetrySuccess: retried,
      ),
    );
  }

  /// The screen in physical pixels: the size a placed or fixed wall renders at.
  static Size screenPixels(BuildContext context) => MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);

  /// True when the device can set [target]. If the plugin cannot answer, the answer is yes and the apply reports any error.
  static Future<bool> supportsTarget(WallpaperTarget target) async {
    try {
      return isWallpaperTargetSupported(await WallpaperService.getCapabilities(), target);
    } catch (error, stackTrace) {
      logger.w('SetWallpaperFlow: could not read capabilities', error: error, stackTrace: stackTrace);
      return true;
    }
  }

  /// Sets [url] on the chosen target and shows the result.
  ///
  /// The root messenger is taken before the first await. Retry and Undo use it, so they keep working after the user
  /// leaves the screen.
  static Future<WallpaperSetResult?> apply(
    BuildContext context, {
    required String url,
    required SetWallpaperChoice choice,
    String? thumbnailUrl,
    bool recordHistory = true,
    ValueChanged<bool>? onBusy,
    String? entryPoint,
    String? requestId,
    bool usedDefault = false,
    String? historyOriginalIdentity,
    String? historySource,
    WallpaperSetResult? priorResult,
    ScaffoldMessengerState? messenger,
    AppLocalizations? localizations,
    VoidCallback? onMatchAccent,
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
    VoidCallback? onRetrySuccess,
  }) async {
    if (!app_state.prismUser.loggedIn) return null;
    final AppLocalizations l10n = localizations ?? context.l10n;
    final owner = app_state.prismUser.id;
    final ScaffoldMessengerState? host = messenger ?? (context.mounted ? ScaffoldMessenger.maybeOf(context) : null);
    final String operationId = AnalyticsCorrelation.newId();
    final PlacedWallpaper? placed = choice.placed;
    onBusy?.call(true);
    final WallpaperSetResult serviceResult;
    try {
      // A placed wall is a rendered copy, so history keeps the original instead, as the studio always did.
      serviceResult = placed == null
          ? await WallpaperService.setWallpaper(
              url,
              choice.target,
              useSystemCropper: choice.useSystemCropper,
              thumbnailUrl: thumbnailUrl,
              recordHistory: recordHistory,
              historySource: historySource,
              wallpaperId: wallpaperId,
              wallpaperSource: wallpaperSource,
              historyOriginalIdentity: historyOriginalIdentity,
            )
          : await WallpaperService.setWallpaper(
              placed.path,
              choice.target,
              recordHistory: recordHistory,
              wallpaperId: wallpaperId,
              wallpaperSource: wallpaperSource,
              historySource: historySource ?? url,
              historyThumbnail: thumbnailUrl,
              historyOriginalIdentity: historyOriginalIdentity,
            );
    } finally {
      onBusy?.call(false);
    }
    final WallpaperSetResult result = priorResult == null
        ? serviceResult
        : serviceResult.withHistory(
            restore: <WallpaperRestore>[...priorResult.restore, ...serviceResult.restore],
            historyIds: <String>[...priorResult.historyIds, ...serviceResult.historyIds],
          );
    if (placed != null && placed.fromStudio) _trackPlacement(placed, choice.target, result);
    Future<void> retry(WallpaperTarget retryTarget, {required bool systemScreen}) async {
      if (!_isSignedInOwner(owner)) return;
      // The phone's own wallpaper screen does its own placement, so it takes the original.
      final PlacedWallpaper? retryPlaced = systemScreen ? null : placed;
      final isLocal = url.startsWith('/') || url.startsWith('file:');
      if (retryPlaced == null && !isLocal && !context.mounted) return;
      final retryUrl = retryPlaced != null || isLocal
          ? url
          : await resolveOriginalWithConsent(
              context,
              url: url,
              wallpaperId: wallpaperId,
              wallpaperSource: wallpaperSource,
              action: OriginalAccessAction.set,
              label: l10n.coreSetWallpaper,
              requestId: requestId,
            ).catchError((Object error, StackTrace stackTrace) async {
              if (_isSignedInOwner(owner)) await _reportPreparationFailure(error, stackTrace, l10n, owner: owner);
              return null;
            });
      if (retryUrl == null || !_isSignedInOwner(owner)) return;
      if (systemScreen && placed != null) unawaited(placed.discard());
      final WallpaperSetResult? retried = await apply(
        // A retry runs after the user leaves; apply then reports through the messenger taken before the first await.
        // ignore: use_build_context_synchronously
        context,
        url: retryUrl,
        choice: SetWallpaperChoice(
          retryTarget,
          useSystemCropper: systemScreen || choice.useSystemCropper,
          placed: retryPlaced,
          targetChanged: choice.targetChanged,
        ),
        thumbnailUrl: thumbnailUrl,
        recordHistory: recordHistory,
        onBusy: onBusy,
        entryPoint: entryPoint,
        usedDefault: usedDefault,
        historyOriginalIdentity: historyOriginalIdentity,
        historySource: historySource,
        priorResult: result,
        requestId: requestId,
        messenger: host,
        localizations: l10n,
        onMatchAccent: onMatchAccent,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        onRetrySuccess: onRetrySuccess,
      );
      if (!result.isSuccess && (retried?.isSuccess ?? false)) onRetrySuccess?.call();
    }

    reportWallpaperSetResult(
      context.mounted ? context : null,
      result,
      l10n: l10n,
      target: choice.target,
      messenger: host,
      setContext: WallpaperSetContext(
        fit: placed == null ? WallpaperFit.fill.name : placed.fitLabel,
        entryPoint: entryPoint,
        usedDefault: usedDefault,
        targetChanged: choice.targetChanged,
        operationId: operationId,
        itemId: wallpaperId,
        provider: wallpaperSource?.name,
        source: entryPoint,
        requestId: requestId,
      ),
      onMatchAccent: onMatchAccent,
      onRetry: (retryTarget) => unawaited(retry(retryTarget, systemScreen: false)),
      onSystemSet: (retryTarget) => unawaited(retry(retryTarget, systemScreen: true)),
    );
    if (placed != null && (result.isSuccess || result.isSilent || (result.isFailure && !result.canRetry))) {
      unawaited(placed.discard());
    }
    if (result.isSuccess && wallpaperId != null && wallpaperSource == WallpaperSource.prism) {
      unawaited(
        OriginalAccessService.instance
            .complete(owner: owner, wallpaperId: wallpaperId, action: OriginalAccessAction.set)
            .catchError((Object error, StackTrace stackTrace) {
              logger.w('SetWallpaperFlow: could not complete original access', error: error, stackTrace: stackTrace);
            }),
      );
    }
    return result;
  }

  static Future<WallpaperSetResult?> _pair(
    BuildContext context, {
    required String url,
    required String? thumbnailUrl,
    required bool recordHistory,
    required ValueChanged<bool>? onBusy,
    required String? entryPoint,
    required ScaffoldMessengerState? messenger,
    required VoidCallback? onMatchAccent,
    required AppLocalizations l10n,
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
    Future<String> Function(String source)? prepareAuthorized,
    String? authorizedHomeUrl,
    String? preparedHomeSource,
    VoidCallback? onRetrySuccess,
    bool Function()? isActive,
  }) async {
    String owner = app_state.prismUser.id;
    final PairPick? pick = await pairPicker(context, excludeUrl: url);
    if (pick == null) return null;
    if (!context.mounted) return null;
    if (!_isSignedInOwner(owner) || !(isActive?.call() ?? true)) return null;
    final PairCandidate candidate = pick.candidate;
    final bool wasLoggedIn = app_state.prismUser.loggedIn;
    final bool candidateRequiresSignIn = OriginalAccessService.requiresGrant(
      candidate.fullUrl,
      candidate.wallpaperId,
      candidate.wallpaperSource,
    );
    if (!await signInForOriginal(
          context,
          url: candidate.fullUrl,
          wallpaperId: candidate.wallpaperId,
          wallpaperSource: candidate.wallpaperSource,
          action: OriginalAccessAction.set,
        ) ||
        !context.mounted ||
        (!_isSignedInOwner(owner) && (wasLoggedIn || !candidateRequiresSignIn))) {
      return null;
    }
    owner = app_state.prismUser.id;
    final bool loggedInBeforeHome = app_state.prismUser.loggedIn;
    final bool homeRequiresSignIn = OriginalAccessService.requiresGrant(url, wallpaperId, wallpaperSource);
    if (!await signInForOriginal(
          context,
          url: url,
          wallpaperId: wallpaperId,
          wallpaperSource: wallpaperSource,
          action: OriginalAccessAction.set,
        ) ||
        !context.mounted ||
        (!_isSignedInOwner(owner) && (loggedInBeforeHome || !homeRequiresSignIn))) {
      return null;
    }
    owner = app_state.prismUser.id;
    final protectedAssets = <String>[];
    void addProtected(String sourceUrl, String? id, WallpaperSource? source) {
      if (!OriginalAccessService.requiresGrant(sourceUrl, id, source)) return;
      if (id == null || id.isEmpty) throw StateError('Original access identity unavailable');
      if (!protectedAssets.contains(id)) protectedAssets.add(id);
    }

    int maxCoins = 0;
    try {
      if (authorizedHomeUrl == null) addProtected(url, wallpaperId, wallpaperSource);
      addProtected(pick.candidate.fullUrl, pick.candidate.wallpaperId, pick.candidate.wallpaperSource);
      if (protectedAssets.isNotEmpty) {
        final quote = await quoteOriginalWithConsent(
          context,
          url: '',
          wallpaperId: protectedAssets.first,
          wallpaperSource: WallpaperSource.prism,
          action: OriginalAccessAction.set,
          label: l10n.coreSetWallpaper,
          isPair: true,
          quoteProvider: () => OriginalAccessService.instance.quotePair(protectedAssets),
          isActive: isActive,
        );
        if (quote == null) return null;
        maxCoins = quote.requiredCoins;
      }
    } catch (error, stackTrace) {
      if (!_isSignedInOwner(owner) || !(isActive?.call() ?? true)) return null;
      return _reportPreparationFailure(error, stackTrace, l10n, owner: owner);
    }
    if (!context.mounted || !_isSignedInOwner(owner) || !(isActive?.call() ?? true)) return null;
    return _applyPair(
      context.mounted ? context : null,
      url: url,
      thumbnailUrl: thumbnailUrl,
      pick: pick,
      recordHistory: recordHistory,
      onBusy: onBusy,
      entryPoint: entryPoint,
      messenger: messenger,
      onMatchAccent: onMatchAccent,
      l10n: l10n,
      wallpaperId: wallpaperId,
      wallpaperSource: wallpaperSource,
      protectedAssets: protectedAssets,
      maxCoins: maxCoins,
      prepareAuthorized: prepareAuthorized,
      authorizedHomeUrl: authorizedHomeUrl,
      preparedHomeSource: preparedHomeSource,
      onRetrySuccess: onRetrySuccess,
      isActive: isActive,
    );
  }

  /// Sets the wall on the home screen, then the pick on the lock screen, and shows one combined result.
  /// [homeDone] is the home result when only the lock screen is retried.
  static Future<WallpaperSetResult> _applyPair(
    BuildContext? context, {
    required String url,
    required String? thumbnailUrl,
    required PairPick pick,
    required bool recordHistory,
    required ValueChanged<bool>? onBusy,
    required String? entryPoint,
    required ScaffoldMessengerState? messenger,
    required VoidCallback? onMatchAccent,
    required AppLocalizations l10n,
    String? wallpaperId,
    WallpaperSource? wallpaperSource,
    WallpaperSetResult? homeDone,
    List<String> protectedAssets = const [],
    int maxCoins = 0,
    Future<String> Function(String source)? prepareAuthorized,
    String? authorizedHomeUrl,
    String? preparedHomeSource,
    VoidCallback? onRetrySuccess,
    bool Function()? isActive,
  }) async {
    final owner = app_state.prismUser.id;
    onBusy?.call(true);
    WallpaperSetResult? home = homeDone;
    WallpaperSetResult? lock;
    try {
      final grants = await OriginalAccessService.instance.resolvePair(
        protectedAssets,
        maxCoins: maxCoins,
        isActive: isActive,
      );
      final String? grantedHomeUrl = authorizedHomeUrl ?? grants[wallpaperId];
      final String? grantedLockUrl = grants[pick.candidate.wallpaperId];
      final List<String> resolvedUrls = await Future.wait<String>(<Future<String>>[
        grantedHomeUrl != null
            ? Future<String>.value(grantedHomeUrl)
            : OriginalAccessService.instance.resolve(
                url: url,
                wallpaperId: wallpaperId,
                wallpaperSource: wallpaperSource,
                action: OriginalAccessAction.set,
              ),
        grantedLockUrl != null
            ? Future<String>.value(grantedLockUrl)
            : OriginalAccessService.instance.resolve(
                url: pick.candidate.fullUrl,
                wallpaperId: pick.candidate.wallpaperId,
                wallpaperSource: pick.candidate.wallpaperSource,
                action: OriginalAccessAction.set,
              ),
      ]);
      var homeUrl = resolvedUrls[0];
      final String lockUrl = resolvedUrls[1];
      if (!_isSignedInOwner(owner)) {
        return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
      }
      final originalHomeFile = prepareAuthorized != null && homeDone == null
          ? await WallpaperService.resolveToLocalFile(
              homeUrl,
              wallpaperId: wallpaperId,
              wallpaperSource: wallpaperSource,
            )
          : null;
      if (preparedHomeSource != null && homeDone == null) {
        homeUrl = preparedHomeSource;
      } else if (prepareAuthorized != null && homeDone == null) {
        final source = homeUrl;
        final prepared = await runPrepareSource(() => prepareAuthorized(source), l10n: l10n);
        if (prepared == null) return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
        preparedHomeSource = prepared;
        homeUrl = prepared;
      }
      if (!_isSignedInOwner(owner)) return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
      final File? homeFile;
      final File lockFile;
      if (homeDone == null) {
        final List<File> pairFiles = await Future.wait<File>(<Future<File>>[
          WallpaperService.resolveToLocalFile(homeUrl, wallpaperId: wallpaperId, wallpaperSource: wallpaperSource),
          WallpaperService.resolveToLocalFile(
            lockUrl,
            wallpaperId: pick.candidate.wallpaperId,
            wallpaperSource: pick.candidate.wallpaperSource,
          ),
        ]);
        homeFile = pairFiles[0];
        lockFile = pairFiles[1];
      } else {
        homeFile = null;
        lockFile = await WallpaperService.resolveToLocalFile(
          lockUrl,
          wallpaperId: pick.candidate.wallpaperId,
          wallpaperSource: pick.candidate.wallpaperSource,
        );
      }
      if (!_isSignedInOwner(owner)) {
        return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
      }
      home ??= await WallpaperService.setWallpaper(
        homeFile!.path,
        WallpaperTarget.home,
        thumbnailUrl: thumbnailUrl,
        recordHistory: recordHistory,
        wallpaperId: wallpaperId,
        wallpaperSource: wallpaperSource,
        historySource: originalHomeFile?.path ?? url,
        historyOriginalIdentity:
            originalHomeFile != null &&
                wallpaperSource == WallpaperSource.prism &&
                (wallpaperId?.isNotEmpty ?? false) &&
                !url.startsWith('/') &&
                !url.startsWith('file:')
            ? 'prism:$wallpaperId'
            : null,
      );
      if (home.isSuccess && _isSignedInOwner(owner)) {
        lock = await WallpaperService.setWallpaper(
          lockFile.path,
          WallpaperTarget.lock,
          thumbnailUrl: pick.candidate.thumbnailUrl,
          recordHistory: recordHistory,
          wallpaperId: pick.candidate.wallpaperId,
          wallpaperSource: pick.candidate.wallpaperSource,
          historySource: pick.candidate.fullUrl,
        );
      }
    } on OriginalAccessCancelled {
      return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
    } catch (error, stackTrace) {
      if (!_isSignedInOwner(owner)) return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
      final WallpaperSetResult failure = await _preparationFailure(error, stackTrace);
      if (!_isSignedInOwner(owner)) return const WallpaperSetResult(WallpaperSetStatus.cancelled, '');
      if (home == null) {
        home = failure;
      } else {
        lock = failure;
      }
    } finally {
      onBusy?.call(false);
    }
    final WallpaperSetResult combined = _combinePair(home, lock, l10n: l10n);
    if (home.isSuccess && lock?.isSuccess == true && protectedAssets.isNotEmpty) {
      unawaited(
        OriginalAccessService.instance.completePair(protectedAssets, owner: owner).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          logger.w('SetWallpaperFlow: could not complete pair original access', error: error, stackTrace: stackTrace);
        }),
      );
    }
    if (home.isSuccess &&
        lock?.isSuccess == true &&
        authorizedHomeUrl != null &&
        wallpaperId != null &&
        OriginalAccessService.requiresGrant(url, wallpaperId, wallpaperSource)) {
      unawaited(
        OriginalAccessService.instance
            .complete(owner: owner, wallpaperId: wallpaperId, action: OriginalAccessAction.set)
            .catchError((Object error, StackTrace stackTrace) {
              logger.w(
                'SetWallpaperFlow: could not complete home original access',
                error: error,
                stackTrace: stackTrace,
              );
            }),
      );
    }
    _trackPair(entryPoint, pick, combined);
    reportWallpaperSetResult(
      context != null && context.mounted ? context : null,
      combined,
      l10n: l10n,
      target: lock == null ? WallpaperTarget.home : WallpaperTarget.both,
      messenger: messenger,
      track: false,
      onMatchAccent: onMatchAccent,
      onRetry: (retryTarget) {
        if (!_isSignedInOwner(owner)) return;
        unawaited(() async {
          final WallpaperSetResult retried = await _applyPair(
            context,
            url: url,
            thumbnailUrl: thumbnailUrl,
            pick: pick,
            recordHistory: recordHistory,
            onBusy: onBusy,
            entryPoint: entryPoint,
            messenger: messenger,
            onMatchAccent: onMatchAccent,
            l10n: l10n,
            wallpaperId: wallpaperId,
            wallpaperSource: wallpaperSource,
            homeDone: retryTarget == WallpaperTarget.lock ? home : null,
            protectedAssets: protectedAssets,
            maxCoins: maxCoins,
            prepareAuthorized: prepareAuthorized,
            authorizedHomeUrl: authorizedHomeUrl,
            preparedHomeSource: preparedHomeSource,
            onRetrySuccess: onRetrySuccess,
          );
          if (!combined.isSuccess && retried.isSuccess) onRetrySuccess?.call();
        }());
      },
    );
    return combined;
  }

  static WallpaperSetResult _combinePair(
    WallpaperSetResult home,
    WallpaperSetResult? lock, {
    required AppLocalizations l10n,
  }) {
    if (lock == null) return home;
    if (lock.isSuccess) {
      return WallpaperSetResult(
        WallpaperSetStatus.applied,
        WallpaperService.appliedMessage,
        restore: <WallpaperRestore>[...home.restore, ...lock.restore],
        historyIds: <String>[...home.historyIds, ...lock.historyIds],
      );
    }
    if (lock.isInfo) return lock;
    return WallpaperSetResult(
      lock.status == WallpaperSetStatus.foregroundRequired ? lock.status : WallpaperSetStatus.failed,
      l10n.coreWallpaperHomeSetLockFailed,
      errorCode: lock.errorCode,
      appliedTarget: WallpaperTarget.home,
      failedTarget: WallpaperTarget.lock,
      restore: home.restore,
      historyIds: home.historyIds,
    );
  }

  /// An error while getting a wall ready, mapped as [WallpaperService.setWallpaper] maps a load error.
  static Future<WallpaperSetResult> _preparationFailure(Object error, StackTrace stackTrace) async {
    logger.w('SetWallpaperFlow: could not get the wall ready', error: error, stackTrace: stackTrace);
    if (error is TimeoutException) {
      return const WallpaperSetResult(WallpaperSetStatus.failed, WallpaperService.timeoutMessage, errorCode: 'timeout');
    }
    if (error is FirebaseFunctionsException && error.code == 'permission-denied') {
      return const WallpaperSetResult(
        WallpaperSetStatus.failed,
        WallpaperService.failedMessage,
        errorCode: 'not_available',
      );
    }
    if (await isOfflineFailure(error)) {
      return const WallpaperSetResult(
        WallpaperSetStatus.failed,
        WallpaperService.offlineUnavailableMessage,
        errorCode: 'offline_unavailable',
      );
    }
    return const WallpaperSetResult(
      WallpaperSetStatus.failed,
      WallpaperService.failedMessage,
      errorCode: 'load_failed',
    );
  }

  static Future<WallpaperSetResult?> _reportPreparationFailure(
    Object error,
    StackTrace stackTrace,
    AppLocalizations l10n, {
    required String owner,
  }) async {
    final WallpaperSetResult failure = await _preparationFailure(error, stackTrace);
    if (!_isSignedInOwner(owner)) return null;
    toasts.error(failure.localizedMessage(l10n));
    return failure;
  }

  static void _trackPlacement(PlacedWallpaper placed, WallpaperTarget target, WallpaperSetResult result) {
    if (!result.isSuccess && !result.isFailure) return;
    try {
      unawaited(
        analytics.track(
          WallpaperPlacementAppliedEvent(
            fit: placed.placement.fit.name,
            zoomed: placed.placement.isZoomed,
            dimBucket: placed.placement.dimBucket,
            wallpaperTarget: target,
            result: result.isSuccess ? BinaryResultValue.success : BinaryResultValue.failure,
          ),
        ),
      );
    } catch (error) {
      logger.w('Wallpaper placement analytics failed', error: error);
    }
  }

  static void _trackPair(String? entryPoint, PairPick pick, WallpaperSetResult combined) {
    try {
      unawaited(
        analytics.track(
          SetWallPairEvent(
            homeSource: entryPoint ?? 'unknown',
            lockSource: pick.source.name,
            result: combined.isSuccess
                ? 'success'
                : combined.isPartial
                ? 'partial'
                : 'failure',
          ),
        ),
      );
    } catch (error) {
      logger.w('Wallpaper pair analytics failed', error: error);
    }
  }
}

class SetWallpaperButton extends StatefulWidget {
  final bool duoReveal;
  final bool allowDuo;
  final String? url;
  final String? wallpaperId;
  final WallpaperSource? wallpaperSource;
  final WallDepthTier? depthTier;
  final WallSpatial? spatial;
  final String? thumbnailUrl;

  /// When true, may show the OS notification permission prompt once after a successful set (e.g. wallpaper detail).
  final bool promptNotificationPermissionOnSuccess;
  final VoidCallback? onSet;

  /// Text shown beside the circle. It sits inside the same tap target, so tapping it sets the wallpaper.
  final String? label;

  /// Names the screen in the `set_wall` event.
  final String? entryPoint;
  final String? requestId;

  /// Short warnings about this wall, shown on the Set screen.
  final List<String> notes;

  /// Adds "Match accent" to the success snackbar when set.
  final VoidCallback? onMatchAccent;

  /// Makes the image to set, such as a colour variation, and returns its local path. It runs on tap, before the Set
  /// screen opens, and the path replaces [url]. If it throws, the user is told and nothing is set.
  final Future<String> Function()? prepareSource;
  final Future<String> Function(String source)? prepareAuthorized;

  /// The colour variation [prepareAuthorized] applies, so the Set screen can show it before consent.
  final Color? previewTint;

  /// Draws a compact accent button with a label instead of a round icon button.
  final bool primary;

  /// Shows a caption under the round icon button.
  final bool labelled;

  /// Sets this screen straight away, without the Set screen or the saved default. Long press still opens it.
  final WallpaperTarget? target;

  /// Prices the tap as the server does: premium walls cost more, and an [owned] creator wall costs nothing.
  final bool isPremiumContent;
  final bool owned;

  const SetWallpaperButton({
    super.key,
    required this.url,
    this.wallpaperId,
    this.wallpaperSource,
    this.depthTier,
    this.spatial,
    this.thumbnailUrl,
    this.promptNotificationPermissionOnSuccess = false,
    this.onSet,
    this.label,
    this.entryPoint,
    this.requestId,
    this.notes = const <String>[],
    this.onMatchAccent,
    this.prepareSource,
    this.prepareAuthorized,
    this.previewTint,
    this.primary = false,
    this.labelled = false,
    this.target,
    this.duoReveal = false,
    this.allowDuo = false,
    this.isPremiumContent = false,
    this.owned = false,
  });

  @override
  SetWallpaperButtonState createState() => SetWallpaperButtonState();
}

class SetWallpaperButtonState extends State<SetWallpaperButton> {
  bool isLoading = false;
  bool _flowActive = false;
  bool _signInPending = false;

  Future<void> _maybePromptNotificationPermission(BuildContext page, bool enabled) async {
    if (!enabled) return;
    try {
      await NotificationPermissionPromptService.instance.maybePromptAfterValueAction(
        page,
        sourceTag: 'notifications.permission_after_set_wallpaper',
      );
    } catch (e, st) {
      logger.w('_maybePromptNotificationPermission: maybePromptAfterValueAction failed', error: e, stackTrace: st);
    }
  }

  /// Opens the Set screen even when a default is saved, as a long press does. [entryPoint] overrides the widget's.
  Future<void> openSetScreen({String? entryPoint}) => _start(forceScreen: true, entryPoint: entryPoint);

  Future<void> _start({bool forceScreen = false, bool playTapHaptic = true, String? entryPoint}) async {
    final SetWallpaperButton tap = widget;
    final String? url = tap.url;
    if (isLoading || _flowActive || _signInPending || url == null) return;
    _signInPending = true;
    late final bool signedIn;
    try {
      signedIn = await requireSignedInAction(context, title: context.l10n.coreSignInToSetWallpaper);
    } finally {
      _signInPending = false;
    }
    if (!signedIn || !mounted || isLoading || _flowActive) return;
    if (!_sameWallpaper(widget, tap)) return;
    final String owner = app_state.prismUser.id;
    final AppLocalizations l10n = context.l10n;
    if (playTapHaptic) PrismHaptics.tap();
    String source = widget.url ?? url;
    final Future<String> Function()? prepare = tap.prepareAuthorized == null ? tap.prepareSource : null;
    if (prepare != null) {
      setState(() => isLoading = true);
      final String? prepared = await runPrepareSource(prepare, l10n: l10n);
      if (mounted) setState(() => isLoading = false);
      if (prepared == null || !mounted) return;
      if (!_sameWallpaper(widget, tap)) return;
      source = prepared;
    }
    WallpaperSetResult? result;
    WallpaperTarget? chosenTarget;
    if (!_isSignedInOwner(owner)) return;
    final OriginalTapPrice? price = _price;
    // A paid set finishes after a refresh replaced this button, so what follows the set uses the page.
    final BuildContext page = ModalRoute.of(context)?.subtreeContext ?? context;
    _flowActive = true;
    try {
      result = await SetWallpaperFlow.run(
        context,
        url: source,
        thumbnailUrl: widget.thumbnailUrl,
        wallpaperId: tap.wallpaperId,
        wallpaperSource: tap.wallpaperSource,
        depthTier: tap.depthTier,
        spatial: tap.spatial,
        prepareAuthorized: tap.prepareAuthorized,
        previewTint: tap.previewTint,
        duoReveal: widget.duoReveal,
        allowDuo: widget.allowDuo,
        forceScreen: forceScreen,
        target: tap.target,
        entryPoint: entryPoint ?? tap.entryPoint,
        requestId: tap.requestId,
        notes: <String>[...widget.notes, if (price != null && price.cost > 0) l10n.economyCostsCoins(price.cost)],
        onMatchAccent: tap.onMatchAccent,
        premiumContent: widget.isPremiumContent,
        owned: widget.owned,
        isActive: () => mounted && _sameWallpaper(widget, tap),
        onBusy: (busy) {
          if (mounted) setState(() => isLoading = busy);
        },
        onTargetChosen: (WallpaperTarget target) => chosenTarget = target,
        onRetrySuccess: () => unawaited(_afterSet(tap, owner, page, chosenTarget)),
      );
    } catch (e, st) {
      logger.e('Set wallpaper failed', error: e, stackTrace: st);
      toasts.error(l10n.coreWallpaperSaveFailed);
      unawaited(RatePromptService.instance.recordFailure());
    } finally {
      _flowActive = false;
      if (mounted) setState(() => isLoading = false);
    }
    if (result?.isFailure ?? false) {
      unawaited(RatePromptService.instance.recordFailure());
    }
    if (result?.isSuccess ?? false) {
      // _afterSet checks the page before it uses it.
      // ignore: use_build_context_synchronously
      await _afterSet(tap, owner, page, chosenTarget);
    }
  }

  /// Reports a wallpaper that was set, now or by a retry, and opens at most one question.
  ///
  /// [SetWallpaperButton.onSet] can remove this button, as it does in a selection bar, and a refresh can replace it
  /// before the set ends, so this needs only [page].
  Future<void> _afterSet(SetWallpaperButton tap, String owner, BuildContext page, WallpaperTarget? target) async {
    if (!page.mounted || !_isSignedInOwner(owner)) return;
    tap.onSet?.call();
    if (!page.mounted || !_isSignedInOwner(owner)) return;
    final bool ritual = await First48hRitualCoordinator.startAfterSave(
      page,
      applyTarget: target?.name ?? 'unspecified',
      savedWallpaperId: tap.wallpaperId,
    );
    if (!page.mounted || !_isSignedInOwner(owner)) return;
    if (ritual || await FirstWallpaperPaywall.maybeShow(page, source: 'first_wallpaper_set')) {
      if (_isSignedInOwner(owner)) {
        unawaited(RatePromptService.instance.maybePrompt(RatePromptTrigger.wallpaperSet, ask: false));
      }
      return;
    }
    if (!page.mounted || !_isSignedInOwner(owner)) return;
    if (ModalRoute.of(page)?.isCurrent != false) {
      await _maybePromptNotificationPermission(page, tap.promptNotificationPermissionOnSuccess);
    }
    if (!page.mounted || !_isSignedInOwner(owner)) return;
    unawaited(
      RatePromptService.instance.maybePrompt(
        RatePromptTrigger.wallpaperSet,
        ask: ModalRoute.of(page)?.isCurrent != false,
      ),
    );
  }

  bool _sameWallpaper(SetWallpaperButton current, SetWallpaperButton tap) =>
      current.wallpaperId == tap.wallpaperId &&
      current.wallpaperSource == tap.wallpaperSource &&
      current.previewTint == tap.previewTint &&
      ((tap.wallpaperId?.trim().isNotEmpty ?? false) || current.url == tap.url);

  OriginalTapPrice? get _price => originalTapPrice(
    url: widget.url,
    wallpaperId: widget.wallpaperId,
    wallpaperSource: widget.wallpaperSource,
    action: OriginalAccessAction.set,
    premiumContent: widget.isPremiumContent,
    owned: widget.owned,
  );

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: originalTapPriceChanges, builder: (context, _) => _buildButton(context));

  Widget _buildButton(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WallpaperTarget? saved = widget.target ?? SetWallpaperFlow.defaultTarget();
    final OriginalTapPrice? price = _price;
    final int? cost = price == null || price.freeLeft != null ? null : price.cost;
    final String action = saved == null
        ? context.l10n.coreSetWallpaper
        : context.l10n.coreSetWallpaperOn(_targetLabel(saved, context.l10n));
    final String semanticLabel = switch (price) {
      null => action,
      (cost: _, freeLeft: final int left) => context.l10n.economyDownloadFreeDownloadsLeftSemantics(action, left),
      (:final int cost, freeLeft: _) => context.l10n.economyDownloadCostSemantics(action, cost),
    };
    final String? label = widget.label;
    final Widget button = widget.primary
        ? Semantics(
            button: true,
            label: semanticLabel,
            excludeSemantics: true,
            onTap: _start,
            child: PrismButton(
              label: label ?? context.l10n.coreSetWallpaper,
              size: PrismButtonSize.compact,
              loading: isLoading,
              onPressed: () => _start(playTapHaptic: false),
            ),
          )
        : label == null
        ? CircularMenuButton(
            label: semanticLabel,
            caption: widget.labelled ? context.l10n.coreSet : null,
            cost: cost,
            isLoading: isLoading,
            child: const Icon(PrismIcons.image),
          )
        : PrimaryActionPill(
            label: label,
            semanticLabel: semanticLabel,
            isLoading: isLoading,
            cost: cost,
            note: switch (price?.freeLeft) {
              int() => freeSavesNote(context.l10n),
              // The saved default skips the Set screen, so the button names it.
              null when saved != null && widget.target == null => _shortTargetLabel(saved, context.l10n),
              null => null,
            },
          );
    final Widget setTarget = GestureDetector(
      behavior: label == null && !widget.primary ? HitTestBehavior.deferToChild : HitTestBehavior.opaque,
      onTap: widget.primary ? null : _start,
      onLongPress: () => _start(forceScreen: true),
      child: button,
    );
    if (saved == null || widget.target != null) return setTarget;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(child: setTarget),
        Semantics(
          button: true,
          label: context.l10n.coreChangeWallpaperTarget,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey<String>('set-tune-badge'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _start(forceScreen: true),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: CircleAvatar(
                  radius: 14,
                  backgroundColor: theme.colorScheme.primary,
                  child: Icon(PrismIcons.tune, size: 16, color: onColor(theme.colorScheme.primary)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _shortTargetLabel(WallpaperTarget target, AppLocalizations l10n) => switch (target) {
  WallpaperTarget.home => l10n.wallpaperQuickTargetHome,
  WallpaperTarget.lock => l10n.wallpaperQuickTargetLock,
  WallpaperTarget.both => l10n.wallpaperQuickTargetBoth,
};

String _targetLabel(WallpaperTarget target, AppLocalizations l10n) => switch (target) {
  WallpaperTarget.home => l10n.coreHomeScreen,
  WallpaperTarget.lock => l10n.coreLockScreen,
  WallpaperTarget.both => l10n.coreBothScreens,
};
