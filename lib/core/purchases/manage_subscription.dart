import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_route_observer.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Store;
import 'package:url_launcher/url_launcher.dart';

const String _androidSubscriptionsUrl = 'https://play.google.com/store/account/subscriptions?package=com.hash.prism';
const String _iosSubscriptionsUrl = 'https://apps.apple.com/account/subscriptions';

/// Says where to manage a plan that the other platform's store bills. Null when this phone's store can do it.
String? otherStoreMessage(AppLocalizations l10n) => switch (otherStoreOf(
  PurchasesService.instance.activePlan.value,
  isIos: defaultTargetPlatform == TargetPlatform.iOS,
)) {
  Store.appStore => l10n.premiumBilledByAppStore,
  Store.playStore => l10n.premiumBilledByGooglePlay,
  _ => null,
};

/// Opens the store page where the user changes or cancels a subscription. It shows a toast when that fails, or when
/// the other platform's store bills the plan.
Future<void> openManageSubscription(AppLocalizations l10n, {String? source}) async {
  final String url = defaultTargetPlatform == TargetPlatform.iOS ? _iosSubscriptionsUrl : _androidSubscriptionsUrl;
  final String normalizedSource = source?.trim() ?? '';
  final String resolvedSource = normalizedSource.isNotEmpty
      ? normalizedSource
      : (AnalyticsRouteObserver.activeScreenName ?? 'unknown');
  final String? otherStore = otherStoreMessage(l10n);
  if (otherStore != null) {
    unawaited(
      analytics.track(
        ManageSubscriptionTappedEvent(source: resolvedSource, result: ManageSubscriptionResultValue.otherStore),
      ),
    );
    toasts.info(otherStore);
    return;
  }
  bool launched = false;
  try {
    launched = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    logger.w('Opening the subscription page failed.', error: e);
  }
  unawaited(
    analytics.track(
      ManageSubscriptionTappedEvent(
        source: resolvedSource,
        result: launched ? ManageSubscriptionResultValue.opened : ManageSubscriptionResultValue.failed,
      ),
    ),
  );
  if (!launched) toasts.error(l10n.accountCouldNotOpenStore);
}
