import 'dart:convert';

import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/wallpaper/wall_depth.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/features/public_profile/domain/entities/user_summary_entity.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

typedef PublicProfileSnapshotWall = ({WallDocDto doc, String? documentId});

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

  static Map<String, Object?> encodeWalls(Iterable<PublicProfileSnapshotWall> items, {required bool hasMore}) {
    final List<PublicProfileSnapshotWall> walls = items.toList(growable: false);
    return <String, Object?>{
      'itemsJson': jsonEncode(walls.map((wall) => _toJsonValue(wall.doc.toJson())).toList(growable: false)),
      'documentIdsJson': jsonEncode(walls.map((wall) => wall.documentId).toList(growable: false)),
      'hasMore': hasMore,
    };
  }

  static Object? _toJsonValue(Object? value) {
    if (value == null || value is bool || value is String || value is int) return value;
    if (value is double) return value.isFinite ? value : null;
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is GeoPoint) {
      return value.latitude.isFinite && value.longitude.isFinite
          ? <String, double>{'latitude': value.latitude, 'longitude': value.longitude}
          : null;
    }
    if (value is Enum) return value.name;
    if (value is Iterable) return value.map(_toJsonValue).toList(growable: false);
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries) entry.key.toString(): _toJsonValue(entry.value),
      };
    }
    return value.toString();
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
