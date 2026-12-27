import 'dart:convert';

import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/deep_link_dispatcher.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('prism/install_referrer');
const String _handledKey = 'install_referrer_handled';
const int _maxReferrerBytes = 512;

/// The Prism page in a Play Store referrer, or null. Prism's web pages send `prism_path=<encoded path and query>`.
/// Anyone can write a store link, so the path goes through the same parser as every other link.
@visibleForTesting
Uri? linkFromInstallReferrer(String referrer) {
  if (utf8.encode(referrer).length > _maxReferrerBytes) return null;
  try {
    final String path = Uri.splitQueryString(referrer)['prism_path'] ?? '';
    if (!path.startsWith('/') || path.startsWith('//')) return null;
    final Uri link = Uri.parse('https://prismwalls.com$path');
    if (link.pathSegments.every((String segment) => segment.isEmpty)) return null;
    return const DeepLinkParser().parse(link) is UnknownIntent ? null : link;
  } on FormatException {
    return null;
    // ignore: avoid_catching_errors, Uri.splitQueryString throws ArgumentError on truncated percent escapes.
  } on ArgumentError {
    return null;
  }
}

/// Opens the link that led a new Android user to the Play Store. Prism opens it once. When onboarding or a restart
/// cuts it short, or the short link service is busy, the next start tries again. [hasLaunchLink] is true when a tapped
/// link already opened the app.
Future<void> openInstallReferrerLink({
  required SettingsLocalDataSource settings,
  required DeepLinkDispatcher dispatcher,
  required bool Function() hasLaunchLink,
}) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  if (settings.get<bool>(_handledKey, defaultValue: false)) return;
  try {
    if (hasLaunchLink()) {
      await settings.set(_handledKey, true);
      return;
    }
    final String? referrer = await _channel.invokeMethod<String>('read');
    final Uri? link = referrer == null || hasLaunchLink() ? null : linkFromInstallReferrer(referrer);
    if (link != null) {
      final DeepLinkDispatchResult result = await dispatcher.openUri(link, source: DeepLinkSourceValue.installReferrer);
      if (result == DeepLinkDispatchResult.cancelled || result == DeepLinkDispatchResult.deferred) return;
      // An invite always has a page to open, so a failure means that the inviter was not saved.
      if (result == DeepLinkDispatchResult.failure && const DeepLinkParser().parse(link) is ReferLinkIntent) return;
    }
    await settings.set(_handledKey, true);
  } catch (error) {
    logger.w('Install referrer unavailable (${error.runtimeType}).');
  }
}

/// Ends the referrer when the retry of its deferred link opened in the same session. After any other result the next
/// start asks again, and a link that is really dead ends there.
Future<void> recordInstallReferrerRetry({
  required SettingsLocalDataSource settings,
  required DeepLinkSourceValue source,
  required DeepLinkDispatchResult result,
}) async {
  if (source != DeepLinkSourceValue.installReferrer) return;
  if (result != DeepLinkDispatchResult.navigated && result != DeepLinkDispatchResult.blocked) return;
  try {
    await settings.set(_handledKey, true);
  } catch (error) {
    logger.w('Install referrer not recorded (${error.runtimeType}).');
  }
}
