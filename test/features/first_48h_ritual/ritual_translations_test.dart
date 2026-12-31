import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ritual messages that read the same in every language.
const Set<String> _sameInEveryLanguage = <String>{'ritual48hTeaserStyleTag'};

Map<String, String> _ritualMessages(String locale) {
  final Map<String, Object?> catalog =
      jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync()) as Map<String, Object?>;
  return <String, String>{
    for (final MapEntry<String, Object?>(:String key, :Object? value) in catalog.entries)
      if (key.startsWith('ritual48h') && value is String) key: value,
  };
}

void main() {
  final Map<String, String> english = _ritualMessages('en');

  for (final String locale in const <String>['de', 'es', 'hi', 'id', 'pt', 'pt_BR']) {
    test('every ritual message is translated in $locale', () {
      final Map<String, String> translated = _ritualMessages(locale);

      expect(english, isNotEmpty);
      expect(translated.keys.toSet(), english.keys.toSet());
      expect(<String>[
        for (final MapEntry<String, String>(:String key, :String value) in english.entries)
          if (translated[key] == value && !_sameInEveryLanguage.contains(key)) key,
      ], isEmpty);
    });
  }

  test('Hindi names favourites as the rest of the app does', () {
    final Map<String, String> hindi = _ritualMessages('hi');

    expect(hindi['ritual48hDay2BackupBody'], contains('पसंदीदा'));
    expect(hindi.values.where((String value) => value.contains('फ़ेवरेट')), isEmpty);
  });
}
