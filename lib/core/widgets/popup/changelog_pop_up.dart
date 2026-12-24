import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/utils/url_launcher_compat.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

enum _ChangeType { feature, fix, improvement }

class _ChangeItem {
  final String text;
  final _ChangeType type;
  const _ChangeItem({required this.text, required this.type});
}

class _ChangelogVersion {
  final String version;
  final List<_ChangeItem> changes;
  const _ChangelogVersion({required this.version, required this.changes});
}

const String _changelogUrl = 'https://raw.githubusercontent.com/Hash-Studios/Prism/master/CHANGELOG.md';
const String _changelogCacheKey = 'remote_changelog_markdown_cache';
const String _changelogEtagKey = 'remote_changelog_etag';
const String _changelogFetchedAtKey = 'remote_changelog_fetched_at_ms';
const Duration _changelogCacheTtl = Duration(hours: 6);

/// Fetches and caches `CHANGELOG.md` with a 6-hour TTL and `ETag` (`If-None-Match` -> `304`).
class RemoteChangelogLoader {
  RemoteChangelogLoader(this._settingsLocal, {http.Client? client, DateTime Function()? clock})
    : _client = client,
      _clock = clock ?? DateTime.now;

  static const String cacheKey = _changelogCacheKey;
  static const String etagKey = _changelogEtagKey;
  static const String fetchedAtKey = _changelogFetchedAtKey;
  static const Duration ttl = _changelogCacheTtl;

  final SettingsLocalDataSource _settingsLocal;
  final http.Client? _client;
  final DateTime Function() _clock;

  String? readCachedMarkdown() {
    final String? cached = _settingsLocal.get<String?>(_changelogCacheKey);
    return cached != null && cached.trim().isNotEmpty ? cached : null;
  }

  Future<String?> load({bool forceRefresh = false}) async {
    final String? cached = readCachedMarkdown();
    final bool hasUsableCache = cached != null && _parseChangelogMarkdown(cached).isNotEmpty;
    final int? fetchedAtMs = _settingsLocal.get<int?>(_changelogFetchedAtKey);
    final DateTime now = _clock();

    if (!forceRefresh &&
        hasUsableCache &&
        fetchedAtMs != null &&
        now.millisecondsSinceEpoch - fetchedAtMs < ttl.inMilliseconds) {
      return cached;
    }

    final String? etag = _settingsLocal.get<String?>(_changelogEtagKey);
    final Map<String, String> headers = <String, String>{
      if (hasUsableCache && etag != null && etag.trim().isNotEmpty) 'If-None-Match': etag.trim(),
    };

    try {
      final http.Client client = _client ?? PrismHttpClient.instance;
      final http.Response response = await client
          .get(Uri.parse(_changelogUrl), headers: headers.isEmpty ? null : headers)
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 304 && hasUsableCache) {
        await _settingsLocal.set(_changelogFetchedAtKey, now.millisecondsSinceEpoch);
        final String? nextEtag = _extractEtag(response.headers);
        if (nextEtag != null) {
          await _settingsLocal.set(_changelogEtagKey, nextEtag);
        }
        return cached;
      }

      if (response.statusCode < 200 || response.statusCode >= 300 || response.body.trim().isEmpty) {
        return hasUsableCache ? cached : null;
      }

      final List<_ChangelogVersion> parsed = _parseChangelogMarkdown(response.body);
      if (parsed.isEmpty) {
        return hasUsableCache ? cached : null;
      }

      await _settingsLocal.set(_changelogCacheKey, response.body);
      await _settingsLocal.set(_changelogFetchedAtKey, now.millisecondsSinceEpoch);
      final String? nextEtag = _extractEtag(response.headers);
      if (nextEtag != null) {
        await _settingsLocal.set(_changelogEtagKey, nextEtag);
      }
      return response.body;
    } catch (error, stackTrace) {
      logger.w('Changelog fetch failed', error: error, stackTrace: stackTrace);
      return hasUsableCache ? cached : null;
    }
  }

  static String? _extractEtag(Map<String, String> headers) {
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == 'etag' && entry.value.trim().isNotEmpty) {
        return entry.value.trim();
      }
    }
    return null;
  }
}

/// Opens the "What's new" sheet. [func] runs when the sheet closes.
void showChangelog(BuildContext context, [VoidCallback? func]) {
  final AppLocalizations l10n = context.l10n;
  StartupModalSlot.markPromptShown();
  final LifecycleDwellSession dwell = LifecycleDwellSession()
    ..attach()
    ..start();
  bool fullLinkTapped = false;
  BinaryResultValue? loadResult;
  showPrismSheet<void>(
    context,
    routeName: 'changelog_sheet',
    useRootNavigator: true,
    builder: (sheetContext) => PrismSheetBody(
      title: l10n.corePopupWhatsNew,
      message: l10n.corePopupAppVersion(currentAppVersion),
      actions: <Widget>[
        PrismButton(
          label: l10n.coreSeeFullChangelog,
          variant: PrismButtonVariant.ghost,
          expand: true,
          onPressed: () {
            fullLinkTapped = true;
            openPrismLink(sheetContext, 'https://bit.ly/prismchanges');
          },
        ),
      ],
      child: _ChangelogList(onLoadResult: (BinaryResultValue result) => loadResult = result),
    ),
  ).whenComplete(() {
    final int durationMs = dwell.finish();
    dwell.dispose();
    unawaited(
      analytics.track(ChangelogOpenedEvent(result: loadResult, fullLinkTapped: fullLinkTapped, durationMs: durationMs)),
    );
    func?.call();
  });
}

