import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/deep_link_parser.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

final RegExp _safeTopSegment = RegExp(r'^[a-z][a-z0-9_-]{0,31}$');

/// Keeps only the top-level route segment so user IDs, invite codes, and query parameters never leak into analytics.
@visibleForTesting
String sanitizeNotFoundPath(String? rawPath) {
  if (rawPath == null) return 'unknown';
  final String trimmed = rawPath.trim();
  if (trimmed.isEmpty) return 'unknown';
  final List<String> segments;
  try {
    final Uri? uri = Uri.tryParse(trimmed);
    segments = (uri?.pathSegments ?? trimmed.split('/'))
        .map((String segment) => segment.trim())
        .where((String segment) => segment.isNotEmpty)
        .toList(growable: false);
  } on FormatException {
    return 'unknown';
  }
  if (segments.isEmpty) return 'unknown';
  final String first = segments.first.toLowerCase();
  return _safeTopSegment.hasMatch(first) ? '/$first' : 'unknown';
}

/// Transforms an incoming deep link via [parser] first (converting custom-scheme hosts and catching malformed
/// percent-encoding), then records the sanitized top-level path for [NotFoundPage].
Uri transformAndRecordIncomingDeepLink(DeepLinkParser parser, Uri uri) {
  final Uri transformed = parser.transform(uri);
  NotFoundPage.recordIncomingPath(transformed.path);
  return transformed;
}

@RoutePage()
class NotFoundPage extends StatefulWidget {
  const NotFoundPage({super.key});

  static const Duration _incomingPathTtl = Duration(seconds: 3);
  static String? _lastIncomingPath;
  static DateTime? _lastIncomingPathAt;

  /// Records the sanitized top-level segment of a transformed deep link before wildcard redirection.
  static void recordIncomingPath(String? rawPath, {DateTime Function()? clock}) {
    final String sanitized = sanitizeNotFoundPath(rawPath);
    if (sanitized == 'unknown') {
      _lastIncomingPath = null;
      _lastIncomingPathAt = null;
      return;
    }
    _lastIncomingPath = sanitized;
    _lastIncomingPathAt = (clock ?? DateTime.now)();
  }

  @visibleForTesting
  static String? get lastIncomingPath => _lastIncomingPath;

  static String? _consumeIncomingPath({DateTime Function()? clock}) {
    final String? value = _lastIncomingPath;
    final DateTime? recordedAt = _lastIncomingPathAt;
    _lastIncomingPath = null;
    _lastIncomingPathAt = null;
    if (value == null || recordedAt == null) return null;
    if ((clock ?? DateTime.now)().difference(recordedAt) > _incomingPathTtl) {
      return null;
    }
    return value;
  }

  @override
  State<NotFoundPage> createState() => _NotFoundPageState();
}

class _NotFoundPageState extends State<NotFoundPage> {
  bool _tracked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_tracked) return;
    _tracked = true;
    String? rawPath;
    try {
      final String? redirectedFrom = context.router.current.route.redirectedFrom;
      final bool usableRedirect =
          redirectedFrom != null && redirectedFrom.trim().isNotEmpty && redirectedFrom.trim() != '*';
      rawPath = usableRedirect ? redirectedFrom : (NotFoundPage._consumeIncomingPath() ?? context.router.currentPath);
    } catch (_) {
      rawPath = NotFoundPage._consumeIncomingPath();
    }
    unawaited(analytics.track(NotFoundViewedEvent(path: sanitizeNotFoundPath(rawPath))));
  }

  @override
  Widget build(BuildContext context) {
    return PrismPage(
      title: context.l10n.coreLinkNotWorking,
      titleWidget: const SizedBox.shrink(),
      body: GlintState(
        kind: GlintStateKind.empty,
        glintSize: 120,
        title: context.l10n.coreLinkNotWorking,
        body: context.l10n.coreInvalidLinkBody,
        actionLabel: context.l10n.wallpaperBrowseWallpapers,
        onAction: () {
          context.router.replaceAll(<PageRouteInfo>[const DashboardRoute()]);
        },
      ),
    );
  }
}
