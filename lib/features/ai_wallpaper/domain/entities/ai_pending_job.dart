import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_generation_record.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';
import 'package:Prism/features/wall_remix/domain/wall_remix.dart';

/// Persisted before `POST /api/ai/generations` (or `/variations`) so a 3G drop, app kill,
/// or `409 charge_in_progress` can recover the server-side result instead of prematurely
/// refunding or losing the user's wallpaper.
class PendingAiJob {
  const PendingAiJob({
    required this.userId,
    required this.chargeTxId,
    required this.prompt,
    required this.stylePreset,
    required this.qualityTier,
    required this.targetSize,
    required this.chargeMode,
    required this.coinsSpent,
    required this.createdAtMs,
    this.operationId,
    this.format,
    this.foldedPrompt,
    this.revealedPrompt,
    this.remixOf,
    this.parentGenerationId,
    this.challengeId,
    this.challengeTheme,
  });

  final String userId;
  final String chargeTxId;
  final String prompt;
  final AiStylePreset stylePreset;
  final AiQualityTier qualityTier;
  final String targetSize;
  final AiChargeMode chargeMode;
  final int coinsSpent;
  final int createdAtMs;
  final String? operationId;
  final String? format;
  final String? foldedPrompt;
  final String? revealedPrompt;
  final String? remixOf;
  final String? parentGenerationId;
  final String? challengeId;
  final String? challengeTheme;

  bool get isVariation => parentGenerationId != null && parentGenerationId!.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
    'userId': userId,
    'chargeTxId': chargeTxId,
    'prompt': prompt,
    'stylePreset': stylePreset.apiValue,
    'qualityTier': qualityTier.apiValue,
    'targetSize': targetSize,
    'chargeMode': chargeMode.value,
    'coinsSpent': coinsSpent,
    'createdAtMs': createdAtMs,
    if (operationId != null) 'operationId': operationId,
    if (format != null) 'format': format,
    if (foldedPrompt != null) 'foldedPrompt': foldedPrompt,
    if (revealedPrompt != null) 'revealedPrompt': revealedPrompt,
    if (remixOf != null) 'remixOf': remixOf,
    if (parentGenerationId != null) 'parentGenerationId': parentGenerationId,
    if (challengeId != null) 'challengeId': challengeId,
    if (challengeTheme != null) 'challengeTheme': challengeTheme,
  };

  static PendingAiJob? fromJson(Map<String, Object?> json) {
    final String userId = parseString(json['userId']);
    final String chargeTxId = parseString(json['chargeTxId']);
    if (userId.isEmpty || chargeTxId.isEmpty) return null;
    return PendingAiJob(
      userId: userId,
      chargeTxId: chargeTxId,
      prompt: parseString(json['prompt']),
      stylePreset: AiStylePreset.fromApiValue(parseString(json['stylePreset'], fallback: 'abstract')),
      qualityTier: AiQualityTier.fromApiValue(parseString(json['qualityTier'], fallback: 'fast')),
      targetSize: parseString(json['targetSize'], fallback: '1080x1920'),
      chargeMode: AiChargeMode.fromValue(json['chargeMode']?.toString()),
      coinsSpent: parseInt(json['coinsSpent']) ?? 0,
      createdAtMs: parseInt(json['createdAtMs']) ?? 0,
      operationId: _nonEmpty(json['operationId']),
      format: _nonEmpty(json['format']),
      foldedPrompt: _nonEmpty(json['foldedPrompt']),
      revealedPrompt: _nonEmpty(json['revealedPrompt']),
      remixOf: _nonEmpty(json['remixOf']),
      parentGenerationId: _nonEmpty(json['parentGenerationId']),
      challengeId: _nonEmpty(json['challengeId']),
      challengeTheme: _nonEmpty(json['challengeTheme']),
    );
  }
}

/// Offline-queued AI generation request persisted locally until connectivity returns.
///
/// [id] is also the request id of its coin charge, so submitting the same item twice charges once.
class QueuedAiGeneration {
  const QueuedAiGeneration({
    required this.id,
    required this.userId,
    required this.prompt,
    required this.stylePreset,
    required this.qualityTier,
    required this.targetSize,
    required this.createdAtMs,
    this.format,
    this.foldedPrompt,
    this.revealedPrompt,
    this.remixOf,
    this.challengeId,
    this.challengeTheme,
    this.chargeStarted = false,
    this.cancelledAtMs,
  });

