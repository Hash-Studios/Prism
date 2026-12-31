import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Prism/core/debug/performance_probe.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:Prism/core/firestore/firestore_query_specs.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';
import 'package:Prism/core/network/prism_http_client.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/startup/firebase_init.dart';
import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/ai_wallpaper/domain/ai_submission_metadata.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_pending_job.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';

export 'package:Prism/features/ai_wallpaper/domain/ai_submission_metadata.dart' show AiSubmissionMetadata;

class AiGenerationApiException implements Exception {
  AiGenerationApiException({required this.message, required this.code, required this.statusCode});

  final String message;
  final String code;
  final int statusCode;

  bool get isProviderFailure => statusCode == 502 && code == 'provider_error';

  @override
  String toString() => 'AiGenerationApiException(code: $code, statusCode: $statusCode, message: $message)';
}

@lazySingleton
class AiGenerationRepositoryImpl {
  static const String _apiBase = 'https://prismwalls.com/api/ai';
  static const int maxLocalHistoryRecords = 50;

  AiGenerationRepositoryImpl()
    : _client = PrismHttpClient.instance,
      _authOverride = null,
      _localStore = DurableJsonStore('ai_wallpaper'),
      _requestTimeout = _defaultTimeout,
      _remoteHistoryTimeout = _defaultRemoteHistoryTimeout,
      _providerRetryDelays = _defaultProviderRetryDelays,
      _chargePollDelays = _defaultChargePollDelays;

  @visibleForTesting
  AiGenerationRepositoryImpl.forTest({
    required http.Client client,
    required FirebaseAuth auth,
    DurableJsonStore? localStore,
    Duration requestTimeout = _defaultTimeout,
    Duration? remoteHistoryTimeout,
    List<Duration> providerRetryDelays = _defaultProviderRetryDelays,
    List<Duration> chargePollDelays = _defaultChargePollDelays,
  }) : _client = client,
       _authOverride = auth,
       _localStore = localStore ?? DurableJsonStore('ai_wallpaper'),
       _requestTimeout = requestTimeout,
       _remoteHistoryTimeout = remoteHistoryTimeout ?? _defaultRemoteHistoryTimeout,
       _providerRetryDelays = providerRetryDelays,
       _chargePollDelays = chargePollDelays;

