import 'dart:convert';

import 'package:Prism/core/startup/remote_config_values.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRemoteConfig extends Mock implements FirebaseRemoteConfig {}

_MockRemoteConfig _stubbed({
  required ValueSource source,
  required bool boolValue,
  required int intValue,
  required String stringValue,
}) {
  final rc = _MockRemoteConfig();
  when(() => rc.getValue('flag')).thenReturn(RemoteConfigValue(utf8.encode('$boolValue'), source));
  when(() => rc.getValue('count')).thenReturn(RemoteConfigValue(utf8.encode('$intValue'), source));
  when(() => rc.getValue('text')).thenReturn(RemoteConfigValue(utf8.encode(stringValue), source));
  when(() => rc.getBool('flag')).thenReturn(boolValue);
  when(() => rc.getInt('count')).thenReturn(intValue);
  when(() => rc.getString('text')).thenReturn(stringValue);
  return rc;
}

void main() {
  test('a null config returns the fallback for every type', () {
    const FirebaseRemoteConfig? rc = null;

    expect(rc.boolOr('flag', true), isTrue);
    expect(rc.boolOr('flag', false), isFalse);
    expect(rc.intOr('count', 100), 100);
    expect(rc.stringOr('text', 'fallback'), 'fallback');
  });

  test('an unknown key (valueStatic) returns the fallback', () {
    final rc = _stubbed(source: ValueSource.valueStatic, boolValue: false, intValue: 0, stringValue: '');

    expect(rc.boolOr('flag', true), isTrue);
    expect(rc.intOr('count', 100), 100);
    expect(rc.stringOr('text', 'fallback'), 'fallback');
  });

  for (final ValueSource source in <ValueSource>[ValueSource.valueRemote, ValueSource.valueDefault]) {
    test('false, 0 and empty text from $source still win over non-empty fallbacks', () {
      final rc = _stubbed(source: source, boolValue: false, intValue: 0, stringValue: '');

      expect(rc.boolOr('flag', true), isFalse);
      expect(rc.intOr('count', 100), 0);
      expect(rc.stringOr('text', 'fallback'), '');
    });
  }
}