  final String id;
  final String userId;
  final String prompt;
  final AiStylePreset stylePreset;
  final AiQualityTier qualityTier;
  final String targetSize;
  final int createdAtMs;
  final String? format;
  final String? foldedPrompt;
  final String? revealedPrompt;
  final String? remixOf;
  final String? challengeId;
  final String? challengeTheme;

  /// The coins of [id] may be spent. Set before the charge is sent, so it also holds when the answer is lost.
  final bool chargeStarted;

  /// The user cancelled it after [chargeStarted]. It stays on disk, out of sight, until its charge is settled.
  final int? cancelledAtMs;

  bool get cancelled => cancelledAtMs != null;

  bool get isDuoReveal => format == 'duo-reveal';

  /// The id of the request that replaces this one after its charge was refunded. It is always the same for one
  /// [id], so a replacement written twice is still one request and one charge.
  String get nextChargeId {
    final RegExpMatch? retry = RegExp(r'^(.*)-r(\d+)$').firstMatch(id);
    return retry == null ? '$id-r1' : '${retry.group(1)}-r${int.parse(retry.group(2)!) + 1}';
  }

  /// The same request under a new charge, for when the charge of [id] was refunded.
  QueuedAiGeneration withId(String id) => _copy(id: id);

  QueuedAiGeneration withChargeStarted() => _copy(chargeStarted: true);

  QueuedAiGeneration asCancelled({required int atMs}) => _copy(chargeStarted: chargeStarted, cancelledAtMs: atMs);

  QueuedAiGeneration _copy({String? id, bool chargeStarted = false, int? cancelledAtMs}) => QueuedAiGeneration(
    id: id ?? this.id,
    userId: userId,
    prompt: prompt,
    stylePreset: stylePreset,
    qualityTier: qualityTier,
    targetSize: targetSize,
    createdAtMs: createdAtMs,
    format: format,
    foldedPrompt: foldedPrompt,
    revealedPrompt: revealedPrompt,
    remixOf: remixOf,
    challengeId: challengeId,
    challengeTheme: challengeTheme,
    chargeStarted: chargeStarted,
    cancelledAtMs: cancelledAtMs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'userId': userId,
    'prompt': prompt,
    'stylePreset': stylePreset.apiValue,
    'qualityTier': qualityTier.apiValue,
    'targetSize': targetSize,
    'createdAtMs': createdAtMs,
    if (format != null) 'format': format,
    if (foldedPrompt != null) 'foldedPrompt': foldedPrompt,
    if (revealedPrompt != null) 'revealedPrompt': revealedPrompt,
    if (remixOf != null) 'remixOf': remixOf,
    if (challengeId != null) 'challengeId': challengeId,
    if (challengeTheme != null) 'challengeTheme': challengeTheme,
    if (chargeStarted) 'chargeStarted': true,
    if (cancelledAtMs != null) 'cancelledAtMs': cancelledAtMs,
  };

  static QueuedAiGeneration? fromJson(Map<String, Object?> json) {
    final String id = parseString(json['id']);
    final String userId = parseString(json['userId']);
    final String prompt = parseString(json['prompt']);
    if (id.isEmpty || userId.isEmpty || prompt.isEmpty) return null;
    return QueuedAiGeneration(
      id: id,
      userId: userId,
      prompt: prompt,
      stylePreset: AiStylePreset.fromApiValue(parseString(json['stylePreset'], fallback: 'abstract')),
      qualityTier: AiQualityTier.fromApiValue(parseString(json['qualityTier'], fallback: 'fast')),
      targetSize: parseString(json['targetSize'], fallback: '1080x1920'),
      createdAtMs: parseInt(json['createdAtMs']) ?? 0,
      format: _nonEmpty(json['format']),
      foldedPrompt: _nonEmpty(json['foldedPrompt']),
      revealedPrompt: _nonEmpty(json['revealedPrompt']),
      remixOf: _nonEmpty(json['remixOf']),
      challengeId: _nonEmpty(json['challengeId']),
      challengeTheme: _nonEmpty(json['challengeTheme']),
      chargeStarted: json['chargeStarted'] == true,
      cancelledAtMs: parseInt(json['cancelledAtMs']),
    );
  }
}

