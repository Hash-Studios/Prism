import 'package:Prism/core/widgets/prism/prism_avatar.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeAvatarUrl', () {
    test('appends =s128-c-rw to unsized lh3.googleusercontent.com URLs', () {
      expect(
        normalizeAvatarUrl('https://lh3.googleusercontent.com/a/ACg8ocK_example_token'),
        'https://lh3.googleusercontent.com/a/ACg8ocK_example_token=s128-c-rw',
      );
    });

    test('upgrades =s96-c lh3.googleusercontent.com URLs to =s128-c-rw WebP', () {
      expect(
        normalizeAvatarUrl('https://lh3.googleusercontent.com/a/ACg8ocK_example_token=s96-c'),
        'https://lh3.googleusercontent.com/a/ACg8ocK_example_token=s128-c-rw',
      );
    });

    test('preserves already customized Google avatar URLs and non-Google hosts', () {
      const String customSized = 'https://lh3.googleusercontent.com/a/ACg8ocK_example_token=s256-c-rw';
      const String otherHost = 'https://img.prismwalls.com/avatars/user1.jpg';
      expect(normalizeAvatarUrl(customSized), customSized);
      expect(normalizeAvatarUrl(otherHost), otherHost);
      expect(normalizeAvatarUrl(''), '');
    });
  });

  testWidgets('PrismAvatar passes normalized WebP URL to CachedNetworkImage', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PrismAvatar(url: 'https://lh3.googleusercontent.com/a/ACg8ocK_avatar=s96-c', name: 'Akshay'),
        ),
      ),
    );

    final CachedNetworkImage image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.imageUrl, 'https://lh3.googleusercontent.com/a/ACg8ocK_avatar=s128-c-rw');
  });
}
