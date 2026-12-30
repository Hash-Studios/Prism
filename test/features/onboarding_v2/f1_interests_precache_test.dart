import 'dart:async';
import 'dart:io';

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/views/pages/f1_interests_page.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockOnboardingBloc extends MockBloc<OnboardingV2Event, OnboardingV2State> implements OnboardingV2Bloc {}

class _MockCacheManager extends Mock implements BaseCacheManager {}

List<OnboardingStarterCreatorEntity> _creators(int count) => List<OnboardingStarterCreatorEntity>.generate(
  count,
  (int i) => OnboardingStarterCreatorEntity(
    userId: 'u$i',
    email: 'creator$i@example.com',
    name: 'Creator $i',
    photoUrl: 'https://cdn.example.com/avatar_$i.jpg',
    previewUrls: <String>[
      'https://cdn.example.com/c${i}_p0.jpg',
      'https://cdn.example.com/c${i}_p1.jpg',
      'https://cdn.example.com/c${i}_p2.jpg',
    ],
    rank: i,
    followerCount: 1000 - i,
  ),
);

void main() {
  tearDown(() {
    LowDataMode.enabled.value = false;
    PrismImageCache.testOverride = null;
  });

  test('starterPackPrecacheUrls caps precaching at 2 creators and returns empty in LowDataMode', () {
    final List<OnboardingStarterCreatorEntity> creators = _creators(6);

    final List<String> urls = starterPackPrecacheUrls(creators, lowDataMode: false);
    expect(urls, <String>[
      'https://cdn.example.com/avatar_0.jpg',
      'https://cdn.example.com/c0_p0.jpg',
      'https://cdn.example.com/c0_p1.jpg',
      'https://cdn.example.com/c0_p2.jpg',
      'https://cdn.example.com/avatar_1.jpg',
      'https://cdn.example.com/c1_p0.jpg',
      'https://cdn.example.com/c1_p1.jpg',
      'https://cdn.example.com/c1_p2.jpg',
    ]);

    expect(starterPackPrecacheUrls(creators, lowDataMode: true), isEmpty);
  });

  testWidgets('F1InterestsPage only precaches first 2 starter-pack creators and skips in LowDataMode', (tester) async {
    final List<String> fetchedUrls = <String>[];
    final _MockCacheManager cache = _MockCacheManager();
    when(
      () => cache.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((Invocation invocation) {
      fetchedUrls.add(invocation.positionalArguments.first as String);
      return Stream<FileResponse>.error(const SocketException('offline'));
    });
    PrismImageCache.testOverride = cache;

    Future<void> pumpAndEmitCreators() async {
      final _MockOnboardingBloc bloc = _MockOnboardingBloc();
      final StreamController<OnboardingV2State> states = StreamController<OnboardingV2State>.broadcast();
      addTearDown(states.close);
      final OnboardingV2State initial = OnboardingV2State.initial().copyWith(
        step: OnboardingV2Step.interests,
        loadStatus: LoadStatus.success,
        interestsData: const OnboardingInterestsData(
          available: <String>['Nature'],
          selected: <String>[],
          categoryImages: <String, String>{},
        ),
      );
      whenListen(bloc, states.stream, initialState: initial);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider<OnboardingV2Bloc>.value(value: bloc, child: const F1InterestsPage()),
          ),
        ),
      );
      await tester.pump();

      states.add(
        initial.copyWith(
          starterPackData: OnboardingStarterPackData(creators: _creators(5), selectedEmails: const <String>{}),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
    }

    await pumpAndEmitCreators();
    expect(fetchedUrls, hasLength(8));
    expect(fetchedUrls.where((String u) => u.contains('_2') || u.contains('c2_')), isEmpty);

    fetchedUrls.clear();
    LowDataMode.enabled.value = true;
    await pumpAndEmitCreators();
    expect(fetchedUrls, isEmpty);
  });
}
