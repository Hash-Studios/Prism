import 'dart:async';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_catalog_resolver.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/core/router/deep_link_route_catalog.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/share_in/biz/share_in_resolver.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:http/http.dart' as http;

/// Keeps the inviter of a referral link and claims the reward in the background when the user is signed in so
/// navigation to Rewards is never stalled on a Cloud Function RTT.
Future<void> acceptReferralLink(String inviterId) async {
  await CoinsService.instance.setPendingReferralInviterId(inviterId);
  if (app_state.prismUser.loggedIn) {
    unawaited(
      CoinsService.instance
          .processPendingReferralIfEligible(inviterUserId: inviterId)
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stackTrace) {
              CoinsService.instance.logCoinError(
                sourceTag: 'coins.deep_link.referral',
                error: error,
                stackTrace: stackTrace,
              );
            },
          ),
    );
  } else {
    final l10n = await loadDeviceAppLocalizations();
    toasts.success(l10n.coreReferralSaved(CoinPolicy.referral), haptic: false);
  }
}

class DeepLinkNavigation {
  const DeepLinkNavigation({
    this.parser = const DeepLinkParser(),
    this.httpClient,
    this.onReferral = acceptReferralLink,
    this.onShareIn = resolveShareIn,
  });

  final DeepLinkParser parser;
  final http.Client? httpClient;
  final Future<void> Function(String inviterId) onReferral;
  final Future<DeepLinkRouteResolution> Function(ShareInIntent action, DeepLinkNavigation navigation) onShareIn;

  static TargetTypeValue targetType(DeepLinkActionEntity action) => switch (action) {
    ShareLinkIntent() => TargetTypeValue.share,
    UserLinkIntent() => TargetTypeValue.user,
    SetupLinkIntent() => TargetTypeValue.setup,
    ReferLinkIntent() => TargetTypeValue.refer,
    ScreenLinkIntent() => TargetTypeValue.screen,
    PageLinkIntent() => switch (DeepLinkRouteCatalog.match(Uri.parse(action.path))?.target) {
      DeepLinkPageTarget.profile ||
      DeepLinkPageTarget.followers ||
      DeepLinkPageTarget.following => TargetTypeValue.user,
      DeepLinkPageTarget.wallpaperDetail => TargetTypeValue.share,
      _ => TargetTypeValue.screen,
    },
    ShortCodeIntent() => TargetTypeValue.shortCode,
    ShareInIntent() => TargetTypeValue.sharedItem,
    UnknownIntent() => TargetTypeValue.unknown,
  };

  bool isPrismDeepLink(Uri uri) {
    final String host = uri.host.toLowerCase();
    final String scheme = uri.scheme.toLowerCase();
    if ((scheme == 'https' || scheme == 'http') &&
        uri.userInfo.isEmpty &&
        (host == 'prismwalls.com' || host == 'www.prismwalls.com')) {
      return true;
    }
    return scheme == 'prism';
  }

  static final ShortLinkResolver _defaultShortLinkResolver = ShortLinkResolver();
  static final Expando<ShortLinkResolver> _clientShortLinkResolvers = Expando<ShortLinkResolver>();

  ShortLinkResolver _shortLinkResolver() {
    final http.Client? client = httpClient;
    if (client == null && parser == const DeepLinkParser()) return _defaultShortLinkResolver;
    if (client != null && parser == const DeepLinkParser()) {
      return _clientShortLinkResolvers[client] ??= ShortLinkResolver(client: client, parser: parser);
    }
    return ShortLinkResolver(client: client, parser: parser);
  }

  /// Warms only the HTTP short-link lookup cache without triggering target side effects (e.g. referrals or toasts).
  void prefetchShortCode(String code) {
    unawaited(
      _shortLinkResolver().resolve(code).catchError((Object _) => const ShortLinkFailed(AnalyticsReasonValue.error)),
    );
  }

  Future<DeepLinkRouteResolution> resolveAction(DeepLinkActionEntity action) async {
    if (action is ShortCodeIntent) {
      final result = await _shortLinkResolver().resolve(action.code);
      return switch (result) {
        ShortLinkResolved(:final action) => resolveAction(action),
        ShortLinkFailed(:final reason, :final isNetwork) => DeepLinkRouteResolution.failure(
          reason,
          isNetwork: isNetwork,
        ),
      };
    }
    if (action is ShareInIntent) return onShareIn(action, this);
    final PageRouteInfo? route = await mapActionToRoute(action);
    return route == null
        ? const DeepLinkRouteResolution.failure(AnalyticsReasonValue.missingData)
        : DeepLinkRouteResolution.route(route);
  }

  Future<PageRouteInfo?> mapActionToRoute(DeepLinkActionEntity action) async {
    switch (action) {
      case ShareLinkIntent():
        return WallpaperDetailRoute(
          wallId: action.wallId,
          source: action.source,
          thumbnailUrl: action.thumbnailUrl,
          analyticsSurface: AnalyticsSurfaceValue.shareWallpaperView,
          entry: WallOpenEntryValue.link,
        );
      case UserLinkIntent():
        return ProfileRoute(profileIdentifier: action.profileIdentifier);
      case SetupLinkIntent():
        final l10n = await loadDeviceAppLocalizations();
        toasts.error(l10n.coreHomeScreenSetupUnavailable, haptic: false);
        return const HomeTabRoute();
      case ReferLinkIntent():
        await onReferral(action.inviterId);
        return const RewardsTabRoute();
      case ScreenLinkIntent():
        return switch (action.screen) {
          DeepLinkScreen.shop => const ShopRoute(),
          DeepLinkScreen.drops => const DropsRoute(),
          DeepLinkScreen.leaderboard => const LeaderboardRoute(),
          DeepLinkScreen.draw => const DrawRoute(),
        };
      case ShortCodeIntent():
      case ShareInIntent():
        return (await resolveAction(action)).route;
      case PageLinkIntent():
        return routeForPageLink(action);
      case UnknownIntent():
        return null;
    }
  }
}

class DeepLinkRouteResolution {
  const DeepLinkRouteResolution.route(this.route) : reason = null, isNetwork = false;
  const DeepLinkRouteResolution.failure(this.reason, {this.isNetwork = false}) : route = null;

  final PageRouteInfo? route;
  final AnalyticsReasonValue? reason;
  final bool isNetwork;
}
