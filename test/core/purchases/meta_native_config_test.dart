import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Meta SDK must stay asleep until Dart starts it (docs/features/meta-ads-attribution.md).
void main() {
  String plistValue(String plist, String key) {
    final RegExpMatch? match = RegExp('<key>$key</key>\\s*<([a-z]+)/?>([^<]*)').firstMatch(plist);
    expect(match, isNotNull, reason: '$key is missing');
    return match!.group(1) == 'string' ? match.group(2)! : match.group(1)!;
  }

  test('iOS keeps the Meta SDK off and reads its IDs from build settings', () {
    final String plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final String key in <String>[
      'FacebookAutoInitEnabled',
      'FacebookAutoLogAppEventsEnabled',
      'FacebookAdvertiserIDCollectionEnabled',
      'FBSDKAutoLogMetaDataEnabled',
    ]) {
      expect(plistValue(plist, key), 'false', reason: key);
    }
    expect(plistValue(plist, 'FacebookAppID'), r'$(META_APP_ID)');
    expect(plistValue(plist, 'FacebookClientToken'), r'$(META_CLIENT_TOKEN)');
    expect(plistValue(plist, 'FacebookDisplayName'), plistValue(plist, 'CFBundleDisplayName'));
    expect(plist, isNot(contains('<string>fb')), reason: 'an empty app ID would register the Facebook app scheme');
    for (final String config in <String>['Debug', 'Release']) {
      final String xcconfig = File('ios/Flutter/$config.xcconfig').readAsStringSync();
      expect(xcconfig, contains(r'META_CLIENT_TOKEN = $(PRISM_META_CLIENT_TOKEN)'), reason: config);
    }
  });

  test('iOS lists Meta SKAdNetwork IDs once and declares its tracking domain', () {
    final String plist = File('ios/Runner/Info.plist').readAsStringSync();
    final List<String> ids = RegExp(
      r'<string>([a-z0-9]+\.skadnetwork)</string>',
    ).allMatches(plist).map((RegExpMatch m) => m.group(1)!).toList();
    expect(ids, containsAll(<String>['v9wttpbfk9.skadnetwork', 'n38lu8286q.skadnetwork']));
    expect(ids.toSet().length, ids.length, reason: 'no duplicate SKAdNetwork IDs');

    final String manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    expect(plistValue(manifest, 'NSPrivacyTracking'), 'true');
    expect(manifest, contains('<string>ep1.facebook.com</string>'));
  });

  test('Android keeps the Meta SDK off and removes its start-up provider', () {
    final String manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final String key in <String>[
      'AutoInitEnabled',
      'AutoLogAppEventsEnabled',
      'AdvertiserIDCollectionEnabled',
      'AutoLogMetaDataEnabled',
    ]) {
      expect(
        manifest,
        matches(RegExp('android:name="com\\.facebook\\.sdk\\.$key"\\s*android:value="false"')),
        reason: key,
      );
    }
    expect(
      manifest,
      matches(RegExp(r'android:name="com\.facebook\.internal\.FacebookInitProvider"[^>]*tools:node="remove"')),
    );
    expect(
      manifest,
      matches(RegExp(r'android:name="android\.permission\.ACCESS_ADSERVICES_CUSTOM_AUDIENCE"\s*tools:node="remove"')),
      reason: 'attribution only: no Privacy Sandbox custom audiences',
    );
    final String gradle = File('android/app/build.gradle').readAsStringSync();
    expect(gradle, contains("System.getenv('PRISM_META_CLIENT_TOKEN')"));
  });
}
