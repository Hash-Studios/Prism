import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/cache/prism_full_image_cache.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/offline/offline_asset_store.dart';
import 'package:Prism/features/ai_wallpaper/data/repositories/ai_generation_repository_impl.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_follow_up.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_error_copy.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Maximum time without any incoming bytes before a slow 3G AI asset transfer is aborted.
const Duration aiAssetSilenceTimeout = Duration(seconds: 30);

/// Outer wall-clock safety cap so slow 50kbps 3G downloads finish without hanging forever.
const Duration aiAssetMaxTransferTimeout = Duration(seconds: 180);

final RegExp _aiTempFilePattern = RegExp(r'^ai_\d+\..+$');

String aiStyleLabel(AppLocalizations l10n, AiStylePreset style) => switch (style) {
  AiStylePreset.anime => l10n.economyAiStyleAnime,
  AiStylePreset.minimal => l10n.economyAiStyleMinimal,
  AiStylePreset.cyberpunk => l10n.economyAiStyleCyberpunk,
  AiStylePreset.watercolor => l10n.economyAiStyleWatercolor,
  AiStylePreset.meshGradient => l10n.economyAiStyleMeshGradient,
  AiStylePreset.abstract => l10n.economyAiStyleAbstract,
  AiStylePreset.nature => l10n.economyAiStyleNature,
  AiStylePreset.space => l10n.economyAiStyleSpace,
  AiStylePreset.synthwave => l10n.economyAiStyleSynthwave,
  AiStylePreset.pixelArt => l10n.economyAiStylePixelArt,
  AiStylePreset.render3d => l10n.economyAiStyleRender3d,
  AiStylePreset.oilPainting => l10n.economyAiStyleOilPainting,
  AiStylePreset.ukiyoE => l10n.economyAiStyleUkiyoE,
};

String aiQualityLabel(AppLocalizations l10n, AiQualityTier tier) => switch (tier) {
  AiQualityTier.fast => l10n.economyAiQualityFast,
  AiQualityTier.balanced => l10n.economyAiQualityBalanced,
  AiQualityTier.quality => l10n.economyAiQualityHigh,
};

String aiFollowUpLabel(AppLocalizations l10n, AiFollowUp followUp) => switch (followUp) {
  AiFollowUp.watercolour => l10n.aiFollowUpWatercolour,
  AiFollowUp.night => l10n.aiFollowUpNight,
  AiFollowUp.minimal => l10n.aiFollowUpMinimal,
  AiFollowUp.warmer => l10n.aiFollowUpWarmer,
  AiFollowUp.depth => l10n.aiFollowUpDepth,
};

bool isAiOfflineOrNetworkError(Object error) {
  if (error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException ||
      error is http.ClientException) {
    return true;
  }
  if (error is FirebaseException && (error.code == 'unavailable' || error.code == 'deadline-exceeded')) {
    return true;
  }
  if (error is FirestoreError) {
    final Object? original = error.original;
    if (original is FirebaseException && (original.code == 'unavailable' || original.code == 'deadline-exceeded')) {
      return true;
    }
  }
  return false;
}

String aiHistoryFailureMessage(AppLocalizations l10n, Object error) =>
    isAiOfflineOrNetworkError(error) ? l10n.economyAiOfflineHistory : l10n.economyAiHistoryFailed;

String aiGenerateFailureMessage(AppLocalizations l10n, Object error) {
  if (error is AiGenerationApiException) return aiGenerationErrorCopy(l10n, error);
  if (isAiOfflineOrNetworkError(error)) return l10n.economyAiNoConnection;
  return l10n.economyAiGenerateGenericFailure;
}

String aiDownloadFailureMessage(AppLocalizations l10n, Object error) =>
    isAiOfflineOrNetworkError(error) ? l10n.economyAiNoConnection : l10n.economyAiSaveFailed;

/// True when [generated] is shaped differently enough from [targetSize] ("1080x2400") that the crop will show.
bool isAiAspectRatioMismatch({required AiGenerationRecord generated, required String targetSize}) {
  final List<String> parts = targetSize.split('x');
  if (parts.length != 2) return false;
  final int? tw = int.tryParse(parts[0]);
  final int? th = int.tryParse(parts[1]);
  if (tw == null || th == null || tw == 0 || th == 0 || generated.width <= 0 || generated.height <= 0) {
    return false;
  }
  return (generated.width / generated.height - tw / th).abs() > 0.08;
}

/// AI2 + first 128 SHA-256 bits of the full UTF-8 generation id, uppercase hex. Shared with functions/aiWallSource.
String aiCommunityId(String generationId) =>
    'AI2${sha256.convert(utf8.encode(generationId)).toString().substring(0, 32).toUpperCase()}';

