import 'dart:convert';

import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';

typedef PublicProfileSnapshotWall = ({WallDocDto doc, String? documentId});
typedef CachedRelationPageSnapshot = ({RelationPage page, int cachedAtMs, Set<String> blockedUids});

class PublicProfileSnapshotCodec {
  const PublicProfileSnapshotCodec._();

  static Map<String, Object?> encodeSummaries(Iterable<UserSummaryEntity> items, {required bool hasMore}) =>
      <String, Object?>{
        'itemsJson': jsonEncode(
          items
              .map(
                (item) => <String, Object?>{
                  'id': item.id,
                  'name': item.name,
                  'username': item.username,
                  'profilePhoto': item.profilePhoto,
                  'isFollowedByCurrentUser': item.isFollowedByCurrentUser,
                },
              )
              .toList(growable: false),
        ),
        'hasMore': hasMore,
      };

  static List<UserSummaryEntity> decodeSummaries(Map<String, Object?> record) =>
      (jsonDecode(record['itemsJson']! as String) as List<Object?>)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .map(
            (item) => UserSummaryEntity(
              id: item['id'] as String,
              email: '',
              name: item['name'] as String,
              username: item['username'] as String,
              profilePhoto: item['profilePhoto'] as String,
              isFollowedByCurrentUser: item['isFollowedByCurrentUser'] as bool,
            ),
          )
          .toList(growable: false);

  /// [blockedUids] are the users the viewer blocked at the time. The page leaves them out.
  static Map<String, Object?> encodeRelationPage(
    RelationPage page, {
    required int cachedAtMs,
    required Set<String> blockedUids,
  }) {
    final RelationCursor? next = page.next;
    final Map<String, Object?> encoded = <String, Object?>{
      ...encodeSummaries(page.users, hasMore: next != null),
      'cachedAtMs': cachedAtMs,
      'blockedUids': blockedUids.toList(growable: false),
    };
    if (next != null) {
      encoded['nextEdgeId'] = next.edgeId;
      final Object? createdAt = next.createdAt;
      if (createdAt is int) {
        encoded['nextCreatedAtKind'] = 'int';
        encoded['nextCreatedAtValue'] = createdAt;
      } else if (createdAt is String) {
        encoded['nextCreatedAtKind'] = 'string';
        encoded['nextCreatedAtValue'] = createdAt;
      } else if (createdAt is DateTime) {
        encoded['nextCreatedAtKind'] = 'date';
        encoded['nextCreatedAtValue'] = createdAt.toUtc().toIso8601String();
      } else if (createdAt != null) {
        final Object? safe = toJsonSafe(createdAt);
        if (safe is String && DateTime.tryParse(safe) != null) {
          encoded['nextCreatedAtKind'] = 'date';
          encoded['nextCreatedAtValue'] = safe;
        }
      }
    }
    return encoded;
  }

  static CachedRelationPageSnapshot? decodeRelationPage(Map<String, Object?> record) {
    try {
      final List<UserSummaryEntity> users = decodeSummaries(record);
      final Object? rawCachedAt = record['cachedAtMs'];
      final int cachedAtMs = rawCachedAt is int ? rawCachedAt : 0;
      RelationCursor? next;
      final Object? rawEdgeId = record['nextEdgeId'];
      if (rawEdgeId is String && rawEdgeId.isNotEmpty) {
        final Object? kind = record['nextCreatedAtKind'];
        final Object? value = record['nextCreatedAtValue'];
        final Object? createdAt = switch (kind) {
          'int' when value is int => value,
          'string' when value is String => value,
          'date' when value is String => DateTime.tryParse(value)?.toUtc(),
          _ => null,
        };
        next = RelationCursor(createdAt: createdAt, edgeId: rawEdgeId);
      }
      final Object? rawBlocked = record['blockedUids'];
      return (
        page: RelationPage(users: users, next: next),
        cachedAtMs: cachedAtMs,
        blockedUids: rawBlocked is List ? rawBlocked.whereType<String>().toSet() : const <String>{},
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> encodeWalls(Iterable<PublicProfileSnapshotWall> items, {required bool hasMore}) {
    final List<PublicProfileSnapshotWall> walls = items.toList(growable: false);
    return <String, Object?>{
      'itemsJson': jsonEncode(toJsonSafe(walls.map((wall) => wall.doc.toJson()))),
      'documentIdsJson': jsonEncode(walls.map((wall) => wall.documentId).toList(growable: false)),
      'hasMore': hasMore,
    };
  }

  static List<PublicProfileSnapshotWall> decodeWalls(Map<String, Object?> record) {
    final List<WallDocDto> docs = (jsonDecode(record['itemsJson']! as String) as List<Object?>)
        .map((value) => WallDocDto.fromJson(Map<String, dynamic>.from(value as Map)))
        .toList(growable: false);
    final List<Object?>? documentIds = _decodeDocumentIds(record['documentIdsJson'], docs.length);
    return <PublicProfileSnapshotWall>[
      for (int i = 0; i < docs.length; i++) (doc: docs[i], documentId: _documentIdOrNull(documentIds?[i])),
    ];
  }

  /// The document ids are optional metadata. An unreadable list leaves every id unknown, not the walls unreadable.
  static List<Object?>? _decodeDocumentIds(Object? value, int length) {
    if (value is! String) return null;
    try {
      final Object? decoded = jsonDecode(value);
      return decoded is List<Object?> && decoded.length == length ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static String? _documentIdOrNull(Object? value) => value is String && value.isNotEmpty ? value : null;

  static PublicProfileWallEntity wallFromDto(WallDocDto dto, String id, {String? firestoreDocumentId}) =>
      PublicProfileWallEntity(
        id: dto.id.isNotEmpty ? dto.id : id,
        firestoreDocumentId: firestoreDocumentId,
        by: dto.by,
        desc: dto.desc,
        category: dto.category,
        size: dto.size,
        resolution: dto.resolution,
        email: dto.email,
        creatorUid: dto.creatorUid.isEmpty ? null : dto.creatorUid,
        source: WallpaperSourceX.fromWire(dto.wallpaperProvider),
        wallpaperThumb: dto.wallpaperThumb,
        wallpaperUrl: dto.wallpaperUrl,
        collections: dto.collections,
        createdAt: dto.createdAt,
        review: dto.review,
        isAiGenerated: dto.isAiGenerated || dto.aiMetadata.isNotEmpty,
        aiModel: dto.aiModel.isEmpty ? null : dto.aiModel,
        depthTier: WallDepthTier.parse(dto.depth['tier']),
        spatial: WallSpatial.parse(dto.spatial),
        live: WallLive.parse(kind: dto.kind, value: dto.live),
      );
}
