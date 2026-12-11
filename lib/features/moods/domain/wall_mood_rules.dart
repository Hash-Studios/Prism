import 'dart:convert';

import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/wall_mood_rules_data.dart';

/// The fields of a `walls` doc that the mood rules read.
class WallMoodFields {
  const WallMoodFields({
    this.colors = const <String>[],
    this.tags = const <String>[],
    this.visionLabels = const <String>[],
    this.collections = const <String>[],
    this.category = '',
    this.spatialTier = '',
    this.depthTier = '',
  });

  factory WallMoodFields.fromDoc(Map<String, Object?> data) {
    List<String> strings(Object? value) =>
        value is List ? value.whereType<String>().toList(growable: false) : const <String>[];
    String tier(Object? value) => value is Map && value['tier'] is String ? value['tier'] as String : '';
    return WallMoodFields(
      colors: strings(data['colors']),
      tags: strings(data['tags']),
      visionLabels: strings(data['visionLabels']),
      collections: strings(data['collections']),
      category: switch (data['category']) {
        final String category => category,
        _ => '',
      },
      spatialTier: tier(data['spatial']),
      depthTier: tier(data['depth']),
    );
  }

  final List<String> colors;
  final List<String> tags;
  final List<String> visionLabels;
  final List<String> collections;
  final String category;
  final String spatialTier;
  final String depthTier;
}

/// The moods of a wall, in the order of the server's `MOODS`. Unknown mood ids are skipped.
List<WallMood> wallMoodsOf(WallMoodFields wall) {
  final List<String> colors = wall.colors;
  final List<String> tags = wall.tags.isEmpty
      ? const <String>[]
      : <String>[for (final String tag in wall.tags) tag.trim().toLowerCase()];
  final List<String> labels = wall.visionLabels.isEmpty
      ? const <String>[]
      : <String>[for (final String label in wall.visionLabels) label.toLowerCase()];
  final List<String> collections = <String>[
    for (final String c in wall.collections) c.trim().toLowerCase(),
    wall.category.toLowerCase(),
  ];
  final String spatialTier = wall.spatialTier;
  final String depthTier = wall.depthTier;
  return <WallMood>[
    for (final _CompiledMoodRule rule in _compiledRules)
      if (rule.matches(
        colors: colors,
        tags: tags,
        labels: labels,
        collections: collections,
        spatialTier: spatialTier,
        depthTier: depthTier,
      ))
        rule.mood,
  ];
}

final List<_CompiledMoodRule> _compiledRules = _compileRules();

List<_CompiledMoodRule> _compileRules() {
  final List<Object?> rawRules = jsonDecode(wallMoodRulesJson) as List<Object?>;
  final List<_CompiledMoodRule> out = <_CompiledMoodRule>[];
  for (final Object? entry in rawRules) {
    if (entry is! Map<String, Object?>) continue;
    final WallMood? mood = WallMood.parse(entry['id']);
    if (mood == null) continue;
    Set<String>? stringSet(String key) {
      final Object? raw = entry[key];
      if (raw is! List<Object?>) return null;
      return <String>{for (final Object? item in raw) item! as String};
    }

    Set<String>? minColours;
    int? minCount;
    if (entry['minColoursFrom'] case {'colours': final List<Object?> colours, 'count': final int count}) {
      minColours = <String>{for (final Object? item in colours) item! as String};
      minCount = count;
    }
    out.add(
      _CompiledMoodRule(
        mood: mood,
        anyTag: stringSet('anyTag'),
        firstColour: stringSet('firstColour'),
        onlyColours: stringSet('onlyColours'),
        maxColours: entry['maxColours'] as int?,
        minColoursFromColours: minColours,
        minColoursFromCount: minCount,
        noColours: stringSet('noColours'),
        anyLabel: stringSet('anyLabel'),
        noLabel: stringSet('noLabel'),
        anyCollection: stringSet('anyCollection'),
        spatialTiers: stringSet('spatialTiers'),
        depthTiers: stringSet('depthTiers'),
      ),
    );
  }
  return List<_CompiledMoodRule>.unmodifiable(out);
}

/// Precompiled mood matcher with [Set] fields — a Dart copy of `matchesMood` in `functions/src/wallMoods.ts`.
class _CompiledMoodRule {
  const _CompiledMoodRule({
    required this.mood,
    this.anyTag,
    this.firstColour,
    this.onlyColours,
    this.maxColours,
    this.minColoursFromColours,
    this.minColoursFromCount,
    this.noColours,
    this.anyLabel,
    this.noLabel,
    this.anyCollection,
    this.spatialTiers,
    this.depthTiers,
  });

  final WallMood mood;
  final Set<String>? anyTag;
  final Set<String>? firstColour;
  final Set<String>? onlyColours;
  final int? maxColours;
  final Set<String>? minColoursFromColours;
  final int? minColoursFromCount;
  final Set<String>? noColours;
  final Set<String>? anyLabel;
  final Set<String>? noLabel;
  final Set<String>? anyCollection;
  final Set<String>? spatialTiers;
  final Set<String>? depthTiers;

  bool matches({
    required List<String> colors,
    required List<String> tags,
    required List<String> labels,
    required List<String> collections,
    required String spatialTier,
    required String depthTier,
  }) {
    final Set<String>? anyTagSet = anyTag;
    if (anyTagSet != null && !_anyIn(tags, anyTagSet)) return false;
    final Set<String>? firstColourSet = firstColour;
    if (firstColourSet != null && (colors.isEmpty || !firstColourSet.contains(colors.first))) return false;
    final Set<String>? onlyColoursSet = onlyColours;
    if (onlyColoursSet != null && !_everyIn(colors, onlyColoursSet)) return false;
    final int? maxC = maxColours;
    if (maxC != null && colors.length > maxC) return false;
    final Set<String>? minColoursSet = minColoursFromColours;
    final int? minCount = minColoursFromCount;
    if (minColoursSet != null && minCount != null) {
      int matched = 0;
      for (final String color in colors) {
        if (minColoursSet.contains(color)) matched++;
      }
      if (matched < minCount) return false;
    }
    final Set<String>? noColoursSet = noColours;
    if (noColoursSet != null && _anyIn(colors, noColoursSet)) return false;
    final Set<String>? anyLabelSet = anyLabel;
    if (anyLabelSet != null && !_anyIn(labels, anyLabelSet)) return false;
    final Set<String>? noLabelSet = noLabel;
    if (noLabelSet != null && _anyIn(labels, noLabelSet)) return false;
    final Set<String>? anyCollectionSet = anyCollection;
    if (anyCollectionSet != null && !_anyIn(collections, anyCollectionSet)) return false;
    final Set<String>? spatialSet = spatialTiers;
    if (spatialSet != null && !spatialSet.contains(spatialTier)) return false;
    final Set<String>? depthSet = depthTiers;
    if (depthSet != null && !depthSet.contains(depthTier)) return false;
    return true;
  }

  static bool _anyIn(List<String> values, Set<String> target) {
    for (final String value in values) {
      if (target.contains(value)) return true;
    }
    return false;
  }

  static bool _everyIn(List<String> values, Set<String> target) {
    for (final String value in values) {
      if (!target.contains(value)) return false;
    }
    return true;
  }
}
