import 'package:Prism/core/constants/app_constants.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('storeUrl', () {
    test('returns appStoreUrl on iOS', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      expect(storeUrl, appStoreUrl);
    });

    test('returns playStoreUrl on Android', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      expect(storeUrl, playStoreUrl);
    });

    test('falls back to playStoreUrl on other platforms', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;

      expect(storeUrl, playStoreUrl);
    });
  });
}
