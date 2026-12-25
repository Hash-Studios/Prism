import 'dart:convert';

import 'package:Prism/core/firestore/dtos/wall_doc_dto.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wall_live.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/public_profile/domain/public_profile_snapshot_codec.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _record(Object? documentIdsJson) => <String, Object?>{
  'itemsJson': jsonEncode(<Map<String, Object?>>[
    <String, Object?>{'id': 'WALLA', 'wallpaper_url': 'https://example.test/a.jpg'},
    <String, Object?>{'id': 'doc-b', 'wallpaper_url': 'https://example.test/b.jpg'},
  ]),
  'documentIdsJson': documentIdsJson,
  'hasMore': false,
};

List<(String, String?)> _decoded(Object? documentIdsJson) => PublicProfileSnapshotCodec.decodeWalls(
  _record(documentIdsJson),
).map((wall) => (wall.doc.id, wall.documentId)).toList();

void main() {
  test('profile snapshot and feed mapping retain live metadata and poster URLs', () {
    final dto = WallDocDto.fromJson(<String, dynamic>{
      'id': 'live-1',
      'kind': 'live',
      'wallpaper_url': 'https://example.test/poster.jpg',
      'wallpaper_thumb': 'https://example.test/thumb.jpg',
      'live': <String, Object?>{'video': 'https://example.test/loop.mp4', 'durationMs': 1200, 'verified': true},
    });
    final restored = PublicProfileSnapshotCodec.decodeWalls(
      PublicProfileSnapshotCodec.encodeWalls([(doc: dto, documentId: 'live-doc')], hasMore: false),
    ).single;
    final item = PublicProfileSnapshotCodec.wallFromDto(restored.doc, 'live-1').toFeedItem() as PrismFeedItem;
    expect(item.wallpaper.kind, WallKind.live);
    expect(item.wallpaper.live?.videoUrl, 'https://example.test/loop.mp4');
    expect(item.wallpaper.live?.verified, isTrue);
    expect(item.fullUrl, 'https://example.test/poster.jpg');
    expect(item.thumbnailUrl, 'https://example.test/thumb.jpg');
  });

  test('valid document id metadata restores next to each wall', () {
    expect(_decoded('["doc-a","doc-b"]'), <(String, String?)>[('WALLA', 'doc-a'), ('doc-b', 'doc-b')]);
  });

  final Map<String, Object?> unreadableMetadata = <String, Object?>{
    'absent': null,
    'not a string': 7,
    'invalid JSON': '{',
    'a JSON object': '{}',
    'a JSON string': '"doc-a"',
    'a shorter list': '["doc-a"]',
    'a longer list': '["doc-a","doc-b","doc-c"]',
  };
  for (final MapEntry<String, Object?> metadata in unreadableMetadata.entries) {
    test('walls restore with unknown document ids when the metadata is ${metadata.key}', () {
      expect(_decoded(metadata.value), <(String, String?)>[('WALLA', null), ('doc-b', null)]);
    });
  }

  test('only the document ids that are not non-empty strings become unknown', () {
    expect(_decoded('[7,"doc-b"]'), <(String, String?)>[('WALLA', null), ('doc-b', 'doc-b')]);
    expect(_decoded('["",{"id":"doc-b"}]'), <(String, String?)>[('WALLA', null), ('doc-b', null)]);
  });

  bool aiAfterRoundTrip(Map<String, dynamic> wall) {
    final dto = WallDocDto.fromJson(<String, dynamic>{
      'id': 'w',
      'wallpaper_url': 'https://example.test/w.jpg',
      ...wall,
    });
    final record = PublicProfileSnapshotCodec.encodeWalls(<PublicProfileSnapshotWall>[
      (doc: dto, documentId: 'w'),
    ], hasMore: false);
    final restored = PublicProfileSnapshotCodec.decodeWalls(record).single;
    final entity = PublicProfileSnapshotCodec.wallFromDto(restored.doc, 'w');
    final item = entity.toFeedItem() as PrismFeedItem;
    return AiContentFilter.isAi(item.wallpaper);
  }

  test('a wall with the AI flag is AI, also after the snapshot round trip', () {
    expect(aiAfterRoundTrip(<String, dynamic>{'isAiGenerated': true, 'aiModel': 'z-image'}), isTrue);
  });

  test('a wall with only AI metadata is AI', () {
    expect(
      aiAfterRoundTrip(<String, dynamic>{
        'aiMetadata': <String, dynamic>{'prompt': 'a fox'},
      }),
      isTrue,
    );
  });

  test('AI metadata and model survive the snapshot round trip', () {
    final WallDocDto source = WallDocDto.fromJson(<String, dynamic>{
      'id': 'w',
      'wallpaper_url': 'https://example.test/w.jpg',
      'isAiGenerated': true,
      'aiModel': 'Seedream 5 Lite',
      'aiMetadata': <String, Object?>{'prompt': 'a fox'},
    });
    final Map<String, Object?> record = PublicProfileSnapshotCodec.encodeWalls(<PublicProfileSnapshotWall>[
      (doc: source, documentId: 'wall-doc'),
    ], hasMore: false);

    final WallDocDto restored = PublicProfileSnapshotCodec.decodeWalls(record).single.doc;

    expect(restored.isAiGenerated, isTrue);
    expect(restored.aiModel, 'Seedream 5 Lite');
    expect(restored.aiMetadata, <String, Object?>{'prompt': 'a fox'});
  });

  test('a plain wall is not AI', () {
    expect(aiAfterRoundTrip(<String, dynamic>{}), isFalse);
  });

  test('encodes createdAt and non-JSON Firestore values inside wall maps as UTC ISO strings and safe JSON', () {
    final DateTime created = DateTime.utc(2026, 12, 1, 10, 30);
    final DateTime localCreated = DateTime(2026, 12, 2, 14, 15);
    final DateTime nestedAt = DateTime.utc(2026, 12, 1, 10, 28);
    final WallDocDto fromTimestamp = WallDocDto.fromJson(<String, dynamic>{
      'id': 'prod-1',
      'wallpaper_url': 'https://example.test/prod.jpg',
      'wallpaper_thumb': 'https://example.test/prod_thumb.webp',
      'createdAt': Timestamp.fromDate(created),
      'isAiGenerated': true,
      'aiModel': 'Seedream 5 Lite',
      'aiMetadata': <String, Object?>{
        'prompt': 'twilight ridge',
        'generatedAt': Timestamp.fromDate(nestedAt),
        'editedAt': localCreated,
        'location': const GeoPoint(37.7749, -122.4194),
        'badNan': double.nan,
        'badInf': double.infinity,
        'badNegInf': double.negativeInfinity,
        'nested': <Object?>[Timestamp.fromDate(nestedAt), double.nan, Uri.parse('https://example.test/ref')],
      },
      'depth': <String, Object?>{'tier': 'menu', 'top': 0.12, 'bad': double.nan},
      'spatial': <String, Object?>{'tier': 'great', 'map': 'https://example.test/map.png', 'bad': double.infinity},
      'kind': 'live',
      'live': <String, Object?>{
        'video': 'https://example.test/loop.mp4',
        'durationMs': 4800,
        'verified': true,
        'checkedAt': Timestamp.fromDate(nestedAt),
        'bad': double.nan,
      },
    });
    final WallDocDto fromLocalDate = WallDocDto.fromJson(<String, dynamic>{
      'id': 'prod-2',
      'wallpaper_url': 'https://example.test/prod2.jpg',
      'createdAt': localCreated,
    });

    final Map<String, Object?> record = PublicProfileSnapshotCodec.encodeWalls(<PublicProfileSnapshotWall>[
      (doc: fromTimestamp, documentId: 'doc-prod-1'),
      (doc: fromLocalDate, documentId: 'doc-prod-2'),
    ], hasMore: true);

    final List<Object?> rawItems = jsonDecode(record['itemsJson']! as String) as List<Object?>;
    final Map<String, dynamic> firstRaw = Map<String, dynamic>.from(rawItems[0]! as Map);
    final Map<String, dynamic> secondRaw = Map<String, dynamic>.from(rawItems[1]! as Map);
    expect(firstRaw['createdAt'], created.toIso8601String());
    expect(secondRaw['createdAt'], localCreated.toUtc().toIso8601String());
    final Map<String, dynamic> aiRaw = Map<String, dynamic>.from(firstRaw['aiMetadata'] as Map);
    expect(aiRaw['generatedAt'], nestedAt.toIso8601String());
    expect(aiRaw['editedAt'], localCreated.toUtc().toIso8601String());
    expect(aiRaw['location'], <String, double>{'latitude': 37.7749, 'longitude': -122.4194});
    expect(aiRaw['badNan'], isNull);
    expect(aiRaw['badInf'], isNull);
    expect(aiRaw['badNegInf'], isNull);
    expect(aiRaw['nested'], <Object?>[nestedAt.toIso8601String(), null, 'https://example.test/ref']);
    expect((firstRaw['depth'] as Map)['bad'], isNull);
    expect((firstRaw['spatial'] as Map)['bad'], isNull);
    expect((firstRaw['live'] as Map)['checkedAt'], nestedAt.toIso8601String());
    expect((firstRaw['live'] as Map)['bad'], isNull);

    final List<PublicProfileSnapshotWall> restored = PublicProfileSnapshotCodec.decodeWalls(record);
    expect(restored[0].documentId, 'doc-prod-1');
    expect(restored[0].doc.createdAt?.toUtc(), created);
    expect(restored[1].doc.createdAt?.toUtc(), localCreated.toUtc());
    final entity = PublicProfileSnapshotCodec.wallFromDto(restored[0].doc, 'prod-1', firestoreDocumentId: 'doc-prod-1');
    expect(entity.createdAt?.toUtc(), created);
    expect(entity.live?.videoUrl, 'https://example.test/loop.mp4');
    expect(entity.spatial?.mapUrl, 'https://example.test/map.png');
  });

  test('older snapshot without createdAt or documentIdsJson still decodes cleanly', () {
    final List<PublicProfileSnapshotWall> restored = PublicProfileSnapshotCodec.decodeWalls(<String, Object?>{
      'itemsJson': jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'id': 'legacy-1', 'wallpaper_url': 'https://example.test/legacy.jpg'},
      ]),
      'hasMore': false,
    });
    expect(restored.single.doc.id, 'legacy-1');
    expect(restored.single.doc.createdAt, isNull);
    expect(restored.single.documentId, isNull);
  });
}
