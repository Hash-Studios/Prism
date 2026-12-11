import 'dart:convert';

import 'package:Prism/core/persistence/data_sources/feed_cache_local_data_source.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/utils/premium_wall_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/data/repositories/category_feed_repository_impl.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/wall_mood_rules.dart';
import 'package:Prism/features/moods/domain/wall_mood_rules_data.dart';
import 'package:Prism/features/personalized_feed/data/feed_impression_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/in_memory_local_store.dart';

/// Legacy `_primeKey()` implementation that decoded, sorted, and re-encoded every taste signal and impression on
/// every check (8-10x per fetch).
String _legacyPrimeKey(
  String contextKey,
  TasteSignalStore tasteSignals,
  FeedImpressionStore impressions,
  DateTime nowUtc,
) {
  final List<TasteSignal> signals = tasteSignals.read();
  final Map<String, int> recentShows = impressions.recentShows(nowUtc);
  final List<String> impressionKeys = recentShows.keys.toList()..sort();
  return <Object?>[
    contextKey,
    tasteSignals.revision,
    jsonEncode(signals.map((signal) => signal.toJson()).toList(growable: false)),
    impressions.revision,
    jsonEncode(<String>[for (final String key in impressionKeys) '$key:${recentShows[key]}']),
  ].join('|');
}

/// Legacy O(N^2) byte-budget trim in `CategoryFeedRepositoryImpl._writeCache`.
List<Map<String, Object?>> _legacyTrimCategoryItems(
  List<FeedItemEntity> items, {
  required bool hasMore,
  required int ttlHours,
  required int maxItems,
  required int maxSnapshotBytes,
  required DateTime nowUtc,
}) {
  List<FeedItemEntity> current = items;
  final String stamp = nowUtc.toIso8601String();
  while (current.length > maxItems ||
      utf8
              .encode(
                jsonEncode(<String, Object?>{
                  'cachedAtUtc': stamp,
                  'ttlHours': ttlHours,
                  'payload': <String, Object?>{
                    'items': current.map(encodeFeedItem).toList(growable: false),
                    'hasMore': hasMore,
                  },
                }),
              )
              .length >
          maxSnapshotBytes) {
    if (current.isEmpty) break;
    current = current.skip(1).toList(growable: false);
  }
  return current.map(encodeFeedItem).toList(growable: false);
}

/// Legacy List-backed mood matcher that re-normalized tags/labels/collections on every rule.
final List<Map<String, Object?>> _legacyRules = (jsonDecode(wallMoodRulesJson) as List<Object?>)
    .cast<Map<String, Object?>>();

List<String>? _legacyList(Map<String, Object?> rule, String key) => (rule[key] as List<Object?>?)?.cast<String>();

List<WallMood> _legacyWallMoodsOf(WallMoodFields wall) {
  bool matches(Map<String, Object?> rule) {
    final List<String> colors = wall.colors;
    final List<String> tags = wall.tags.map((tag) => tag.trim().toLowerCase()).toList();
    final List<String> labels = wall.visionLabels.map((label) => label.toLowerCase()).toList();
    final List<String> collections = <String>[
      ...wall.collections.map((c) => c.trim().toLowerCase()),
      wall.category.toLowerCase(),
    ];
    final List<String>? anyTag = _legacyList(rule, 'anyTag');
    if (anyTag != null && !tags.any(anyTag.contains)) return false;
    final List<String>? firstColour = _legacyList(rule, 'firstColour');
    if (firstColour != null && (colors.isEmpty || !firstColour.contains(colors.first))) return false;
    final List<String>? onlyColours = _legacyList(rule, 'onlyColours');
    if (onlyColours != null && !colors.every(onlyColours.contains)) return false;
    final int? maxColours = rule['maxColours'] as int?;
    if (maxColours != null && colors.length > maxColours) return false;
    if (rule['minColoursFrom'] case {'colours': final List<Object?> colours, 'count': final int count}) {
      if (colors.where(colours.contains).length < count) return false;
    }
    final List<String>? noColours = _legacyList(rule, 'noColours');
    if (noColours != null && colors.any(noColours.contains)) return false;
    final List<String>? anyLabel = _legacyList(rule, 'anyLabel');
    if (anyLabel != null && !labels.any(anyLabel.contains)) return false;
    final List<String>? noLabel = _legacyList(rule, 'noLabel');
    if (noLabel != null && labels.any(noLabel.contains)) return false;
    final List<String>? anyCollection = _legacyList(rule, 'anyCollection');
    if (anyCollection != null && !collections.any(anyCollection.contains)) return false;
    final List<String>? spatialTiers = _legacyList(rule, 'spatialTiers');
    if (spatialTiers != null && !spatialTiers.contains(wall.spatialTier)) return false;
    final List<String>? depthTiers = _legacyList(rule, 'depthTiers');
    if (depthTiers != null && !depthTiers.contains(wall.depthTier)) return false;
    return true;
  }

  return <WallMood>[
    for (final Map<String, Object?> rule in _legacyRules)
      if (WallMood.parse(rule['id']) case final WallMood mood when matches(rule)) mood,
  ];
}

