import 'package:Prism/core/wallpaper/parse_helpers.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_charge_mode.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_quality_tier.dart';
import 'package:Prism/features/ai_wallpaper/domain/entities/ai_style_preset.dart';

class AiGenerationRecord {
  const AiGenerationRecord({
    required this.id,
    required this.userId,
    required this.createdAt,
    required this.prompt,
    required this.stylePreset,
    required this.qualityTier,
    required this.provider,
    required this.model,
    required this.seed,
    required this.width,
    required this.height,
    required this.imageUrl,
    required this.watermarkedImageUrl,
    this.thumbnailUrl,
    required this.chargeMode,
    required this.coinsSpent,
    required this.status,
    this.parentGenerationId,
    this.submittedWallId,
    this.submittedAt,
    this.remixOf,
    this.format,
    this.foldedPrompt,
    this.revealedPrompt,
    this.challengeId,
    this.challengeTheme,
    this.firestoreDocId,
  });

  final String id;

  /// The Firestore document path identity, which can differ from the API/history id.
  final String? firestoreDocId;

  String get reportTargetFirestoreDocId => firestoreDocId ?? id;
  final String userId;
  final DateTime createdAt;
  final String prompt;
  final String? format;
  final String? foldedPrompt;
  final String? revealedPrompt;

  bool get isDuoReveal => format == 'duo-reveal';
  final AiStylePreset stylePreset;
  final AiQualityTier qualityTier;
  final String provider;
  final String model;
  final int seed;
  final int width;
  final int height;
  final String imageUrl;
  final String watermarkedImageUrl;
  final String? thumbnailUrl;
  final AiChargeMode chargeMode;
  final int coinsSpent;
  final String status;
  final String? parentGenerationId;
  final String? submittedWallId;
  final DateTime? submittedAt;

  /// Firestore doc id of the wall this generation remixed, if any.
  final String? remixOf;
  final String? challengeId;
  final String? challengeTheme;

  String displayUrl({required bool isPremium}) => isPremium ? imageUrl : watermarkedImageUrl;

  String thumbnailDisplayUrl({required bool isPremium}) {
    final String? thumb = thumbnailUrl?.trim();
    if (thumb != null && thumb.isNotEmpty) return thumb;
    return displayUrl(isPremium: isPremium);
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      if (firestoreDocId != null) 'firestoreDocId': firestoreDocId,
      'userId': userId,
      'createdAt': createdAt.toUtc(),
      'prompt': prompt,
      if (format != null) 'format': format,
      if (foldedPrompt != null) 'foldedPrompt': foldedPrompt,
      if (revealedPrompt != null) 'revealedPrompt': revealedPrompt,
      'stylePreset': stylePreset.apiValue,
      'qualityTier': qualityTier.apiValue,
      'provider': provider,
      'model': model,
      'seed': seed,
      'width': width,
      'height': height,
      'imageUrl': imageUrl,
      'watermarkedImageUrl': watermarkedImageUrl,
      if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      'chargeMode': chargeMode.value,
      'coinsSpent': coinsSpent,
      'status': status,
      'parentGenerationId': parentGenerationId,
      'submittedWallId': submittedWallId,
      'submittedAt': submittedAt?.toUtc(),
      'remixOf': remixOf,
      'challengeId': challengeId,
      'challengeTheme': challengeTheme,
    };
  }

  factory AiGenerationRecord.fromJson(Map<String, dynamic> json, {String? fallbackId}) {
    DateTime parseDate(Object? raw) => parseDateTime(raw)?.toUtc() ?? DateTime.now().toUtc();
    final Object? rawImageUrls = json['imageUrls'];
    final Object? nestedThumb = rawImageUrls is Map ? rawImageUrls['thumbnailUrl'] : null;

    return AiGenerationRecord(
      id: parseString(json['id'] ?? fallbackId),
      firestoreDocId: fallbackId ?? _nonEmptyOrNull(json['firestoreDocId']),
      userId: parseString(json['userId']),
      createdAt: parseDate(json['createdAt']),
      prompt: parseString(json['prompt']),
      format: _nonEmptyOrNull(json['format']),
      foldedPrompt: _nonEmptyOrNull(json['foldedPrompt']),
      revealedPrompt: _nonEmptyOrNull(json['revealedPrompt']),
      stylePreset: AiStylePreset.fromApiValue(parseString(json['stylePreset'], fallback: 'abstract')),
      qualityTier: AiQualityTier.fromApiValue(parseString(json['qualityTier'], fallback: 'balanced')),
      provider: parseString(json['provider']),
      model: parseString(json['model']),
      seed: parseInt(json['seed']) ?? 0,
      width: parseInt(json['width']) ?? 0,
      height: parseInt(json['height']) ?? 0,
      imageUrl: parseString(json['imageUrl']),
      watermarkedImageUrl: parseString(json['watermarkedImageUrl'] ?? json['imageUrl']),
      thumbnailUrl: _nonEmptyOrNull(json['thumbnailUrl'] ?? nestedThumb),
      chargeMode: AiChargeMode.fromValue(json['chargeMode']?.toString()),
      coinsSpent: parseInt(json['coinsSpent']) ?? 0,
      status: parseString(json['status'], fallback: 'success'),
      parentGenerationId: json['parentGenerationId']?.toString(),
      submittedWallId: json['submittedWallId']?.toString(),
      submittedAt: json['submittedAt'] == null ? null : parseDate(json['submittedAt']),
      remixOf: _nonEmptyOrNull(json['remixOf']),
      challengeId: _nonEmptyOrNull(json['challengeId']),
      challengeTheme: _nonEmptyOrNull(json['challengeTheme']),
    );
  }

  AiGenerationRecord copyWith({
    AiChargeMode? chargeMode,
    int? coinsSpent,
    String? submittedWallId,
    DateTime? submittedAt,
    String? status,
    String? remixOf,
    String? challengeId,
    String? challengeTheme,
  }) {
    return AiGenerationRecord(
      id: id,
      firestoreDocId: firestoreDocId,
      userId: userId,
      createdAt: createdAt,
      prompt: prompt,
      format: format,
      foldedPrompt: foldedPrompt,
      revealedPrompt: revealedPrompt,
      stylePreset: stylePreset,
      qualityTier: qualityTier,
      provider: provider,
      model: model,
      seed: seed,
      width: width,
      height: height,
      imageUrl: imageUrl,
      watermarkedImageUrl: watermarkedImageUrl,
      thumbnailUrl: thumbnailUrl,
      chargeMode: chargeMode ?? this.chargeMode,
      coinsSpent: coinsSpent ?? this.coinsSpent,
      status: status ?? this.status,
      parentGenerationId: parentGenerationId,
      submittedWallId: submittedWallId ?? this.submittedWallId,
      submittedAt: submittedAt ?? this.submittedAt,
      remixOf: remixOf ?? this.remixOf,
      challengeId: challengeId ?? this.challengeId,
      challengeTheme: challengeTheme ?? this.challengeTheme,
    );
  }
}

String? _nonEmptyOrNull(Object? raw) {
  final String value = raw?.toString().trim() ?? '';
  return value.isEmpty ? null : value;
}
