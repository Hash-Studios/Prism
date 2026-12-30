import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_progress.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/domain/entities/onboarding_starter_creator_entity.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_theme.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/interest_category_tile.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_fade_mask.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_frame.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_load_failure.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_skip_button.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

const int _maxPrecachedStarterCreators = 2;

/// Selects at most the first [maxCreators] starter-pack creators to eagerly precache during Step 1 so onboarding
/// avoids bursting 24-48 images (2-6 MB) before Step 2. Returns an empty list in Low Data Mode.
@visibleForTesting
List<String> starterPackPrecacheUrls(
  List<OnboardingStarterCreatorEntity> creators, {
  required bool lowDataMode,
  int maxCreators = _maxPrecachedStarterCreators,
}) {
  if (lowDataMode || maxCreators <= 0) return const <String>[];
  final List<String> urls = <String>[];
  for (final OnboardingStarterCreatorEntity creator in creators.take(maxCreators)) {
    if (creator.photoUrl.isNotEmpty) {
      urls.add(creator.photoUrl);
    }
    for (final String url in creator.previewUrls) {
      if (url.isNotEmpty) {
        urls.add(url);
      }
    }
  }
  return urls;
}

/// F1 unique content: interest category tiles grid.
/// Background, headline, progress, button, and helper text are owned by the shell overlay.
class F1InterestsPage extends StatelessWidget {
  const F1InterestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OnboardingV2Bloc, OnboardingV2State>(
      listenWhen: (prev, curr) => prev.starterPackData.creators.isEmpty && curr.starterPackData.creators.isNotEmpty,
      listener: (context, state) {
        final List<String> urls = starterPackPrecacheUrls(
          state.starterPackData.creators,
          lowDataMode: LowDataMode.enabled.value,
        );
        for (final String url in urls) {
          precacheImage(
            CachedNetworkImageProvider(url, cacheManager: PrismImageCache.instance),
            context,
            onError: (_, _) {},
          );
        }
      },
      buildWhen: (prev, curr) => prev.interestsData != curr.interestsData || prev.loadStatus != curr.loadStatus,
      builder: (context, state) {
        final interestsData = state.interestsData;
        final available = interestsData.available;

        return OnboardingFrame(
          builder: (context, sx, sy) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: OnboardingLayout.tilesY * sy,
                  left: OnboardingLayout.tilesX * sx,
                  right: OnboardingLayout.tilesX * sx,
                  height: OnboardingLayout.tilesHeight * sy,
                  child: available.isEmpty
                      ? (state.loadStatus == LoadStatus.loading || state.loadStatus == LoadStatus.initial)
                            ? const Center(child: PrismSpinner(size: 18, color: Colors.white))
                            : OnboardingLoadFailure(
                                message: context.l10n.onboardingLoadCategoriesFailed,
                                onRetry: () =>
                                    context.read<OnboardingV2Bloc>().add(const OnboardingV2Event.loadRetried()),
                              )
                      : OnboardingFadeMask(
                          stops: const [0.01, 0.10, 0.82, 1.0],
                          child: GridView.builder(
                            padding: const EdgeInsets.fromLTRB(0, 25, 0, 60),
                            physics: const BouncingScrollPhysics(),
                            itemCount: available.length,
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: OnboardingLayout.tileGap * sx,
                              mainAxisSpacing: OnboardingLayout.tileGap * sy,
                              childAspectRatio: (OnboardingLayout.tileSize * sx) / (OnboardingLayout.tileSize * sy),
                            ),
                            itemBuilder: (context, index) {
                              final category = available[index];
                              return InterestCategoryTile(
                                name: category,
                                imageUrl: interestsData.categoryImages[category],
                                isSelected: interestsData.selected.contains(category),
                                onTap: () =>
                                    context.read<OnboardingV2Bloc>().add(OnboardingV2Event.interestToggled(category)),
                              );
                            },
                          ),
                        ),
                ),
                OnboardingSkipButton(
                  sx: sx,
                  sy: sy,
                  color: OnboardingColors.textPrimary,
                  onTap: () => context.read<OnboardingV2Bloc>().add(const OnboardingV2Event.interestsSkipped()),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
