import 'dart:io';

import 'package:Prism/core/analytics/events/analytics_user_properties.dart';
import 'package:Prism/core/analytics/events/generated/analytics_events.g.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  final RegExp identifierPattern = RegExp(r'^[a-z][a-z0-9_]*$');
  const List<String> reservedPrefixes = <String>['firebase_', 'google_', 'ga_'];

  bool hasReservedPrefix(String value) => reservedPrefixes.any(value.startsWith);

  YamlMap loadSchema() =>
      loadYaml(File('lib/core/analytics/schema/analytics_events.yaml').readAsStringSync()) as YamlMap;

  test('every schema enum exactly matches Dart wire values', () {
    final YamlMap schema = loadSchema();
    final Map<String, List<String>> actual = analyticsEnumWireValues();
    final List<String> drifted = <String>[];
    for (final YamlMap spec in (schema['enums'] as YamlList).cast<YamlMap>()) {
      if (!unorderedEquals(
        (spec['values'] as YamlList).cast<String>(),
      ).matches(actual[spec['name']], <Object?, Object?>{})) {
        drifted.add('${spec['name']}: schema=${spec['values']}, Dart=${actual[spec['name']]}');
      }
    }
    expect(drifted, isEmpty, reason: drifted.join('\n'));
    expect(actual.length, (schema['enums'] as YamlList).length);
  });

  test('every schema event and parameter satisfies Firebase Analytics & Mixpanel limits', () {
    final YamlMap schema = loadSchema();
    final List<YamlMap> events = (schema['events'] as YamlList).cast<YamlMap>().toList(growable: false);
    final Set<String> seenEventIds = <String>{};
    final List<String> violations = <String>[];

    for (final YamlMap event in events) {
      final String eventId = (event['id'] as String).trim();
      if (!seenEventIds.add(eventId)) {
        violations.add('Duplicate event id: $eventId');
      }
      if (!identifierPattern.hasMatch(eventId)) {
        violations.add('Invalid event id format: $eventId');
      }
      if (eventId.length > 40) {
        violations.add('Event id exceeds 40 chars (${eventId.length}): $eventId');
      }
      if (hasReservedPrefix(eventId)) {
        violations.add('Event id uses reserved prefix: $eventId');
      }

      final Object? rawFields = event['fields'];
      final List<YamlMap> fields = rawFields is YamlList
          ? rawFields.cast<YamlMap>().toList(growable: false)
          : const <YamlMap>[];
      if (fields.length > 23) {
        violations.add('Event "$eventId" has ${fields.length} fields (max 23 to reserve 2 context params <= 25)');
      }

      final Set<String> seenParamKeys = <String>{};
      for (final YamlMap field in fields) {
        final String name = (field['name'] as String).trim();
        final String key = ((field['key'] as String?) ?? name).trim();

        for (final String candidate in <String>{name, key}) {
          if (!identifierPattern.hasMatch(candidate)) {
            violations.add('Invalid param name/key "$candidate" on event "$eventId"');
          }
          if (candidate.length > 40) {
            violations.add('Param "$candidate" on "$eventId" exceeds 40 chars (${candidate.length})');
          }
          if (hasReservedPrefix(candidate)) {
            violations.add('Param "$candidate" on "$eventId" uses reserved prefix');
          }
        }
        if (!seenParamKeys.add(key)) {
          violations.add('Duplicate param key "$key" on event "$eventId"');
        }
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('AnalyticsUserProperty satisfies Firebase Analytics 25-property and 24-char limits', () {
    const List<AnalyticsUserProperty> properties = AnalyticsUserProperty.values;
    expect(properties.length, lessThanOrEqualTo(25));
    expect(properties.length, 25);

    final Set<String> seenWireNames = <String>{};
    final List<String> violations = <String>[];

    for (final AnalyticsUserProperty property in properties) {
      final String wireName = property.wireName;
      if (!seenWireNames.add(wireName)) {
        violations.add('Duplicate user property wireName: $wireName');
      }
      if (!identifierPattern.hasMatch(wireName)) {
        violations.add('Invalid user property wireName format: $wireName');
      }
      if (wireName.length > 24) {
        violations.add('User property "$wireName" exceeds 24 chars (${wireName.length})');
      }
      if (hasReservedPrefix(wireName)) {
        violations.add('User property "$wireName" uses reserved prefix');
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
