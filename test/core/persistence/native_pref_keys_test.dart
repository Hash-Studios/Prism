import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Native code reads these prefs with the `flutter.` prefix that shared_preferences adds. A native key with no
/// matching Dart key would read nothing forever.
void main() {
  final dartSource = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .map((file) => file.readAsStringSync())
      .join('\n');

  void expectDartWrites(String nativeDir, String extension, String prefix) {
    final keys = <String>{
      for (final file in Directory(nativeDir).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith(extension))
          for (final match in RegExp('"flutter\\.($prefix\\.[a-z_.]+)"').allMatches(file.readAsStringSync())) match[1]!,
    };
    expect(keys, isNotEmpty, reason: 'no $prefix keys found in $nativeDir');
    for (final key in keys) {
      expect(dartSource, contains("'$key'"), reason: 'native reads flutter.$key but no Dart key is $key');
    }
  }

  test('Kotlin quick tile and widget keys match Dart keys', () {
    expectDartWrites('android/app/src/main/kotlin/com/hash/prism', '.kt', 'quick_tile');
  });

  test('Swift shortcut keys match Dart keys', () {
    expectDartWrites('ios/Runner/Shortcuts', '.swift', 'shortcuts');
  });
}
