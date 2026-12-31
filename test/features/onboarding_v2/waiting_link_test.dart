import 'dart:convert';

import 'package:Prism/core/router/deep_link_action_entity.dart';
import 'package:Prism/core/router/short_link_resolver.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_theme.dart';
import 'package:Prism/features/onboarding_v2/src/utils/waiting_link.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/waiting_link_banner.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prism_design/prism_design.dart';

void main() {
  group('resolveWaitingLink preview trust', () {
    Future<String> previewUrl(WallpaperSource source, String thumbnailUrl) async {
      final link = await resolveWaitingLink(
        ShareLinkIntent(
          wallId: 'w1',
          source: source,
          wallpaperUrl: '',
          thumbnailUrl: thumbnailUrl,
          rawUri: 'https://prismwalls.com/share?id=w1',
        ),
      );
      expect(link?.kind, WaitingLinkKind.wallpaper);
      return link!.imageUrl;
    }

    test('accepts trusted hosts on standard HTTPS', () async {
      const prismThumb = 'https://prismwalls.com/api/ai/assets/ai/studio/thumb_job-1.jpg';
      const wallhavenThumb = 'https://th.wallhaven.cc/small/ab/ab1234.jpg';
      const wallhavenFull = 'https://w.wallhaven.cc/full/ab/wallhaven-ab1234.jpg';
      const pexelsThumb = 'https://images.pexels.com/photos/123/pexels-photo-123.jpeg?auto=compress&w=600';

      expect(await previewUrl(WallpaperSource.prism, prismThumb), prismThumb);
      expect(await previewUrl(WallpaperSource.wallhaven, wallhavenThumb), wallhavenThumb);
      expect(await previewUrl(WallpaperSource.wallhaven, wallhavenFull), wallhavenFull);
      expect(await previewUrl(WallpaperSource.pexels, pexelsThumb), pexelsThumb);
    });

    for (final (source, url) in <(WallpaperSource, String)>[
      (WallpaperSource.wallhaven, 'https://wallhaven.cc/w/ab1234'),
      (WallpaperSource.wallhaven, 'https://evil.wallhaven.cc/fake.jpg'),
      (WallpaperSource.wallhaven, 'https://th.wallhaven.cc:8443/small/ab/ab1234.jpg'),
      (WallpaperSource.wallhaven, 'https://th.wallhaven.cc/small/ab/ab1234.jpg#frag'),
      (WallpaperSource.pexels, 'https://images.pexels.com:8443/photos/123/a.jpg'),
      (WallpaperSource.pexels, 'https://images.pexels.com/'),
      (WallpaperSource.pexels, 'http://images.pexels.com/photos/123/a.jpg'),
      (WallpaperSource.pexels, 'https://user@images.pexels.com/photos/123/a.jpg'),
      (WallpaperSource.pexels, 'https://evil.example/a.jpg'),
      (WallpaperSource.prism, 'https://prismwalls.com/api/ai/assets/ai/studio/thumb_job-1.jpg?x=1'),
      (WallpaperSource.unknown, 'https://images.pexels.com/photos/123/a.jpg'),
    ]) {
      test('rejects untrusted preview $url for $source', () async {
        expect(await previewUrl(source, url), isEmpty);
      });
    }

    test('malformed PageLinkIntent path returns null instead of throwing', () async {
      expect(await resolveWaitingLink(const PageLinkIntent(path: 'http://[::1', rawUri: 'prism://bad')), isNull);
    });

    test('resolves a short link through ShortLinkResolver and returns null on failure', () async {
      final okResolver = ShortLinkResolver(
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode(<String, String>{'canonical_url': 'https://prismwalls.com/folder/abc123'}), 200),
        ),
      );
      final resolved = await resolveWaitingLink(
        const ShortCodeIntent(code: 'good', rawUri: 'https://prismwalls.com/l/good'),
        shortLinks: okResolver,
      );
      expect(resolved?.kind, WaitingLinkKind.folder);
      expect(resolved?.endsOnboarding, isTrue);

      final failResolver = ShortLinkResolver(client: MockClient((_) async => http.Response('', 404)));
      final failed = await resolveWaitingLink(
        const ShortCodeIntent(code: 'missing', rawUri: 'https://prismwalls.com/l/missing'),
        shortLinks: failResolver,
      );
      expect(failed, isNull);
    });
  });

  test('a folder invite is not named like a public folder, because it needs an account', () async {
    final invite = await resolveWaitingLink(
      const PageLinkIntent(
        path: '/folder/invite/ABCDEFGHJK',
        rawUri: 'https://prismwalls.com/folder/invite/ABCDEFGHJK',
      ),
    );
    expect(invite?.kind, WaitingLinkKind.folderInvite);
    expect(invite?.endsOnboarding, isTrue);
  });

  test('only the folder invite tells people to sign in for a folder or profile', () async {
    for (final Locale locale in AppLocalizations.supportedLocales) {
      final AppLocalizations l10n = await AppLocalizations.delegate.load(locale);
      expect(l10n.onboardingWaitingFolder, isNot(l10n.onboardingWaitingFolderInvite), reason: '$locale');
    }
    final AppLocalizations en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(en.onboardingWaitingFolder.toLowerCase(), isNot(contains('sign in')));
    expect(en.onboardingWaitingProfile.toLowerCase(), isNot(contains('sign in')));
    expect(en.onboardingWaitingFolderInvite.toLowerCase(), contains('sign in'));
  });

  group('WaitingLinkBanner', () {
    Future<void> pumpBanner(
      WidgetTester tester, {
      required WaitingLink? link,
      Size size = const Size(390, 844),
      double textScale = 1,
      Locale locale = const Locale('en'),
      TextDirection textDirection = TextDirection.ltr,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => Directionality(
            textDirection: textDirection,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: WaitingLinkBanner(
              link: link,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text('Welcome headline', key: const ValueKey<String>('welcome-child')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('wraps without truncation or overlap on a small phone with large text and long German copy', (
      tester,
    ) async {
      await pumpBanner(
        tester,
        link: const WaitingLink(WaitingLinkKind.wallpaper),
        size: const Size(320, 568),
        textScale: 1.35,
        locale: const Locale('de'),
      );

      expect(tester.takeException(), isNull);
      final Text text = tester.widget<Text>(find.textContaining('Hintergrundbild'));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNull);

      final Rect bannerRect = tester.getRect(find.byType(DecoratedBox).first);
      final Rect childRect = tester.getRect(find.byKey(const ValueKey<String>('welcome-child')));
      expect(childRect.top, greaterThanOrEqualTo(bannerRect.bottom - 0.5));
    });

    testWidgets('mirrors icon and text cleanly in RTL', (tester) async {
      await pumpBanner(tester, link: const WaitingLink(WaitingLinkKind.folder), textDirection: TextDirection.rtl);

      expect(tester.takeException(), isNull);
      final Rect iconRect = tester.getRect(find.byIcon(PrismIcons.folder));
      final Rect textRect = tester.getRect(find.text('We kept your link. The folder opens next.'));
      expect(iconRect.left, greaterThanOrEqualTo(textRect.right));
    });

    testWidgets('announces as a live region before the welcome content in semantics order', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      try {
        await pumpBanner(tester, link: const WaitingLink(WaitingLinkKind.profile));

        final List<String> labels = <String>[];
        void collect(SemanticsNode node) {
          if (node.label.isNotEmpty) labels.add(node.label);
          for (final SemanticsNode child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
            collect(child);
          }
        }

        collect(tester.getSemantics(find.byType(WaitingLinkBanner)));
        final int bannerIndex = labels.indexWhere((label) => label.contains('The profile opens next.'));
        final int childIndex = labels.indexWhere((label) => label.contains('Welcome headline'));
        expect(bannerIndex, greaterThanOrEqualTo(0));
        expect(childIndex, greaterThan(bannerIndex));

        final SemanticsNode bannerNode = tester.getSemantics(find.text('We kept your link. The profile opens next.'));
        expect(bannerNode.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('caps banner width to OnboardingLayout.maxContentWidth on wide screens', (tester) async {
      await pumpBanner(tester, link: const WaitingLink(WaitingLinkKind.wallpaper), size: const Size(1280, 800));

      final Size bannerSize = tester.getSize(find.byType(DecoratedBox).first);
      expect(bannerSize.width, lessThanOrEqualTo(OnboardingLayout.maxContentWidth));
    });
  });
}
