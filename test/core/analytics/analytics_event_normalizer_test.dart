import 'package:Prism/core/analytics/analytics_event_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

enum _GenerationMode { fast }

void main() {
  const AnalyticsEventNormalizer normalizer = AnalyticsEventNormalizer();

  group('AnalyticsEventNormalizer', () {
    test('keeps valid event names and normalizes invalid event names', () {
      expect(normalizer.normalizeEventName('coin_earned'), 'coin_earned');
      expect(normalizer.normalizeEventName('Paywall Result'), 'paywall_result');
      expect(normalizer.normalizeEventName('aiGenerateStarted'), 'ai_generate_started');
    });

    test('normalizes parameter keys and values to provider-safe primitives', () {
      final NormalizedAnalyticsEvent event = normalizer.normalizeEvent(
        name: 'collections_checked',
        parameters: <String, Object?>{
          'generationId': 'gen_1',
          'isPremium': true,
          'createdAt': DateTime.utc(2026, 2, 19, 12),
          'metadata': <String, Object?>{'active': false, 'count': 2},
          'tags': <Object?>['alpha', true, 3],
          'mode': _GenerationMode.fast,
          'nullValue': null,
        },
      );

      expect(event.name, 'collections_checked');
      expect(event.parameters['generation_id'], 'gen_1');
      expect(event.parameters['is_premium'], 1);
      expect(event.parameters['created_at'], '2026-02-19T12:00:00.000Z');
      expect(event.parameters['metadata'], '{"active":0,"count":2}');
      expect(event.parameters['tags'], '["alpha",1,3]');
      expect(event.parameters['mode'], 'fast');
      expect(event.parameters.containsKey('null_value'), isFalse);
    });

    test('strips query strings, fragments, and credentials from URL values', () {
      final Map<String, Object> params = normalizer.normalizeParameters(<String, Object?>{
        'r2_url': 'https://pub.r2.dev/walls/abc.jpg?X-Amz-Signature=secret123&X-Amz-Expires=60#preview',
        'firebase_url': 'http://user:pass@storage.googleapis.com:8080/bucket/file.png?token=xyz',
        'uri_object': Uri.parse('https://cdn.example.com/img.webp?sig=secret#top'),
        'nested': <String, Object?>{'url': 'https://cdn.example.com/a.jpg?token=leak'},
      });

      expect(params['r2_url'], 'https://pub.r2.dev/walls/abc.jpg');
      expect(params['firebase_url'], 'http://storage.googleapis.com:8080/bucket/file.png');
      expect(params['uri_object'], 'https://cdn.example.com/img.webp');
      expect(params['nested'], '{"url":"https://cdn.example.com/a.jpg"}');
    });

    test('redacts raw local device file paths while keeping app routes intact', () {
      final Map<String, Object> params = normalizer.normalizeParameters(<String, Object?>{
        'android_data': '/data/user/0/com.hash.prism/cache/wall.jpg',
        'ios_var': '/var/mobile/Containers/Data/Application/UUID/tmp/wall.jpg',
        'ios_private_var': '/private/var/mobile/Containers/Data/Application/UUID/wall.jpg',
        'mac_users': '/Users/akshay/Documents/wall.jpg',
        'android_storage': '/storage/emulated/0/Download/wall.jpg',
        'file_uri': 'file:///Users/akshay/wall.jpg',
        'content_uri': 'content://com.android.providers.media.documents/document/image%3A12',
        'windows_path': r'C:\Users\akshay\wall.jpg',
        'app_route': '/home/featured',
        'users_route': '/users/profile',
      });

      expect(params['android_data'], 'local_file');
      expect(params['ios_var'], 'local_file');
      expect(params['ios_private_var'], 'local_file');
      expect(params['mac_users'], 'local_file');
      expect(params['android_storage'], 'local_file');
      expect(params['file_uri'], 'local_file');
      expect(params['content_uri'], 'local_file');
      expect(params['windows_path'], 'local_file');
      expect(params['app_route'], '/home/featured');
      expect(params['users_route'], '/users/profile');
    });

    test('redacts quoted local paths that hold spaces up to their closing quote', () {
      final Map<String, Object> params = normalizer.normalizeParameters(<String, Object?>{
        'single': "open failed: '/Users/Jane Doe/wall.jpg', retry",
        'double': 'open failed: "/storage/emulated/0/My Walls/a b.jpg"',
        'apostrophe': "open failed: '/Users/Jane's Mac/wall.jpg'",
        'possessive': "open failed: '/Users/Jane Doe/artists'-work.jpg'",
        'before_extension': "open failed: '/Users/Jane Doe/artists'.jpg'.",
        'closing_before_hyphen': "open failed: '/Users/Jane Doe/wall.jpg'- denied",
        'closing_before_word': "open failed: '/Users/Jane Doe/wall.jpg'.Try again",
        'windows': r"open failed: 'C:\Users\Jane Doe\wall.jpg'",
        'route': "open failed: '/users/my profile'",
        'nested': '''{error: "open failed: '/Users/Jane Doe/wall.jpg'"}''',
        'question': "missing '/Users/Jane Doe/wall.jpg'?",
        'accent': "missing '/Users/L'été Doe/wall.jpg'",
      });

      expect(params['single'], "open failed: 'local_file', retry");
      expect(params['double'], 'open failed: "local_file"');
      expect(params['apostrophe'], "open failed: 'local_file'");
      expect(params['possessive'], "open failed: 'local_file'");
      expect(params['before_extension'], "open failed: 'local_file'.");
      expect(params['closing_before_hyphen'], "open failed: 'local_file'- denied");
      expect(params['closing_before_word'], "open failed: 'local_file'.Try again");
      expect(params['windows'], "open failed: 'local_file'");
      expect(params['route'], "open failed: '/users/my profile'");
      expect(params['nested'], '''{error: "open failed: 'local_file'"}''');
      expect(params['question'], "missing 'local_file'?");
      expect(params['accent'], "missing 'local_file'");
    });

    test('caps string and JSON-encoded values to maxStringLength', () {
      final String longText = 'x' * 400;
      final String longUrl = 'https://cdn.example.com/${'a' * 300}?token=secret';
      final List<String> longList = List<String>.filled(40, 'wallpaper_tag');

      final Map<String, Object> params = normalizer.normalizeParameters(<String, Object?>{
        'long_text': longText,
        'long_url': longUrl,
        'long_list': longList,
        'blank': ' ' * 400,
      });

      expect((params['long_text']! as String).length, AnalyticsEventNormalizer.maxStringLength);
      expect((params['long_url']! as String).length, AnalyticsEventNormalizer.maxStringLength);
      expect(params['long_url']! as String, isNot(contains('token')));
      expect((params['long_list']! as String).length, AnalyticsEventNormalizer.maxStringLength);
      expect((params['blank']! as String).length, AnalyticsEventNormalizer.maxStringLength);
    });

    test('normalizes screen names', () {
      expect(normalizer.normalizeScreenName('/'), 'root');
      expect(normalizer.normalizeScreenName('/User/Profile'), 'user_profile');
      expect(normalizer.normalizeScreenName('homeFeed'), 'home_feed');
    });

    test('normalizes property names', () {
      expect(normalizer.normalizePropertyName('subscriptionTier'), 'subscription_tier');
      expect(normalizer.normalizePropertyName('is-premium'), 'is_premium');
      expect(normalizer.normalizePropertyName('   '), 'unknown_property');
    });
  });
}
