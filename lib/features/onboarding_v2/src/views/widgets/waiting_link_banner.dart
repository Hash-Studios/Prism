import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_theme.dart';
import 'package:Prism/features/onboarding_v2/src/utils/waiting_link.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/welcome_staggered_fade.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Puts a line above the welcome page that says the opened link is safe. [child] keeps its own layout below it.
class WaitingLinkBanner extends StatelessWidget {
  const WaitingLinkBanner({super.key, required this.link, required this.child});

  final WaitingLink? link;
  final Widget child;

  static const double _fontSize = 14;
  static const double _lineHeight = 1.3;

  @override
  Widget build(BuildContext context) {
    final WaitingLink? link = this.link;
    final MediaQueryData media = MediaQuery.of(context);
    // Two lines at the current text size. The page below gets the same height as extra top padding.
    final double height = media.textScaler.scale(_fontSize) * _lineHeight * 2 + PrismSpace.sm * 2;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        MediaQuery(
          data: link == null
              ? media
              : media.copyWith(padding: media.padding.copyWith(top: media.padding.top + PrismSpace.xs + height)),
          child: child,
        ),
        if (link != null)
          Positioned(
            top: media.padding.top + PrismSpace.xs,
            left: PrismSpace.page,
            right: PrismSpace.page,
            height: height,
            child: WelcomeStaggeredFade(
              delay: Duration.zero,
              child: Semantics(
                liveRegion: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: OnboardingColors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(PrismRadius.lg),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
                    child: Row(
                      children: <Widget>[
                        Icon(switch (link.kind) {
                          WaitingLinkKind.wallpaper => Icons.wallpaper_rounded,
                          WaitingLinkKind.profile => Icons.person_rounded,
                          WaitingLinkKind.folder => Icons.folder_rounded,
                          WaitingLinkKind.invite => Icons.card_giftcard_rounded,
                        }, color: OnboardingColors.textOnDark),
                        const SizedBox(width: PrismSpace.sm),
                        Expanded(
                          child: Text(
                            switch (link.kind) {
                              WaitingLinkKind.wallpaper => context.l10n.onboardingWaitingWallpaper,
                              WaitingLinkKind.profile => context.l10n.onboardingWaitingProfile,
                              WaitingLinkKind.folder => context.l10n.onboardingWaitingFolder,
                              WaitingLinkKind.invite => context.l10n.coreReferralSaved(CoinPolicy.referral),
                            },
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTextStyles.body(
                              context,
                            ).copyWith(color: OnboardingColors.textOnDark, fontSize: _fontSize, height: _lineHeight),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
