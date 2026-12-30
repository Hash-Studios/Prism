import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_live_video_cache.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/network/connectivity_service.dart';
import 'package:Prism/core/network/network_quality.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/purchases/first_wallpaper_paywall.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/widgets/prism/prism_toast.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/live_wallpaper/domain/entities/live_apply_outcome.dart';
import 'package:Prism/features/live_wallpaper/domain/entities/live_capabilities.dart';
import 'package:Prism/features/live_wallpaper/domain/repositories/live_wallpaper_repository.dart';
import 'package:Prism/features/live_wallpaper/views/widgets/live_wallpaper_view.dart' show liveOutcomeMessage;
import 'package:Prism/features/wallpaper_upload/biz/live_upload_limits.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef LiveVideoDownloader = Future<File> Function(String url);

final Map<String, Future<File>> _downloads = <String, Future<File>>{};
final Map<String, String> _partIfRange = <String, String>{};
final RegExp _contentRangeRe = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', caseSensitive: false);

const Duration _liveVideoSilenceTimeout = Duration(seconds: 20);
const Duration _liveVideoMaxTotalTimeout = Duration(seconds: 300);

/// Downloads a live wall's MP4 to the temp folder. A file kept from an earlier tap is reused, and an interrupted
/// download resumes from its `.part` file via `Range` + `If-Range` when this app run knows the validator of its bytes.
Future<File> downloadLiveVideo(
  String url, {
  @visibleForTesting Duration silenceTimeout = _liveVideoSilenceTimeout,
  @visibleForTesting Duration maxTotalTimeout = _liveVideoMaxTotalTimeout,
}) => _downloads.putIfAbsent(
  url,
  () => _downloadLiveVideo(url, silenceTimeout: silenceTimeout, maxTotalTimeout: maxTotalTimeout).whenComplete(() {
    _downloads.remove(url);
  }),
);

Future<File> _downloadLiveVideo(
  String url, {
  required Duration silenceTimeout,
  required Duration maxTotalTimeout,
}) async {
  final File? sharedCached = await PrismLiveVideoCache.cachedFile(url);
  if (sharedCached != null) return sharedCached;
  final Directory dir = await getTemporaryDirectory();
  final File file = File('${dir.path}/prism_live_${sha256.convert(utf8.encode(url))}.mp4');
  final FileStat cached = await file.stat();
  if (cached.type == FileSystemEntityType.file) {
    if (cached.size > 0 && cached.size <= LiveUploadLimits.maxBytes) return file;
    await file.delete();
  }
  final Uri uri = Uri.parse(url);
  final File partFile = File('${file.path}.part');
  return _downloadLiveVideoAttempt(
    url: url,
    uri: uri,
    file: file,
    partFile: partFile,
    silenceTimeout: silenceTimeout,
    maxTotalTimeout: maxTotalTimeout,
    allowRange: true,
  );
}

String? _extractIfRangeValidator(Map<String, String> headers) {
  final String? etag = headers['etag']?.trim();
  // `If-Range` takes only a strong ETag, which is always in quotes. With any other ETag it may not use the date either
  // (RFC 9110, 13.1.5), so there is no resume.
  if (etag != null && etag.isNotEmpty) return etag.startsWith('"') ? etag : null;
  final String? lastModified = headers['last-modified']?.trim();
  if (lastModified != null && lastModified.isNotEmpty) return lastModified;
  return null;
}

/// Whether a 206 is still the version that [kept] names, because a server can send a range without checking `If-Range`.
/// An ETag is compared with the ETag and a date with the date. A server may leave the header out of a 206.
bool _isSameVersion(String kept, Map<String, String> headers) {
  final String served = headers[kept.startsWith('"') ? 'etag' : 'last-modified']?.trim() ?? '';
  return served.isEmpty || served == kept;
}