_ChangeType _inferChangeType(String text) {
  final value = text.toLowerCase();
  if (value.contains('fix') || value.contains('bug') || value.contains('crash')) {
    return _ChangeType.fix;
  }
  if (value.contains('improve') ||
      value.contains('optimiz') ||
      value.contains('performance') ||
      value.contains('refactor')) {
    return _ChangeType.improvement;
  }
  return _ChangeType.feature;
}

IconData _iconForType(_ChangeType type) {
  switch (type) {
    case _ChangeType.feature:
      return Icons.auto_awesome_rounded;
    case _ChangeType.fix:
      return Icons.bug_report_rounded;
    case _ChangeType.improvement:
      return Icons.bolt_rounded;
  }
}

List<_ChangelogVersion> _parseChangelogMarkdown(String markdown) {
  final List<_ChangelogVersion> versions = <_ChangelogVersion>[];
  String? currentVersion;
  List<_ChangeItem> currentChanges = <_ChangeItem>[];

  void flushCurrent() {
    if (currentVersion == null || currentChanges.isEmpty) {
      return;
    }
    versions.add(_ChangelogVersion(version: currentVersion!, changes: currentChanges));
    currentVersion = null;
    currentChanges = <_ChangeItem>[];
  }

  final lines = markdown.split('\n');
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('### ')) {
      flushCurrent();
      currentVersion = line.substring(4).trim();
      continue;
    }
    if (line.startsWith('- ') && currentVersion != null) {
      final text = line.substring(2).trim();
      if (text.isEmpty) {
        continue;
      }
      final type = _inferChangeType(text);
      currentChanges.add(_ChangeItem(text: text, type: type));
    }
  }
  flushCurrent();

  return versions.take(5).toList(growable: false);
}

class _ChangelogList extends StatefulWidget {
  const _ChangelogList({this.onLoadResult});

  final ValueChanged<BinaryResultValue>? onLoadResult;

  @override
  State<_ChangelogList> createState() => _ChangelogListState();
}

class _ChangelogListState extends State<_ChangelogList> {
  final SettingsLocalDataSource _settingsLocal = getIt<SettingsLocalDataSource>();
  late final RemoteChangelogLoader _loader = RemoteChangelogLoader(_settingsLocal);
  List<_ChangelogVersion> _items = const <_ChangelogVersion>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRemoteChangelog());
  }

  Future<void> _loadRemoteChangelog({bool forceRefresh = false}) async {
    if (!_loading) {
      setState(() => _loading = true);
    }
    final String? cached = _loader.readCachedMarkdown();
    if (cached != null) {
      final List<_ChangelogVersion> parsedCached = _parseChangelogMarkdown(cached);
      if (mounted && parsedCached.isNotEmpty) {
        setState(() {
          _items = parsedCached;
        });
      }
    }

    try {
      final String? markdown = await _loader.load(forceRefresh: forceRefresh);
      if (markdown == null) {
        if (_items.isEmpty) widget.onLoadResult?.call(BinaryResultValue.failure);
        return;
      }
      final List<_ChangelogVersion> parsed = _parseChangelogMarkdown(markdown);
      if (parsed.isEmpty || !mounted) {
        if (_items.isEmpty) widget.onLoadResult?.call(BinaryResultValue.failure);
        return;
      }
      widget.onLoadResult?.call(BinaryResultValue.success);
      setState(() {
        _items = parsed;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      return _loading
          ? SizedBox(height: 220, child: PrismSkeleton.rows(rows: 4, avatar: false, padding: EdgeInsets.zero))
          : GlintState(
              kind: GlintStateKind.error,
              title: context.l10n.coreCouldNotLoadChangelog,
              body: context.l10n.accountCheckConnectionTryAgain,
              actionLabel: context.l10n.coreRetry,
              onAction: () => unawaited(_loadRemoteChangelog(forceRefresh: true)),
              padding: const EdgeInsets.symmetric(vertical: PrismSpace.md),
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < _items.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: PrismSpace.xl),
          _ChangeVersion(number: _items[i].version, isLatest: i == 0),
          const SizedBox(height: PrismSpace.sm),
          for (int j = 0; j < _items[i].changes.length; j++) ...<Widget>[
            if (j > 0) const SizedBox(height: PrismSpace.sm),
            _ChangeRow(text: _items[i].changes[j].text, type: _items[i].changes[j].type),
          ],
        ],
      ],
    );
  }
}

class _ChangeVersion extends StatelessWidget {
  const _ChangeVersion({required this.number, required this.isLatest});

  final String number;
  final bool isLatest;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Flexible(child: Text(number, style: PrismTextStyles.cardTitle(context))),
        if (isLatest) ...<Widget>[
          const SizedBox(width: PrismSpace.xs),
          PrismTag(label: context.l10n.coreChangelogLatest, tone: PrismTone.accent),
        ],
      ],
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.text, required this.type});

  final String text;
  final _ChangeType type;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(PrismRadius.xs),
          ),
          child: Icon(_iconForType(type), size: 16, color: cs.onSurface.withValues(alpha: 0.8)),
        ),
        const SizedBox(width: PrismSpace.sm),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(text, style: PrismTextStyles.body(context).copyWith(color: cs.onSurface, height: 1.35)),
          ),
        ),
      ],
    );
  }
}