/// Persisted compose draft covering prompt, style, tier, duo fields, and remix link.
class AiComposeDraft {
  const AiComposeDraft({
    required this.prompt,
    required this.stylePreset,
    required this.qualityTier,
    this.duoReveal = false,
    this.foldedPrompt = '',
    this.revealedPrompt = '',
    this.remixSeed,
  });

  final String prompt;
  final AiStylePreset stylePreset;
  final AiQualityTier qualityTier;
  final bool duoReveal;
  final String foldedPrompt;
  final String revealedPrompt;
  final AiRemixSeed? remixSeed;

  Map<String, Object?> toJson({required String owner}) => <String, Object?>{
    'owner': owner,
    'prompt': prompt,
    'stylePreset': stylePreset.apiValue,
    'qualityTier': qualityTier.apiValue,
    'duoReveal': duoReveal,
    'foldedPrompt': foldedPrompt,
    'revealedPrompt': revealedPrompt,
    if (remixSeed != null)
      'remix': <String, Object?>{
        'wallDocId': remixSeed!.wallDocId,
        'title': remixSeed!.title,
        'creatorName': remixSeed!.creatorName,
        'thumbnailUrl': remixSeed!.thumbnailUrl,
        'prompt': remixSeed!.prompt,
        'sourceType': remixSeed!.sourceType.name,
        if (remixSeed!.style != null) 'style': remixSeed!.style!.apiValue,
        if (remixSeed!.model != null) 'model': remixSeed!.model,
      },
  };

  static AiComposeDraft? fromJson(Map<String, Object?> json, {required String expectedOwner}) {
    if (json['owner'] != expectedOwner) return null;
    AiRemixSeed? seed;
    final Object? rawRemix = json['remix'];
    if (rawRemix is Map) {
      final String wallDocId = parseString(rawRemix['wallDocId']);
      final String remixPrompt = parseString(rawRemix['prompt']);
      if (wallDocId.isNotEmpty && remixPrompt.isNotEmpty) {
        final String sourceName = parseString(rawRemix['sourceType']);
        final RemixSourceType sourceType = RemixSourceType.values.firstWhere(
          (RemixSourceType type) => type.name == sourceName,
          orElse: () => RemixSourceType.user,
        );
        final String? styleRaw = _nonEmpty(rawRemix['style']);
        seed = AiRemixSeed(
          wallDocId: wallDocId,
          title: parseString(rawRemix['title']),
          creatorName: parseString(rawRemix['creatorName']),
          thumbnailUrl: parseString(rawRemix['thumbnailUrl']),
          prompt: remixPrompt,
          sourceType: sourceType,
          style: styleRaw == null ? null : AiStylePreset.fromApiValue(styleRaw),
          model: _nonEmpty(rawRemix['model']),
        );
      }
    }
    return AiComposeDraft(
      prompt: parseString(json['prompt']),
      stylePreset: AiStylePreset.fromApiValue(parseString(json['stylePreset'], fallback: 'abstract')),
      qualityTier: AiQualityTier.fromApiValue(parseString(json['qualityTier'], fallback: 'fast')),
      duoReveal: json['duoReveal'] == true,
      foldedPrompt: parseString(json['foldedPrompt']),
      revealedPrompt: parseString(json['revealedPrompt']),
      remixSeed: seed,
    );
  }
}

sealed class AiChargeRecoveryResult {
  const AiChargeRecoveryResult();
}

final class AiChargeRecovered extends AiChargeRecoveryResult {
  const AiChargeRecovered(this.record);

  final AiGenerationRecord record;
}

final class AiChargeStillRunning extends AiChargeRecoveryResult {
  const AiChargeStillRunning();
}

final class AiChargeTerminalFailure extends AiChargeRecoveryResult {
  const AiChargeTerminalFailure({required this.status});

  final String status;
}

final class AiChargeNotStarted extends AiChargeRecoveryResult {
  const AiChargeNotStarted();
}

final class AiChargeLegacyUnsupported extends AiChargeRecoveryResult {
  const AiChargeLegacyUnsupported();
}

final class AiChargeTransientError extends AiChargeRecoveryResult {
  const AiChargeTransientError(this.error);

  final Object error;
}

String? _nonEmpty(Object? raw) {
  final String value = raw?.toString().trim() ?? '';
  return value.isEmpty ? null : value;
}