({int start, int end, int? total})? _parseContentRange(String? header) {
  if (header == null) return null;
  final RegExpMatch? match = _contentRangeRe.firstMatch(header.trim());
  if (match == null) return null;
  final int? start = int.tryParse(match.group(1)!);
  final int? end = int.tryParse(match.group(2)!);
  final String rawTotal = match.group(3)!;
  final int? total = rawTotal == '*' ? null : int.tryParse(rawTotal);
  if (start == null || end == null || end < start) return null;
  if (total != null && total <= end) return null;
  return (start: start, end: end, total: total);
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

/// Frees the connection of a response whose body nobody reads. The shared client never closes it otherwise.
void _releaseUnread(http.StreamedResponse response) =>
    unawaited(response.stream.listen(null, onError: (Object _) {}).cancel().catchError((Object _) {}));

Future<File> _downloadLiveVideoAttempt({
  required String url,
  required Uri uri,
  required File file,
  required File partFile,
  required Duration silenceTimeout,
  required Duration maxTotalTimeout,
  required bool allowRange,
}) async {
  final http.Client client = PrismHttpClient.client;
  final Stopwatch elapsed = Stopwatch()..start();
  int existingBytes = 0;
  // A part left by an earlier app run has no validator, so its bytes could be from another version of the video.
  final String? validator = allowRange ? _partIfRange[partFile.path] : null;
  final FileStat partStat = await partFile.stat();
  if (validator != null &&
      partStat.type == FileSystemEntityType.file &&
      partStat.size > 0 &&
      partStat.size < LiveUploadLimits.maxBytes) {
    existingBytes = partStat.size;
  } else {
    await _deleteQuietly(partFile);
    _partIfRange.remove(partFile.path);
  }

  final Completer<void> abort = Completer<void>();
  final http.AbortableRequest request = http.AbortableRequest('GET', uri, abortTrigger: abort.future);
  // A range counts encoded bytes, so the kept bytes must never be decoded ones.
  request.headers['Accept-Encoding'] = 'identity';
  if (existingBytes > 0) {
    request.headers['Range'] = 'bytes=$existingBytes-';
    request.headers['If-Range'] = validator!;
  }

  RandomAccessFile? output;
  StreamIterator<List<int>>? chunks;
  http.StreamedResponse? unread;
  // The first chunk's transfer time is unknown, so it is not part of the throughput sample.
  final Stopwatch transfer = Stopwatch();
  int transferredBytes = 0;
  bool hasFirstChunk = false;
  int length = 0;
  bool discardPart = false;
  bool openedPart = false;
  String? responseValidator;
  try {
    final http.StreamedResponse response = await client
        .send(request)
        .timeout(
          silenceTimeout,
          onTimeout: () {
            abort.complete();
            throw TimeoutException('Live video server did not answer', silenceTimeout);
          },
        );
    unread = response;
    final Duration rtt = elapsed.elapsed;
    if (response.statusCode >= 100 && response.statusCode < 600) {
      NetworkQualityMonitor.instance.recordRtt(rtt);
      reportPassiveNetworkOnline();
    }
    final bool isPartial = existingBytes > 0 && response.statusCode == HttpStatus.partialContent;
    final ({int start, int end, int? total})? range = isPartial
        ? _parseContentRange(response.headers['content-range'])
        : null;
    // Without a total nothing proves that the resumed file is complete, so it restarts like a refused range. So does a
    // range of another version.
    final bool restart =
        (existingBytes > 0 && response.statusCode == HttpStatus.requestedRangeNotSatisfiable) ||
        (range != null && range.total == null) ||
        (isPartial && !_isSameVersion(validator!, response.headers));
    if (!restart) {
      if (response.statusCode != HttpStatus.ok && !isPartial) {
        discardPart = response.statusCode >= 400 && response.statusCode < 500;
        throw HttpException('Live video download failed with ${response.statusCode}', uri: uri);
      }

      // A 206 may leave its headers out, but an ETag that cannot resume also rules out the earlier date.
      final bool hasEtag = response.headers['etag']?.trim().isNotEmpty ?? false;
      responseValidator = _extractIfRangeValidator(response.headers) ?? (isPartial && !hasEtag ? validator : null);

      int? expectedTotal;
      if (isPartial) {
        if (range == null || range.start != existingBytes) {
          discardPart = true;
          throw HttpException('Invalid Content-Range in live video resume', uri: uri);
        }
        expectedTotal = range.total;
        if (response.contentLength == 0 ||
            (expectedTotal != null && expectedTotal > LiveUploadLimits.maxBytes) ||
            (response.contentLength != null && existingBytes + response.contentLength! > LiveUploadLimits.maxBytes)) {
          discardPart = true;
          throw HttpException('Invalid live video size', uri: uri);
        }
        length = existingBytes;
        openedPart = true;
        output = await partFile.open(mode: FileMode.append);
      } else {
        expectedTotal = response.contentLength;
        if (expectedTotal == 0 || (expectedTotal ?? 0) > LiveUploadLimits.maxBytes) {
          discardPart = true;
          throw HttpException('Invalid live video size', uri: uri);
        }
        length = 0;
        openedPart = true;
        output = await partFile.open(mode: FileMode.write);
      }

      chunks = StreamIterator<List<int>>(response.stream);
      while (true) {
        final Duration remainingTotal = maxTotalTimeout - elapsed.elapsed;
        if (remainingTotal <= Duration.zero) {
          throw TimeoutException('Live video download exceeded maximum time', maxTotalTimeout);
        }
        final Duration stepTimeout = remainingTotal < silenceTimeout ? remainingTotal : silenceTimeout;
        if (hasFirstChunk) transfer.start();
        // Cancelling [chunks] frees the connection only once it has started to read.
        unread = null;
        final bool hasChunk = await chunks.moveNext().timeout(stepTimeout);
        transfer.stop();
        if (!hasChunk) break;
        final List<int> chunk = chunks.current;
        length += chunk.length;
        if (hasFirstChunk) transferredBytes += chunk.length;
        hasFirstChunk = true;
        if (length > LiveUploadLimits.maxBytes) {
          discardPart = true;
          throw HttpException('Live video is too large', uri: uri);
        }
        await output.writeFrom(chunk);
      }
      if (length == 0 || (expectedTotal != null && length != expectedTotal)) {
        if (length == 0) discardPart = true;
        throw HttpException('Incomplete live video download', uri: uri);
      }
      await output.flush();
      await output.close();
      output = null;
      NetworkQualityMonitor.instance.recordTransfer(bytes: transferredBytes, elapsed: transfer.elapsed);
      _partIfRange.remove(partFile.path);
      final File saved = await partFile.rename(file.path);
      // Feed and detail playback play this copy from disk next time instead of streaming it again.
      unawaited(PrismLiveVideoCache.save(url, saved));
      return saved;
    }
  } catch (_) {
    final StreamIterator<List<int>>? activeChunks = chunks;
    chunks = null;
    if (activeChunks != null) {
      unawaited(activeChunks.cancel().catchError((Object _) {}));
    }
    try {
      await output?.flush();
    } catch (_) {}
    await output?.close();
    output = null;
    // The attempt failed before it wrote anything, so the bytes kept from an earlier one are still good.
    final bool keptUntouched = !discardPart && length == 0 && !openedPart && existingBytes > 0;
    if (keptUntouched) rethrow;
    if (!discardPart && length > 0 && responseValidator != null) {
      _partIfRange[partFile.path] = responseValidator;
    } else {
      _partIfRange.remove(partFile.path);
      await _deleteQuietly(partFile);
    }
    rethrow;
  } finally {
    if (unread != null) _releaseUnread(unread);
    final StreamIterator<List<int>>? activeChunks = chunks;
    chunks = null;
    if (activeChunks != null) {
      unawaited(activeChunks.cancel().catchError((Object _) {}));
    }
    await output?.close();
  }
  return _downloadLiveVideoAttempt(
    url: url,
    uri: uri,
    file: file,
    partFile: partFile,
    silenceTimeout: silenceTimeout,
    maxTotalTimeout: maxTotalTimeout,
    allowRange: false,
  );
}

class LiveSetButton extends StatefulWidget {
  const LiveSetButton({
    required this.live,
    required this.wallId,
    this.download = downloadLiveVideo,
    this.apply,
    this.onSet,
    super.key,
  });

  final WallLive live;
  final String wallId;
  final LiveVideoDownloader download;

  final Future<LiveApplyOutcome> Function(String path)? apply;
  final Future<void> Function()? onSet;

  @override
  State<LiveSetButton> createState() => LiveSetButtonState();
}

class LiveSetButtonState extends State<LiveSetButton> {
  /// Starts the set flow, as a tap does. The detail header and the Preview pill call it.
  Future<void> run() => _run();

  bool _busy = false;
  int _request = 0;

  @override
  void didUpdateWidget(LiveSetButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wallId != widget.wallId || oldWidget.live.videoUrl != widget.live.videoUrl) {
      _request++;
      _busy = false;
    }
  }

  Future<void> _run() async {
    if (_busy) return;
    final int request = ++_request;
    final String? owner = app_state.prismUser.loggedIn ? app_state.prismUser.id : null;
    final int ownerSession = CoinsService.instance.economySession;
    bool sameOwner() =>
        owner != null &&
        app_state.prismUser.loggedIn &&
        app_state.prismUser.id == owner &&
        CoinsService.instance.economySession == ownerSession;
    final Future<LiveApplyOutcome> Function(String path)? apply = widget.apply;
    final Future<void> Function()? onSet = widget.onSet;
    final AppLocalizations l10n = context.l10n;
    setState(() => _busy = true);
    LiveApplyOutcome? outcome;
    try {
      final File file = await widget.download(widget.live.videoUrl);
      if (!mounted || request != _request) return;
      outcome = await (apply ?? getIt<LiveWallpaperRepository>().applyVideo)(file.path);
    } catch (_) {
      outcome = null;
    }
    if (outcome?.status == LiveApplyStatus.applied && onSet != null) {
      unawaited(
        Future<void>.sync(onSet).catchError((Object error, StackTrace stackTrace) {
          logger.w('Live wall set accounting failed', error: error, stackTrace: stackTrace);
        }),
      );
    }
    final String result = outcome == null ? 'failed' : _resultOf(outcome.status);
    unawaited(analytics.track(LiveWallSetEvent(platform: 'android', action: 'live', result: result)));
    if (!mounted || request != _request) return;
    setState(() => _busy = false);
    if (outcome == null) {
      _toast(l10n.liveWallSetFailed, PrismToastKind.error);
      return;
    }
    final bool perScreen = outcome.status == LiveApplyStatus.confirmInPreview && await _supportsPerScreen();
    if (!mounted || request != _request) return;
    final String message = liveOutcomeMessage(l10n, outcome, perScreen);
    if (message.isEmpty) return;
    _toast(
      message,
      outcome.isError
          ? PrismToastKind.error
          : outcome.status == LiveApplyStatus.applied
          ? PrismToastKind.success
          : PrismToastKind.plain,
    );
    // With "confirm in preview" Android does not say if the person confirmed, so the paywall waits for another wallpaper.
    if (outcome.status == LiveApplyStatus.applied && sameOwner()) {
      unawaited(FirstWallpaperPaywall.maybeShow(context, source: 'first_live_set', canPresent: sameOwner));
    }
  }

  void _toast(String message, PrismToastKind kind) => showPrismToast(Overlay.of(context), message, kind: kind);

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // Disabled while busy, like Save video, so a tap or a screen reader does not report an action that does nothing.
    return PrismButton(
      label: _busy ? l10n.liveWallPreparing : l10n.liveWallSetLive,
      size: PrismButtonSize.compact,
      trailing: _busy
          ? PrismSpinner(size: 16, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5))
          : null,
      onPressed: _busy ? null : _run,
    );
  }
}