/// Resolves [url] from local retained storage or streams it with silence-based transfer tolerance.
///
/// Unlike a fixed 30s wall-clock timeout that aborts slow 50kbps 3G transfers mid-download, this resets the
/// [silenceTimeout] whenever bytes keep arriving while enforcing [maxTotalDuration] as an outer safety cap.
Future<File> aiResolveAsset(
  String url, {
  Duration silenceTimeout = aiAssetSilenceTimeout,
  Duration maxTotalDuration = aiAssetMaxTransferTimeout,
  BaseCacheManager? cacheManager,
}) async {
  if (OfflineAssetStore.instance.runtimeType != OfflineAssetStore && cacheManager == null) {
    return OfflineAssetStore.instance.resolve(url).timeout(maxTotalDuration);
  }
  final File? local = await OfflineAssetStore.instance.lookup(url);
  if (local != null) return local;

  final BaseCacheManager manager = cacheManager ?? PrismFullImageCache.instance;
  final String? stableKey = OfflineAssetStore.stableCacheKey(url);
  final Stream<FileResponse> stream = manager.getFileStream(url, key: stableKey, withProgress: true);

  final Completer<File> completer = Completer<File>();
  Timer? silenceTimer;
  Timer? outerTimer;
  StreamSubscription<FileResponse>? subscription;
  int lastDownloaded = -1;

  void finishError(Object error, [StackTrace? stackTrace]) {
    if (completer.isCompleted) return;
    silenceTimer?.cancel();
    outerTimer?.cancel();
    unawaited(subscription?.cancel());
    completer.completeError(error, stackTrace);
  }

  void finishSuccess(File file) {
    if (completer.isCompleted) return;
    silenceTimer?.cancel();
    outerTimer?.cancel();
    unawaited(subscription?.cancel());
    completer.complete(file);
  }

  void resetSilenceTimer() {
    silenceTimer?.cancel();
    silenceTimer = Timer(silenceTimeout, () {
      finishError(TimeoutException('AI asset download stalled with no incoming data.', silenceTimeout));
    });
  }

  outerTimer = Timer(maxTotalDuration, () {
    finishError(TimeoutException('AI asset download exceeded maximum transfer duration.', maxTotalDuration));
  });
  resetSilenceTimer();

  subscription = stream.listen(
    (FileResponse event) {
      if (event is DownloadProgress) {
        if (event.downloaded != lastDownloaded) {
          lastDownloaded = event.downloaded;
          resetSilenceTimer();
        }
      } else if (event is FileInfo) {
        finishSuccess(event.file);
      }
    },
    onError: (Object error, StackTrace stackTrace) => finishError(error, stackTrace),
    onDone: () {
      if (!completer.isCompleted) {
        finishError(const FileSystemException('AI asset download stream ended without a file.'));
      }
    },
    cancelOnError: true,
  );

  return completer.future;
}

/// Best-effort bounded retention of a newly generated AI asset into [OfflineAssetStore] so reopening offline,
/// sharing, saving, or applying never re-fetches over 3G.
Future<void> aiRetainAssetBestEffort(String url, {File? file}) async {
  final String trimmed = url.trim();
  if (trimmed.isEmpty || (!trimmed.startsWith('https://') && !trimmed.startsWith('http://'))) {
    return;
  }
  try {
    File? resolved = file;
    if (resolved == null) {
      if (OfflineAssetStore.instance.runtimeType != OfflineAssetStore) return;
      resolved = await OfflineAssetStore.instance.lookup(trimmed);
      if (resolved == null) {
        final String? stableKey = OfflineAssetStore.stableCacheKey(trimmed);
        resolved = await (stableKey == null
            ? PrismFullImageCache.instance.getSingleFile(trimmed)
            : PrismFullImageCache.instance.getSingleFile(trimmed, key: stableKey));
      }
    }
    await OfflineAssetStore.instance.retain(trimmed, file: resolved);
  } catch (error, stackTrace) {
    logger.w('AI asset retention skipped', tag: 'ai_wallpaper', error: error, stackTrace: stackTrace);
  }
}

/// Sweeps stale temporary `ai_<timestamp>.*` copies from [directory] (or the OS temporary directory) so repeated
/// apply/preview flows do not leak temp storage.
Future<void> cleanupStaleAiTempFiles({
  Directory? directory,
  Duration maxAge = const Duration(hours: 1),
  int maxKeep = 2,
  DateTime? now,
}) async {
  try {
    final Directory dir = directory ?? await getTemporaryDirectory();
    if (!await dir.exists()) return;
    final DateTime current = now ?? DateTime.now();
    final List<({File file, DateTime modified})> candidates = <({File file, DateTime modified})>[];
    await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final String name = p.basename(entity.path);
      if (!_aiTempFilePattern.hasMatch(name)) continue;
      try {
        final FileStat stat = await entity.stat();
        candidates.add((file: entity, modified: stat.modified));
      } on FileSystemException {
        continue;
      }
    }
    candidates.sort((a, b) => b.modified.compareTo(a.modified));
    for (int i = 0; i < candidates.length; i++) {
      final ({File file, DateTime modified}) item = candidates[i];
      final bool expired = current.difference(item.modified) > maxAge;
      if (i >= maxKeep || expired) {
        try {
          await item.file.delete();
        } on FileSystemException {
          continue;
        }
      }
    }
  } catch (_) {
    // Best-effort temp cleanup must never disrupt wallpaper actions.
  }
}

Future<File> aiDownloadToTempFile(String url, {Directory? tempDirectory}) async {
  final File source = await aiResolveAsset(url);
  final Directory directory = tempDirectory ?? await getTemporaryDirectory();
  unawaited(cleanupStaleAiTempFiles(directory: directory));
  final String extension = source.path.contains('.') ? source.path.substring(source.path.lastIndexOf('.')) : '.image';
  final File file = File('${directory.path}/ai_${DateTime.now().millisecondsSinceEpoch}$extension');
  await source.copy(file.path);
  return file;
}