  static const Duration _defaultTimeout = Duration(seconds: 60);
  static const Duration _defaultRemoteHistoryTimeout = Duration(seconds: 8);
  static const Duration _chargeStatusTimeout = Duration(seconds: 15);
  static const List<Duration> _defaultProviderRetryDelays = <Duration>[Duration(seconds: 1), Duration(seconds: 3)];
  static const List<Duration> _defaultChargePollDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 12),
  ];

  final http.Client _client;
  final FirebaseAuth? _authOverride;
  final DurableJsonStore _localStore;
  final Duration _requestTimeout;
  final Duration _remoteHistoryTimeout;
  final List<Duration> _providerRetryDelays;
  final List<Duration> _chargePollDelays;
  final Map<String, int> _ownerGenerations = <String, int>{};
  final Map<String, Future<void>> _ownerWriteTails = <String, Future<void>>{};
  final Map<String, AiGenerationRecord> _knownRecordsById = <String, AiGenerationRecord>{};

  /// Counts the saves of each history record, so a slower write of an older copy never replaces a newer one.
  final Map<String, int> _historyRevisions = <String, int>{};

  /// The history records with a save that has not finished. Until it does, the copy on disk and the copy on the server
  /// can both be older than the one being saved, so a retry or a fetch must not write either of them.
  final Map<String, int> _historySavesRunning = <String, int>{};

  /// Counts the finished retry writes of each history record. A server answer from before one of them is out of date.
  final Map<String, int> _historyRetryWrites = <String, int>{};

  /// How long the incremental fetch may go without a full one. A record from another device can reach the server long
  /// after it was made, and then it is older than the cursor.
  static const Duration _fullHistoryInterval = Duration(hours: 24);

  Duration get _effectiveHistoryTimeout =>
      _requestTimeout < _remoteHistoryTimeout ? _requestTimeout : _remoteHistoryTimeout;

  Duration get _effectiveChargeTimeout =>
      _requestTimeout < _chargeStatusTimeout ? _requestTimeout : _chargeStatusTimeout;

  User? get _currentUser {
    final FirebaseAuth? override = _authOverride;
    if (override != null) return override.currentUser;
    if (!FirebaseInit.hasDefaultApp) return null;
    return FirebaseAuth.instance.currentUser;
  }

  int _generationFor(String userId) => _ownerGenerations[userId] ?? 0;

  bool _isCurrentGeneration(String userId, int generation) => _generationFor(userId) == generation;

  Future<void> _serializeOwnerWrite(String userId, int generation, Future<void> Function() operation) {
    final Future<void> previous = _ownerWriteTails[userId] ?? Future<void>.value();
    final Future<void> write = previous.then((_) async {
      if (_isCurrentGeneration(userId, generation)) await operation();
    });
    _ownerWriteTails[userId] = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  User _requireUser() {
    final user = _currentUser;
    if (user == null) {
      throw AiGenerationApiException(
        message: 'Please sign in to generate wallpapers.',
        code: 'unauthorized',
        statusCode: 401,
      );
    }
    return user;
  }

  void _rememberRecord(AiGenerationRecord record) {
    if (record.id.isNotEmpty) {
      _knownRecordsById[record.id] = record;
    }
  }

  Future<AiGenerationRecord> generate({
    required String prompt,
    required AiStylePreset stylePreset,
    required AiQualityTier qualityTier,
    required String targetSize,
    required AiChargeMode chargeMode,
    required int coinsSpent,
    int? seed,
    String? format,
    String? foldedPrompt,
    String? revealedPrompt,
    String? chargeTxId,
    String? remixOf,
  }) async {
    final user = _requireUser();
    final int ownerGeneration = _generationFor(user.uid);

    final payload = <String, dynamic>{
      'prompt': prompt,
      'stylePreset': stylePreset.apiValue,
      'qualityTier': qualityTier.apiValue,
      'targetSize': targetSize,
      if (format != null) 'format': format,
      if (foldedPrompt != null) 'foldedPrompt': foldedPrompt.trim(),
      if (revealedPrompt != null) 'revealedPrompt': revealedPrompt.trim(),
      if (seed != null) 'seed': seed,
      if (chargeTxId != null && chargeTxId.isNotEmpty) 'chargeTxId': chargeTxId,
      // The worker owns the one free trial per account; a repeat replays the first image.
      if (chargeMode == AiChargeMode.freeTrial && (chargeTxId == null || chargeTxId.isEmpty)) 'freeTrial': true,
    };
    final data = await _post(
      '/generations',
      payload,
      retryOnTimeout: payload.containsKey('chargeTxId'),
      // The worker deletes a failed trial claim, so a retry claims it again. A failed charge stays spent (402).
      retryProviderFailure: payload.containsKey('freeTrial'),
    );
    final AiGenerationRecord record = await _keepSubmission(
      _recordFromApiResponse(
        data: data,
        userId: user.uid,
        prompt: prompt,
        stylePreset: stylePreset,
        qualityTier: qualityTier,
        chargeMode: chargeMode,
        coinsSpent: coinsSpent,
        remixOf: remixOf,
      ),
    );
    _rememberRecord(record);
    try {
      await _saveHistoryRecord(record, ownerGeneration);
    } catch (_) {
      // Keep generation success even if history persistence fails transiently.
    }
    return record;
  }

  Future<AiGenerationRecord> generateVariation({
    required String generationId,
    AiGenerationRecord? originalRecord,
    required AiChargeMode chargeMode,
    required int coinsSpent,
    String variationPrompt = '',
    double strength = 0.45,
    String? chargeTxId,
    String? remixOf,
  }) => _generateVariation(
    generationId: generationId,
    originalRecord: originalRecord,
    chargeMode: chargeMode,
    coinsSpent: coinsSpent,
    variationPrompt: variationPrompt,
    strength: strength,
    chargeTxId: chargeTxId,
    remixOf: remixOf,
  );

  /// [fallbackStyle] and [fallbackQuality] describe the parent when its record cannot be found.
  Future<AiGenerationRecord> _generateVariation({
    required String generationId,
    AiGenerationRecord? originalRecord,
    AiStylePreset fallbackStyle = AiStylePreset.abstract,
    AiQualityTier fallbackQuality = AiQualityTier.balanced,
    required AiChargeMode chargeMode,
    required int coinsSpent,
    String variationPrompt = '',
    double strength = 0.45,
    String? chargeTxId,
    String? remixOf,
  }) async {
    final user = _requireUser();
    final int ownerGeneration = _generationFor(user.uid);

    final AiGenerationRecord? original = originalRecord ?? await _fetchById(generationId);
    final payload = <String, dynamic>{
      'variationPrompt': variationPrompt,
      'strength': strength,
      if (chargeTxId != null && chargeTxId.isNotEmpty) 'chargeTxId': chargeTxId,
    };
    final data = await _post(
      '/generations/$generationId/variations',
      payload,
      retryOnTimeout: payload.containsKey('chargeTxId'),
    );
    final AiGenerationRecord record = await _keepSubmission(
      _recordFromApiResponse(
        data: data,
        userId: user.uid,
        prompt: variationPrompt.isEmpty ? (original?.prompt ?? '') : variationPrompt,
        stylePreset: original?.stylePreset ?? fallbackStyle,
        qualityTier: original?.qualityTier ?? fallbackQuality,
        chargeMode: chargeMode,
        coinsSpent: coinsSpent,
        parentGenerationId: generationId,
        remixOf: remixOf,
      ),
    );
    _rememberRecord(record);
    try {
      await _saveHistoryRecord(record, ownerGeneration);
    } catch (_) {
      // Keep variation success even if history persistence fails transiently.
    }
    return record;
  }

  /// Computes deterministic submission metadata locally with zero network RTTs so community submission
  /// works offline and never stalls on a `/metadata/prefill` round-trip.
  Future<AiSubmissionMetadata> prefillSubmissionMetadata({
    required String generationId,
    required List<String> defaultTags,
  }) async {
    AiGenerationRecord? record = _knownRecordsById[generationId];
    if (record == null) {
      final String? userId = _currentUser?.uid;
      if (userId != null && userId.isNotEmpty) {
        try {
          final Map<String, Object?>? stored = await _localStore.read(_historyKey(userId, generationId));
          if (stored != null) {
            record = AiGenerationRecord.fromJson(stored);
            _rememberRecord(record);
          }
        } on Object {
          record = null;
        }
      }
    }
    final String stylePreset =
        record?.stylePreset.apiValue ?? (defaultTags.isNotEmpty ? defaultTags.first : AiStylePreset.abstract.apiValue);
    return buildLocalAiSubmissionMetadata(
      prompt: record?.prompt ?? '',
      stylePreset: stylePreset,
      defaultTags: defaultTags,
    );
  }

  Future<void> savePendingJob(PendingAiJob job) async {
    if (job.userId.trim().isEmpty || job.chargeTxId.trim().isEmpty) return;
    final int generation = _generationFor(job.userId);
    await _serializeOwnerWrite(
      job.userId,
      generation,
      () => _localStore.write(_pendingJobKey(job.userId, job.chargeTxId), job.toJson()),
    );
  }

  Future<List<PendingAiJob>> loadPendingJobs({required String userId}) async {
    if (userId.trim().isEmpty) return const <PendingAiJob>[];
    final String prefix = 'pending_job/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<PendingAiJob> result = <PendingAiJob>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final PendingAiJob? job = PendingAiJob.fromJson(entry.value);
      if (job != null && job.userId == userId) {
        result.add(job);
      }
    }
    result.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return result;
  }

  Future<void> clearPendingJob({required String userId, required String chargeTxId}) async {
    if (userId.trim().isEmpty || chargeTxId.trim().isEmpty) return;
    final int generation = _generationFor(userId);
    await _serializeOwnerWrite(userId, generation, () => _localStore.delete(_pendingJobKey(userId, chargeTxId)));
  }

  /// Queries `GET /api/ai/charges/{txId}` to inspect the authoritative server outcome of a paid generation.
  Future<AiChargeRecoveryResult> checkChargeStatus(PendingAiJob job) async {
    final String? token = await _currentUser?.getIdToken();
    if (token == null || token.trim().isEmpty) {
      return AiChargeTransientError(
        AiGenerationApiException(message: 'Please sign in to continue.', code: 'unauthorized', statusCode: 401),
      );
    }

    final int ownerGeneration = _generationFor(job.userId);
    final http.Response response;
    try {
      response = await PerformanceProbe.measure(
        'http',
        'ai.charge.status',
        () => _client
            .get(
              Uri.parse('$_apiBase/charges/${Uri.encodeComponent(job.chargeTxId)}'),
              headers: <String, String>{'Authorization': 'Bearer $token', 'Accept': 'application/json'},
            )
            .timeout(_effectiveChargeTimeout),
      );
    } on Object catch (error) {
      return AiChargeTransientError(error);
    }

    if (response.statusCode == 404 || response.statusCode == 405) {
      return const AiChargeLegacyUnsupported();
    }
    if (response.statusCode == 409) {
      return const AiChargeStillRunning();
    }
    if (response.statusCode == 402) {
      return const AiChargeTerminalFailure(status: 'failed');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return AiChargeTransientError(
        AiGenerationApiException(
          message: 'Unable to check AI charge status',
          code: 'charge_status_unavailable',
          statusCode: response.statusCode,
        ),
      );
    }

    Map<String, dynamic> payload = <String, dynamic>{};
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        payload = decoded;
      }
    } catch (_) {
      return const AiChargeTransientError(FormatException('Invalid charge status JSON.'));
    }

    final String status = parseString(payload['status']).toLowerCase();
    switch (status) {
      case 'succeeded':
      case 'done':
        final Map<String, dynamic>? resultMap = _decodeNestedResult(payload['result'] ?? payload['response']);
        if (resultMap == null) {
          return const AiChargeLegacyUnsupported();
        }
        try {
          AiGenerationRecord record = _recordFromApiResponse(
            data: resultMap,
            userId: job.userId,
            prompt: job.prompt,
            stylePreset: job.stylePreset,
            qualityTier: job.qualityTier,
            chargeMode: job.chargeMode,
            coinsSpent: job.coinsSpent,
            parentGenerationId: job.parentGenerationId,
            remixOf: job.remixOf,
          );
          if (job.challengeId != null) {
            record = record.copyWith(challengeId: job.challengeId, challengeTheme: job.challengeTheme);
          }
          record = await _keepSubmission(record);
          _rememberRecord(record);
          try {
            await _saveHistoryRecord(record, ownerGeneration);
          } catch (_) {
            // Keep recovered record even if remote history write fails transiently.
          }
          await clearPendingJob(userId: job.userId, chargeTxId: job.chargeTxId);
          return AiChargeRecovered(record);
        } on Object catch (error) {
          return AiChargeTransientError(error);
        }
      case 'in_progress':
        return const AiChargeStillRunning();
      case 'failed':
      case 'cancelled':
        return AiChargeTerminalFailure(status: status);
      case 'not_started':
        return const AiChargeNotStarted();
      default:
        return const AiChargeStillRunning();
    }
  }

  /// Polls `GET /api/ai/charges/{txId}` with exponential backoff, falling back gracefully to an idempotent
  /// `POST` replay when talking to a legacy worker that returns 404 for `/charges/{txId}`.
  Future<AiChargeRecoveryResult> recoverPendingJob(
    PendingAiJob job, {
    List<Duration>? backoffDelays,
    bool Function()? shouldContinue,
  }) async {
    final List<Duration> delays = backoffDelays ?? _chargePollDelays;
    AiChargeRecoveryResult lastResult = const AiChargeStillRunning();

    for (int attempt = 0; attempt <= delays.length; attempt++) {
      if (shouldContinue != null && !shouldContinue()) return lastResult;
      AiChargeRecoveryResult result = await checkChargeStatus(job);
      if (result is AiChargeLegacyUnsupported) {
        // The replay sends the generation, and the user can cancel it while the status request runs.
        if (shouldContinue != null && !shouldContinue()) return lastResult;
        result = await _replayLegacyPendingJob(job);
      }
      lastResult = result;
      switch (result) {
        case AiChargeRecovered():
        case AiChargeTerminalFailure():
        case AiChargeNotStarted():
          return result;
        case AiChargeStillRunning():
        case AiChargeTransientError():
        case AiChargeLegacyUnsupported():
          if (attempt >= delays.length) return result;
          if (shouldContinue != null && !shouldContinue()) return result;
          await Future<void>.delayed(delays[attempt]);
      }
    }
    return lastResult;
  }

  Future<AiChargeRecoveryResult> _replayLegacyPendingJob(PendingAiJob job) async {
    try {
      AiGenerationRecord record;
      if (job.isVariation) {
        record = await _generateVariation(
          generationId: job.parentGenerationId!,
          fallbackStyle: job.stylePreset,
          fallbackQuality: job.qualityTier,
          chargeMode: job.chargeMode,
          coinsSpent: job.coinsSpent,
          variationPrompt: job.prompt,
          chargeTxId: job.chargeTxId,
          remixOf: job.remixOf,
        );
      } else {
        record = await generate(
          prompt: job.prompt,
          stylePreset: job.stylePreset,
          qualityTier: job.qualityTier,
          targetSize: job.targetSize,
          chargeMode: job.chargeMode,
          coinsSpent: job.coinsSpent,
          format: job.format,
          foldedPrompt: job.foldedPrompt,
          revealedPrompt: job.revealedPrompt,
          chargeTxId: job.chargeTxId,
          remixOf: job.remixOf,
        );
      }
      if (job.challengeId != null) {
        record = record.copyWith(challengeId: job.challengeId, challengeTheme: job.challengeTheme);
        try {
          await saveHistoryRecord(record);
        } catch (_) {}
      }
      await clearPendingJob(userId: job.userId, chargeTxId: job.chargeTxId);
      return AiChargeRecovered(record);
    } on AiGenerationApiException catch (error) {
      if (error.statusCode == 409 || error.code == 'charge_in_progress') {
        return const AiChargeStillRunning();
      }
      if (error.statusCode == 402 || error.code == 'charge_invalid') {
        return const AiChargeTerminalFailure(status: 'failed');
      }
      return AiChargeTransientError(error);
    } on Object catch (error) {
      return AiChargeTransientError(error);
    }
  }

  Future<void> enqueueGeneration(QueuedAiGeneration queued) async {
    if (queued.userId.trim().isEmpty || queued.id.trim().isEmpty) return;
    final int generation = _generationFor(queued.userId);
    await _serializeOwnerWrite(
      queued.userId,
      generation,
      () => _localStore.write(_queuedJobKey(queued.userId, queued.id), queued.toJson()),
    );
  }

  Future<List<QueuedAiGeneration>> loadQueuedGenerations({required String userId}) async {
    if (userId.trim().isEmpty) return const <QueuedAiGeneration>[];
    final String prefix = 'queued_job/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<QueuedAiGeneration> result = <QueuedAiGeneration>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final QueuedAiGeneration? item = QueuedAiGeneration.fromJson(entry.value);
      if (item != null && item.userId == userId) {
        result.add(item);
      }
    }
    result.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return result;
  }

  Future<void> removeQueuedGeneration({required String userId, required String id}) async {
    if (userId.trim().isEmpty || id.trim().isEmpty) return;
    final int generation = _generationFor(userId);
    await _serializeOwnerWrite(userId, generation, () => _localStore.delete(_queuedJobKey(userId, id)));
  }

  Future<AiComposeDraft?> loadComposeDraft({required String userId}) async {
    if (userId.trim().isEmpty) return null;
    final Map<String, Object?>? record = await _localStore.read(_draftKey(userId));
    if (record == null) return null;
    return AiComposeDraft.fromJson(record, expectedOwner: userId);
  }

  Future<void> saveComposeDraft({required String userId, required AiComposeDraft draft}) async {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
    final int generation = _generationFor(userId);
    await _serializeOwnerWrite(
      userId,
      generation,
      () => _localStore.write(_draftKey(userId), draft.toJson(owner: userId)),
    );
  }

  Future<void> saveHistoryRecord(AiGenerationRecord record) {
    _rememberRecord(record);
    return _saveHistoryRecord(record, _generationFor(record.userId));
  }

  /// Copies a submission saved for this generation into [record]. The server's answer to a repeat knows nothing about it,
  /// and without it the user could submit the same wallpaper twice.
  Future<AiGenerationRecord> _keepSubmission(AiGenerationRecord record) async {
    try {
      final Map<String, Object?>? stored = await _localStore.read(_historyKey(record.userId, record.id));
      if (stored == null) return record;
      final AiGenerationRecord known = AiGenerationRecord.fromJson(stored);
      if (known.submittedWallId == null) return record;
      return record.copyWith(
        submittedWallId: known.submittedWallId,
        submittedAt: known.submittedAt,
        status: known.status,
      );
    } on Object {
      return record;
    }
  }

  int _historyRevision(String key) => _historyRevisions[key] ?? 0;

  Future<void> _saveHistoryRecord(AiGenerationRecord record, int generation) async {
    final String key = _historyKey(record.userId, record.id);
    final int revision = _historyRevisions[key] = _historyRevision(key) + 1;
    _historySavesRunning[key] = (_historySavesRunning[key] ?? 0) + 1;
    try {
      await _serializeOwnerWrite(record.userId, generation, () async {
        await _localStore.write(key, _recordJson(record, pending: true));
        if (!_isCurrentGeneration(record.userId, generation)) return;
        await _trimLocalHistory(record.userId);
      });
      if (!_isCurrentGeneration(record.userId, generation)) return;
      await firestoreClient
          .setDoc(
            FirebaseCollections.aiGenerations,
            record.reportTargetFirestoreDocId,
            record.toJson(),
            merge: true,
            sourceTag: 'ai.history.save',
          )
          .timeout(_requestTimeout);
      await _markHistorySynced(record, generation, revision);
    } finally {
      final int running = (_historySavesRunning[key] ?? 1) - 1;
      if (running <= 0) {
        _historySavesRunning.remove(key);
      } else {
        _historySavesRunning[key] = running;
      }
    }
  }

  /// Retries local history writes still marked `_syncState: 'pending'` (for example after an offline generation
  /// or submission). Returns the records that transitioned from pending to synced.
  Future<List<AiGenerationRecord>> retryPendingHistorySync({required String userId, int limit = 50}) async {
    if (userId.trim().isEmpty || limit <= 0) return const <AiGenerationRecord>[];
    final int generation = _generationFor(userId);
    final List<AiGenerationRecord> pending = await _fetchPendingHistory(userId: userId, limit: limit);
    if (pending.isEmpty || !_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
    final List<AiGenerationRecord> synced = <AiGenerationRecord>[];
    for (final AiGenerationRecord captured in pending) {
      if (!_isCurrentGeneration(userId, generation)) break;
      try {
        // An earlier write in this loop can take seconds. Send what is stored now, not the copy read before it.
        final String key = _historyKey(userId, captured.id);
        // A save in flight sends its own copy. It can still be waiting for the disk, so the stored copy may be older.
        if (_historySavesRunning.containsKey(key)) continue;
        final int revision = _historyRevision(key);
        final Map<String, Object?>? stored = await _localStore.read(key);
        if (!_isCurrentGeneration(userId, generation)) break;
        if (stored == null || stored['_syncState'] != 'pending' || revision != _historyRevision(key)) continue;
        final AiGenerationRecord record = AiGenerationRecord.fromJson(stored);
        await firestoreClient
            .setDoc(
              FirebaseCollections.aiGenerations,
              record.reportTargetFirestoreDocId,
              record.toJson(),
              merge: true,
              sourceTag: 'ai.history.retry_pending',
            )
            .timeout(_effectiveHistoryTimeout);
        _historyRetryWrites[key] = (_historyRetryWrites[key] ?? 0) + 1;
        if (!_isCurrentGeneration(userId, generation)) break;
        await _markHistorySynced(record, generation, revision);
        if (revision == _historyRevision(key)) synced.add(record);
      } on Object {
        // Leave `_syncState: 'pending'` intact so the next reconnect/fetch retries it.
      }
    }
    return synced;
  }

  Future<List<AiGenerationRecord>> fetchHistory({required String userId, int limit = 50}) =>
      _fetchHistoryInternal(userId: userId, limit: limit, incremental: true);

  /// Fetches the authoritative full history window (used on explicit pull-to-refresh to reconcile deletions).
  Future<List<AiGenerationRecord>> fetchFullHistory({required String userId, int limit = 50}) =>
      _fetchHistoryInternal(userId: userId, limit: limit, incremental: false);

  Future<List<AiGenerationRecord>> _fetchHistoryInternal({
    required String userId,
    required int limit,
    required bool incremental,
  }) async {
    final int generation = _generationFor(userId);
    final Map<String, int> revisionsBefore = Map<String, int>.of(_historyRevisions);
    final Set<String> savingAtStart = _historySavesRunning.keys.toSet();
    Map<String, int> retriesBefore = Map<String, int>.of(_historyRetryWrites);
    // A save that was still running at the start counts too: the server can answer with the copy from before it.
    bool changedSinceStart(String key) =>
        savingAtStart.contains(key) ||
        (revisionsBefore[key] ?? 0) != _historyRevision(key) ||
        (retriesBefore[key] ?? 0) != (_historyRetryWrites[key] ?? 0);
    final ({List<AiGenerationRecord> synced, List<AiGenerationRecord> pending}) localSplit =
        await _readLocalHistorySplit(userId: userId, limit: limit);
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];

    final DateTime? cursor = incremental && localSplit.synced.isNotEmpty ? await _readHistoryCursor(userId) : null;
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];

    final List<AiGenerationRecord> justSynced = await retryPendingHistorySync(userId: userId, limit: limit);
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];

    // The retry above finished before the request below, so its own writes are in the answer.
    retriesBefore = Map<String, int>.of(_historyRetryWrites);
    late final List<AiGenerationRecord> remote;
    try {
      remote = await _fetchRemoteHistory(userId: userId, limit: limit, createdAfter: cursor);
    } catch (_) {
      if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
      final List<AiGenerationRecord> local = await fetchLocalHistory(userId: userId, limit: limit);
      if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
      if (local.isNotEmpty) return local;
      rethrow;
    }
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
    for (final AiGenerationRecord record in remote) {
      _rememberRecord(record);
    }
    final Set<String> remoteIds = <String>{for (final AiGenerationRecord record in remote) record.id};
    // A full page can leave older records out, so only a record inside the page's time range counts as deleted.
    final DateTime? windowStart = remote.length >= limit ? remote.last.createdAt : null;
    final List<AiGenerationRecord> deleted = cursor != null
        ? const <AiGenerationRecord>[]
        : <AiGenerationRecord>[
            for (final AiGenerationRecord record in localSplit.synced)
              if (!remoteIds.contains(record.id) &&
                  (windowStart == null || record.createdAt.isAfter(windowStart)) &&
                  !changedSinceStart(_historyKey(userId, record.id)))
                record,
          ];
    if (remote.isNotEmpty || deleted.isNotEmpty) {
      try {
        await _serializeOwnerWrite(userId, generation, () async {
          for (final AiGenerationRecord record in remote) {
            if (!_isCurrentGeneration(userId, generation)) return;
            final String key = _historyKey(userId, record.id);
            if (changedSinceStart(key) || (await _localStore.read(key))?['_syncState'] == 'pending') continue;
            await _localStore.write(key, _recordJson(record, pending: false));
          }
          for (final AiGenerationRecord record in deleted) {
            if (!_isCurrentGeneration(userId, generation)) return;
            final String key = _historyKey(userId, record.id);
            if (changedSinceStart(key)) continue;
            await _localStore.delete(key);
            _knownRecordsById.remove(record.id);
          }
          if (!_isCurrentGeneration(userId, generation)) return;
          await _writeHistoryCursor(userId, remote, previous: cursor);
          await _trimLocalHistory(userId);
        });
      } on Object {
        // The fetched records still show. The next fetch stores them.
      }
    }
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
    final ({List<AiGenerationRecord> synced, List<AiGenerationRecord> pending}) localNow = await _readLocalHistorySplit(
      userId: userId,
      limit: limit,
    );
    if (!_isCurrentGeneration(userId, generation)) return const <AiGenerationRecord>[];
    final Map<String, AiGenerationRecord> combined = <String, AiGenerationRecord>{
      if (cursor != null)
        for (final AiGenerationRecord record in localSplit.synced) record.id: record,
      for (final AiGenerationRecord record in justSynced) record.id: record,
      for (final AiGenerationRecord record in remote) record.id: record,
      // A record saved during this fetch is newer on disk than in the answer above.
      for (final AiGenerationRecord record in localNow.synced)
        if (changedSinceStart(_historyKey(userId, record.id))) record.id: record,
      for (final AiGenerationRecord record in localNow.pending) record.id: record,
    };
    final List<AiGenerationRecord> result = combined.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result.take(limit).toList(growable: false);
  }

  Future<List<AiGenerationRecord>> fetchLocalHistory({required String userId, int limit = 50}) async {
    if (userId.trim().isEmpty || limit <= 0) return const <AiGenerationRecord>[];
    final String prefix = 'history/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<AiGenerationRecord> result = <AiGenerationRecord>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      try {
        final AiGenerationRecord record = AiGenerationRecord.fromJson(entry.value);
        if (record.userId == userId && record.id.isNotEmpty) {
          _rememberRecord(record);
          result.add(record);
        }
      } on Object {
        continue;
      }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result.take(limit).toList(growable: false);
  }

  Future<({List<AiGenerationRecord> synced, List<AiGenerationRecord> pending})> _readLocalHistorySplit({
    required String userId,
    required int limit,
  }) async {
    if (userId.trim().isEmpty || limit <= 0) {
      return (synced: const <AiGenerationRecord>[], pending: const <AiGenerationRecord>[]);
    }
    final String prefix = 'history/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<AiGenerationRecord> synced = <AiGenerationRecord>[];
    final List<AiGenerationRecord> pending = <AiGenerationRecord>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      try {
        final AiGenerationRecord record = AiGenerationRecord.fromJson(entry.value);
        if (record.userId != userId || record.id.isEmpty) continue;
        _rememberRecord(record);
        if (entry.value['_syncState'] == 'pending') {
          pending.add(record);
        } else {
          synced.add(record);
        }
      } on Object {
        continue;
      }
    }
    synced.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    pending.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return (synced: synced.take(limit).toList(growable: false), pending: pending.take(limit).toList(growable: false));
  }

  Future<List<AiGenerationRecord>> _fetchPendingHistory({required String userId, required int limit}) async {
    if (limit <= 0) return const <AiGenerationRecord>[];
    final String prefix = 'history/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<AiGenerationRecord> result = <AiGenerationRecord>[];
    for (final MapEntry<String, Map<String, Object?>> entry in records.entries) {
      if (!entry.key.startsWith(prefix) || entry.value['_syncState'] != 'pending') continue;
      try {
        final AiGenerationRecord record = AiGenerationRecord.fromJson(entry.value);
        if (record.userId == userId && record.id.isNotEmpty) result.add(record);
      } on Object {
        continue;
      }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result.take(limit).toList(growable: false);
  }

  /// Marks [record] synced unless it was saved again after [revision]. The newer save marks itself.
  Future<void> _markHistorySynced(AiGenerationRecord record, int generation, int revision) =>
      _serializeOwnerWrite(record.userId, generation, () async {
        final String key = _historyKey(record.userId, record.id);
        if (revision != _historyRevision(key)) return;
        await _localStore.write(key, _recordJson(record, pending: false));
      });

  /// The newest server record that a finished fetch stored. Null until one full fetch succeeds: a generation saved on
  /// this device says nothing about the older records on the server.
  Future<DateTime?> _readHistoryCursor(String userId) async {
    try {
      final Map<String, Object?>? stored = await _localStore.read(_historyCursorKey(userId));
      final int? fullAtMs = parseInt(stored?['fullAtMs']);
      if (fullAtMs == null) return null;
      final int ageMs = DateTime.now().millisecondsSinceEpoch - fullAtMs;
      if (ageMs < 0 || ageMs >= _fullHistoryInterval.inMilliseconds) return null;
      return parseDateTime(stored?['newestCreatedAt'])?.toUtc();
    } on Object {
      return null;
    }
  }

  Future<void> _writeHistoryCursor(
    String userId,
    List<AiGenerationRecord> remote, {
    required DateTime? previous,
  }) async {
    DateTime? newest = previous;
    for (final AiGenerationRecord record in remote) {
      if (newest == null || record.createdAt.isAfter(newest)) newest = record.createdAt;
    }
    if (newest == null || newest == previous) return;
    final Map<String, Object?>? stored = previous == null ? null : await _localStore.read(_historyCursorKey(userId));
    await _localStore.write(_historyCursorKey(userId), <String, Object?>{
      'newestCreatedAt': newest.toUtc().toIso8601String(),
      'fullAtMs': previous == null ? DateTime.now().millisecondsSinceEpoch : stored?['fullAtMs'],
    });
  }

  Future<String?> loadPrompt({required String userId}) async {
    if (userId.trim().isEmpty) return null;
    final Map<String, Object?>? record = await _localStore.read(_promptKey(userId));
    if (record == null || record['owner'] != userId || record['prompt'] is! String) return null;
    return record['prompt']! as String;
  }

  Future<void> savePrompt({required String userId, required String prompt}) async {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
    final int generation = _generationFor(userId);
    await _serializeOwnerWrite(
      userId,
      generation,
      () => _localStore.write(_promptKey(userId), <String, Object?>{'owner': userId, 'prompt': prompt}),
    );
  }

  Future<void> clearForUser(String userId) async {
    if (userId.trim().isEmpty) return;
    final int generation = _generationFor(userId) + 1;
    _ownerGenerations[userId] = generation;
    _knownRecordsById.removeWhere((_, AiGenerationRecord record) => record.userId == userId);
    await _serializeOwnerWrite(userId, generation, () async {
      final String encoded = Uri.encodeComponent(userId);
      final List<String> prefixes = <String>['history/$encoded/', 'pending_job/$encoded/', 'queued_job/$encoded/'];
      final Map<String, Map<String, Object?>> records = await _localStore.readAll();
      for (final String key in records.keys) {
        if (prefixes.any(key.startsWith)) {
          await _localStore.delete(key);
        }
      }
      await _localStore.delete(_promptKey(userId));
      await _localStore.delete(_draftKey(userId));
      await _localStore.delete(_historyCursorKey(userId));
    });
  }

  Future<void> _trimLocalHistory(String userId) async {
    final String prefix = 'history/${Uri.encodeComponent(userId)}/';
    final Map<String, Map<String, Object?>> records = await _localStore.readAll();
    final List<MapEntry<String, Map<String, Object?>>> owned = records.entries
        .where((entry) => entry.key.startsWith(prefix))
        .toList(growable: false);
    owned.sort((a, b) => (b.value['createdAt']?.toString() ?? '').compareTo(a.value['createdAt']?.toString() ?? ''));
    for (final entry in owned.skip(maxLocalHistoryRecords)) {
      await _localStore.delete(entry.key);
    }
  }

  static Map<String, Object?> _recordJson(AiGenerationRecord record, {required bool pending}) => <String, Object?>{
    ...record.toJson(),
    'createdAt': record.createdAt.toUtc().toIso8601String(),
    'submittedAt': record.submittedAt?.toUtc().toIso8601String(),
    '_syncState': pending ? 'pending' : 'synced',
  };

  static String _historyKey(String userId, String generationId) =>
      'history/${Uri.encodeComponent(userId)}/${Uri.encodeComponent(generationId)}';

  static String _historyCursorKey(String userId) => 'history_cursor/${Uri.encodeComponent(userId)}';

  static String _promptKey(String userId) => 'prompt/${Uri.encodeComponent(userId)}';

  static String _draftKey(String userId) => 'draft/${Uri.encodeComponent(userId)}';

  static String _pendingJobKey(String userId, String chargeTxId) =>
      'pending_job/${Uri.encodeComponent(userId)}/${Uri.encodeComponent(chargeTxId)}';

  static String _queuedJobKey(String userId, String queuedId) =>
      'queued_job/${Uri.encodeComponent(userId)}/${Uri.encodeComponent(queuedId)}';

  Future<List<AiGenerationRecord>> _fetchRemoteHistory({
    required String userId,
    int limit = 50,
    DateTime? createdAfter,
  }) async {
    final Duration timeout = _effectiveHistoryTimeout;
    final List<FirestoreFilter> filters = <FirestoreFilter>[
      FirestoreFilter(field: 'userId', op: FirestoreFilterOp.isEqualTo, value: userId),
      if (createdAfter != null)
        FirestoreFilter(field: 'createdAt', op: FirestoreFilterOp.isGreaterThan, value: createdAfter.toUtc()),
    ];
    try {
      final rows = await firestoreClient
          .query<AiGenerationRecord>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.aiGenerations,
              sourceTag: createdAfter != null ? 'ai.history.fetch.incremental' : 'ai.history.fetch',
              filters: filters,
              orderBy: <FirestoreOrderBy>[const FirestoreOrderBy(field: 'createdAt', descending: true)],
              limit: limit,
              // A full fetch decides which local records were deleted, so the SDK's disk cache must not answer it.
              cachePolicy: createdAfter == null ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.networkOnly,
              dedupeWindowMs: createdAfter == null ? 0 : 2000,
            ),
            (data, docId) => AiGenerationRecord.fromJson(data, fallbackId: docId),
          )
          .timeout(timeout);
      return rows;
    } on FirestoreError catch (error) {
      if (error.code != 'failed-precondition') {
        rethrow;
      }
      final fallbackRows = await firestoreClient
          .query<AiGenerationRecord>(
            FirestoreQuerySpec(
              collection: FirebaseCollections.aiGenerations,
              sourceTag: 'ai.history.fetch.missing_index_fallback',
              filters: <FirestoreFilter>[
                FirestoreFilter(field: 'userId', op: FirestoreFilterOp.isEqualTo, value: userId),
              ],
              cachePolicy: createdAfter == null ? FirestoreCachePolicy.serverOnly : FirestoreCachePolicy.networkOnly,
              dedupeWindowMs: createdAfter == null ? 0 : 2000,
            ),
            (data, docId) => AiGenerationRecord.fromJson(data, fallbackId: docId),
          )
          .timeout(timeout);
      fallbackRows.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final List<AiGenerationRecord> filtered = createdAfter == null
          ? fallbackRows
          : fallbackRows.where((record) => record.createdAt.isAfter(createdAfter)).toList(growable: false);
      if (limit <= 0 || filtered.length <= limit) {
        return filtered;
      }
      return filtered.sublist(0, limit);
    }
  }

  Future<AiGenerationRecord?> _fetchById(String generationId) {
    return firestoreClient.getById<AiGenerationRecord>(
      FirebaseCollections.aiGenerations,
      generationId,
      (data, docId) => AiGenerationRecord.fromJson(data, fallbackId: docId),
      sourceTag: 'ai.history.fetch_by_id',
    );
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    bool retryOnTimeout = false,
    bool retryProviderFailure = false,
  }) async {
    final token = await _currentUser?.getIdToken();
    if (token == null || token.trim().isEmpty) {
      throw AiGenerationApiException(message: 'Please sign in to continue.', code: 'unauthorized', statusCode: 401);
    }

    Future<http.Response> send() => PerformanceProbe.measure(
      'http',
      'ai.generate$path',
      () => _client
          .post(
            Uri.parse('$_apiBase$path'),
            headers: <String, String>{
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_requestTimeout),
    );

    for (int attempt = 0; ; attempt++) {
      try {
        return await _postOnce(send, retryOnTimeout: retryOnTimeout);
      } on AiGenerationApiException catch (error) {
        if (!retryProviderFailure || !error.isProviderFailure || attempt >= _providerRetryDelays.length) rethrow;
        await Future<void>.delayed(_providerRetryDelays[attempt]);
      }
    }
  }

  Future<Map<String, dynamic>> _postOnce(Future<http.Response> Function() send, {required bool retryOnTimeout}) async {
    http.Response response;
    try {
      response = await send();
    } on TimeoutException {
      // The worker stores the finished image under the charge id, so a retry returns it instead of a second image.
      if (!retryOnTimeout) rethrow;
      response = await send();
    } on SocketException {
      if (!retryOnTimeout) rethrow;
      response = await send();
    } on HandshakeException {
      if (!retryOnTimeout) rethrow;
      response = await send();
    } on http.ClientException {
      if (!retryOnTimeout) rethrow;
      response = await send();
    }

    Map<String, dynamic> payload = <String, dynamic>{};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        payload = decoded;
      }
    } catch (_) {
      payload = <String, dynamic>{};
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiGenerationApiException(
        message: (payload['message'] ?? 'Unable to process AI request').toString(),
        code: (payload['error'] ?? 'invalid_response').toString(),
        statusCode: response.statusCode,
      );
    }
    return payload;
  }

  Map<String, dynamic>? _decodeNestedResult(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return <String, dynamic>{for (final MapEntry<Object?, Object?> e in raw.entries) e.key.toString(): e.value};
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  AiGenerationRecord _recordFromApiResponse({
    required Map<String, dynamic> data,
    required String userId,
    required String prompt,
    required AiStylePreset stylePreset,
    required AiQualityTier qualityTier,
    required AiChargeMode chargeMode,
    required int coinsSpent,
    String? parentGenerationId,
    String? remixOf,
  }) {
    final imageUrls = data['imageUrls'] is Map<String, dynamic>
        ? data['imageUrls'] as Map<String, dynamic>
        : <String, dynamic>{};
    final imageUrl = imageUrls['imageUrl'];
    final watermarkedImageUrl = imageUrls['watermarkedImageUrl'] ?? imageUrl;
    final Object? rawThumb = imageUrls['thumbnailUrl'] ?? data['thumbnailUrl'];
    final String? thumbnailUrl = rawThumb is String && rawThumb.trim().isNotEmpty ? rawThumb.trim() : null;
    final generationId = data['generationId'];
    if (generationId is! String ||
        generationId.trim().isEmpty ||
        imageUrl is! String ||
        imageUrl.trim().isEmpty ||
        watermarkedImageUrl is! String) {
      throw AiGenerationApiException(
        message: 'AI generation response was incomplete. Please retry.',
        code: 'invalid_response',
        statusCode: 502,
      );
    }

    final responseQualityTier = AiQualityTier.fromApiValue((data['qualityTier'] ?? qualityTier.apiValue).toString());

    return AiGenerationRecord(
      id: generationId,
      userId: userId,
      createdAt: DateTime.now().toUtc(),
      prompt: prompt,
      format: data['format']?.toString(),
      foldedPrompt: data['foldedPrompt']?.toString(),
      revealedPrompt: data['revealedPrompt']?.toString(),
      stylePreset: stylePreset,
      qualityTier: responseQualityTier,
      provider: (data['provider'] ?? 'unknown').toString(),
      model: (data['model'] ?? '').toString(),
      seed: parseInt(data['seed']) ?? 0,
      width: parseInt(data['width']) ?? 1080,
      height: parseInt(data['height']) ?? 1920,
      imageUrl: imageUrl,
      watermarkedImageUrl: watermarkedImageUrl,
      thumbnailUrl: thumbnailUrl,
      chargeMode: chargeMode,
      coinsSpent: coinsSpent,
      status: 'success',
      parentGenerationId: parentGenerationId,
      remixOf: remixOf,
    );
  }
}