class LiveSaveVideoButton extends StatefulWidget {
  const LiveSaveVideoButton({required this.live, this.download = downloadLiveVideo, this.save, super.key});

  final WallLive live;
  final LiveVideoDownloader download;

  final Future<OperationResult> Function(String path)? save;

  @override
  State<LiveSaveVideoButton> createState() => _LiveSaveVideoButtonState();
}

class _LiveSaveVideoButtonState extends State<LiveSaveVideoButton> {
  bool _busy = false;
  int _request = 0;

  @override
  void didUpdateWidget(LiveSaveVideoButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.live.videoUrl != widget.live.videoUrl) {
      _request++;
      _busy = false;
    }
  }

  Future<void> _run() async {
    if (_busy) return;
    final int request = ++_request;
    final String? owner = app_state.prismUser.loggedIn ? app_state.prismUser.id : null;
    final int ownerSession = CoinsService.instance.economySession;
    bool sameOwner() =>
        owner != null &&
        app_state.prismUser.loggedIn &&
        app_state.prismUser.id == owner &&
        CoinsService.instance.economySession == ownerSession;
    final Future<OperationResult> Function(String path)? save = widget.save;
    final AppLocalizations l10n = context.l10n;
    setState(() => _busy = true);
    bool saved;
    try {
      final File file = await widget.download(widget.live.videoUrl);
      if (!mounted || request != _request) return;
      saved = (await (save ?? PrismMediaHostApi().saveVideo)(file.path)).success;
    } catch (_) {
      saved = false;
    }
    unawaited(analytics.track(LiveWallSetEvent(platform: 'ios', action: 'video', result: saved ? 'ok' : 'failed')));
    if (!mounted || request != _request) return;
    setState(() => _busy = false);
    if (saved) {
      toasts.success(l10n.liveWallSaveVideoDone);
      if (sameOwner()) {
        unawaited(FirstWallpaperPaywall.maybeShow(context, source: 'first_live_save', canPresent: sameOwner));
      }
    } else {
      toasts.error(l10n.liveWallSaveVideoFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A bare spinner would collapse the pill in the crowded action bar, so the busy state keeps a label.
    return PrismButton(
      label: _busy ? context.l10n.liveWallPreparing : context.l10n.liveWallSaveVideo,
      icon: Icons.video_file_outlined,
      variant: PrismButtonVariant.tonal,
      size: PrismButtonSize.compact,
      onPressed: _busy ? null : _run,
    );
  }
}

/// What a live wall cannot do on this phone.
class LiveNote extends StatelessWidget {
  const LiveNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.info_outline_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: PrismSpace.xs),
        Expanded(child: Text(text, style: PrismTextStyles.body(context))),
      ],
    );
  }
}

Future<bool> _supportsPerScreen() async {
  try {
    final LiveCapabilities capabilities = await getIt<LiveWallpaperRepository>().getCapabilities();
    return capabilities.supportsPerScreen;
  } catch (_) {
    return false;
  }
}

String _resultOf(LiveApplyStatus status) => switch (status) {
  LiveApplyStatus.applied || LiveApplyStatus.confirmInPreview => 'ok',
  LiveApplyStatus.cancelled => 'cancelled',
  _ => 'failed',
};