/// Legacy O(M * P) List.contains implementation of `isPremiumWall`.
bool _legacyIsPremiumWall(List<String> premiumCollections, List<Object?> wallCollections) {
  for (final Object? element in wallCollections) {
    final String value = element.toString().trim();
    if (premiumCollections.contains(value)) {
      return true;
    }
  }
  return false;
}

void main() {
  test('NAP-06 benchmark: _primeKey() O(1) vs legacy decode+sort+encode (300 signals + 2,800 impressions)', () async {
    final SettingsLocalDataSource settings = SettingsLocalDataSource(InMemoryLocalStore());
    final TasteSignalStore tasteSignals = TasteSignalStore(settings);
    final FeedImpressionStore impressions = FeedImpressionStore(settings);
    final DateTime now = DateTime.utc(2026, 10, 28, 12);

    // Seed realistic full-cap state: 300 taste signals, 800 recent impressions, 2,000 hidden walls.
    await tasteSignals.recordAll(<TasteSignal>[
      for (int i = 0; i < 300; i++)
        TasteSignal(
          action: TasteAction.open,
          at: now.subtract(Duration(minutes: 300 - i)),
          terms: <String>['nature', 'minimal', 'term$i'],
          creator: 'creator$i@example.com',
          wallKey: 'https://cdn.example.com/walls/w-$i.jpg',
        ),
    ]);
    await impressions.recordShown(<String>[for (int i = 0; i < 800; i++) 'https://cdn.example.com/seen/s-$i.jpg'], now);
    await settings.set(
      'personalized_feed_hidden_v1',
      json.encode(<String>[for (int i = 0; i < 2000; i++) 'https://cdn.example.com/hidden/h-$i.jpg']),
    );
    // Warm caches.
    tasteSignals.version;
    impressions.version;

    const String contextKey = 'user-123|100.100|balanced|Nature,Space|false|true';
    const int legacyIterations = 25;
    const int fastIterations = 50000;

    // Warmup JIT.
    int sink = _legacyPrimeKey(contextKey, tasteSignals, impressions, now).length;
    for (int i = 0; i < 1000; i++) {
      sink +=
          '$contextKey|${tasteSignals.revision}:${tasteSignals.version}|${impressions.revision}:${impressions.version}'
              .length;
    }

    final Stopwatch legacySw = Stopwatch()..start();
    for (int i = 0; i < legacyIterations; i++) {
      sink += _legacyPrimeKey(contextKey, tasteSignals, impressions, now).length;
    }
    legacySw.stop();

    final Stopwatch fastSw = Stopwatch()..start();
    for (int i = 0; i < fastIterations; i++) {
      sink +=
          '$contextKey|${tasteSignals.revision}:${tasteSignals.version}|${impressions.revision}:${impressions.version}'
              .length;
    }
    fastSw.stop();

    final double legacyUsPerCall = legacySw.elapsedMicroseconds / legacyIterations;
    final double fastUsPerCall = fastSw.elapsedMicroseconds / fastIterations;
    final double speedup = legacyUsPerCall / fastUsPerCall;
    debugPrint(
      '[BENCH _primeKey] legacy=${legacyUsPerCall.toStringAsFixed(1)} us/call '
      'vs O(1)=${fastUsPerCall.toStringAsFixed(3)} us/call '
      '(${speedup.toStringAsFixed(1)}x speedup, sink=$sink)',
    );
    expect(sink, greaterThan(0));
    expect(fastUsPerCall, greaterThan(0));
  });

  test('NAP-06 benchmark: CategoryFeedRepositoryImpl O(N) vs legacy O(N^2) trim on 350 items', () {
    final DateTime now = DateTime.utc(2026, 10, 28, 12);
    // 350 rich items (~3 KB each => ~720 KB for 240 items), triggering byte-budget trimming down to 256 KB.
    const int byteBudget = FeedCacheLocalDataSource.maxSnapshotBytes;
    final List<FeedItemEntity> items = <FeedItemEntity>[
      for (int i = 0; i < 350; i++)
        FeedItemEntity.prism(
          id: 'wall-$i',
          wallpaper: PrismWallpaper(
            core: WallpaperCore(
              id: 'wall-$i',
              source: WallpaperSource.prism,
              fullUrl: 'https://cdn.example.com/wallpapers/full/wall-$i-${'x' * 80}.jpg',
              thumbnailUrl: 'https://cdn.example.com/wallpapers/thumb/wall-$i.jpg',
              authorName: 'Creator Name $i',
              category: 'Landscapes',
            ),
            title: 'Wallpaper Title $i - ${'rich description metadata ' * 100}',
            tags: const <String>['nature', 'mountains', 'sunset', '4k', 'minimal', 'amoled', 'dark', 'landscape'],
            collections: const <String>['featured', 'landscapes', 'editors-choice'],
          ),
        ),
    ];

    // Verify bit-for-bit equivalence first.
    final List<Map<String, Object?>> fastOut = CategoryFeedRepositoryImpl.trimEncodedCategoryItems(
      items,
      hasMore: true,
      ttlHours: 6,
      nowUtc: now,
    );
    final List<Map<String, Object?>> legacyOut = _legacyTrimCategoryItems(
      items,
      hasMore: true,
      ttlHours: 6,
      maxItems: 240,
      maxSnapshotBytes: byteBudget,
      nowUtc: now,
    );
    expect(fastOut.length, legacyOut.length);
    expect(fastOut.length, lessThan(240), reason: 'benchmark must exercise byte-budget trimming');
    expect(jsonEncode(fastOut), jsonEncode(legacyOut));

    const int legacyRuns = 2;
    const int fastRuns = 50;

    int sink = 0;
    final Stopwatch legacySw = Stopwatch()..start();
    for (int i = 0; i < legacyRuns; i++) {
      sink += _legacyTrimCategoryItems(
        items,
        hasMore: true,
        ttlHours: 6,
        maxItems: 240,
        maxSnapshotBytes: byteBudget,
        nowUtc: now,
      ).length;
    }
    legacySw.stop();

    final Stopwatch fastSw = Stopwatch()..start();
    for (int i = 0; i < fastRuns; i++) {
      sink += CategoryFeedRepositoryImpl.trimEncodedCategoryItems(
        items,
        hasMore: true,
        ttlHours: 6,
        nowUtc: now,
      ).length;
    }
    fastSw.stop();

    final double legacyMs = legacySw.elapsedMicroseconds / 1000.0 / legacyRuns;
    final double fastMs = fastSw.elapsedMicroseconds / 1000.0 / fastRuns;
    final double speedup = legacyMs / fastMs;
    debugPrint(
      '[BENCH categoryTrim 350 items] legacy=${legacyMs.toStringAsFixed(2)} ms/call '
      'vs O(N)=${fastMs.toStringAsFixed(3)} ms/call '
      '(${speedup.toStringAsFixed(1)}x speedup, kept=${fastOut.length}, sink=$sink)',
    );
    expect(sink, greaterThan(0));
    expect(fastMs, greaterThan(0));
  });

  test('NAP-06 benchmark: wallMoodsOf precompiled Set vs legacy List matching (500 walls)', () {
    final List<WallMoodFields> walls = <WallMoodFields>[
      for (int i = 0; i < 500; i++)
        WallMoodFields(
          colors: i.isEven
              ? const <String>['#0a0a0a', '#111111', '#222222']
              : const <String>['#ff0088', '#00ffcc', '#ffff00', '#ff6600'],
          tags: <String>[' Nature ', 'Tag$i', 'Minimal', 'Pastel', 'Dark', 'Vibrant'],
          visionLabels: const <String>['Sky', 'Cloud', 'Landscape', 'Art', 'Night', 'Architecture'],
          collections: const <String>['Featured', 'Abstract', 'Community'],
          category: i % 3 == 0 ? 'Minimal' : 'Nature',
          spatialTier: i % 5 == 0 ? 'high' : '',
          depthTier: i % 4 == 0 ? 'strong' : '',
        ),
    ];

    // Verify exact equivalence.
    for (final WallMoodFields wall in walls.take(20)) {
      expect(wallMoodsOf(wall), _legacyWallMoodsOf(wall));
    }

    const int runs = 40;
    int sink = 0;
    final Stopwatch legacySw = Stopwatch()..start();
    for (int r = 0; r < runs; r++) {
      for (final WallMoodFields wall in walls) {
        sink += _legacyWallMoodsOf(wall).length;
      }
    }
    legacySw.stop();

    final Stopwatch fastSw = Stopwatch()..start();
    for (int r = 0; r < runs; r++) {
      for (final WallMoodFields wall in walls) {
        sink += wallMoodsOf(wall).length;
      }
    }
    fastSw.stop();

    final double legacyMs = legacySw.elapsedMicroseconds / 1000.0 / runs;
    final double fastMs = fastSw.elapsedMicroseconds / 1000.0 / runs;
    final double speedup = legacyMs / fastMs;
    debugPrint(
      '[BENCH wallMoodsOf 500 walls] legacy=${legacyMs.toStringAsFixed(2)} ms '
      'vs Set-backed=${fastMs.toStringAsFixed(2)} ms '
      '(${speedup.toStringAsFixed(2)}x speedup, sink=$sink)',
    );
    expect(sink, greaterThan(0));
    expect(fastMs, greaterThan(0));
  });

  test('NAP-06 benchmark: isPremiumWall cached Set vs List lookup (10,000 checks x 50 collections)', () {
    final List<String> premiumCollections = <String>[for (int i = 0; i < 50; i++) 'premium-collection-$i'];
    final List<List<Object?>> wallCollectionsList = <List<Object?>>[
      for (int i = 0; i < 100; i++)
        if (i % 10 == 0)
          <Object?>['community', 'featured', 'nature', 'premium-collection-49']
        else
          <Object?>['community', 'featured', 'nature', 'minimal', 'wall-$i'],
    ];

    // Warmup & equivalence check.
    for (final List<Object?> wc in wallCollectionsList) {
      expect(isPremiumWall(premiumCollections, wc), _legacyIsPremiumWall(premiumCollections, wc));
    }

    const int rounds = 200;
    int sink = 0;
    final Stopwatch legacySw = Stopwatch()..start();
    for (int r = 0; r < rounds; r++) {
      for (final List<Object?> wc in wallCollectionsList) {
        if (_legacyIsPremiumWall(premiumCollections, wc)) sink++;
      }
    }
    legacySw.stop();

    final Stopwatch fastSw = Stopwatch()..start();
    for (int r = 0; r < rounds; r++) {
      for (final List<Object?> wc in wallCollectionsList) {
        if (isPremiumWall(premiumCollections, wc)) sink++;
      }
    }
    fastSw.stop();

    final double legacyUs = legacySw.elapsedMicroseconds / rounds;
    final double fastUs = fastSw.elapsedMicroseconds / rounds;
    final double speedup = legacyUs / fastUs;
    debugPrint(
      '[BENCH isPremiumWall 100 walls x 50 premium] legacy=${legacyUs.toStringAsFixed(1)} us '
      'vs Set=${fastUs.toStringAsFixed(1)} us '
      '(${speedup.toStringAsFixed(2)}x speedup, sink=$sink)',
    );
    expect(sink, greaterThan(0));
    expect(fastUs, greaterThan(0));
  });
}
