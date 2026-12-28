import 'dart:math' as math;

import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_theme.dart';
import 'package:Prism/features/onboarding_v2/src/utils/waiting_link.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/welcome_staggered_fade.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Puts a line above the welcome page that says the opened link is safe. [child] keeps its own layout below it.
class WaitingLinkBanner extends StatelessWidget {
  const WaitingLinkBanner({super.key, required this.link, required this.child});

  final WaitingLink? link;
  final Widget child;

  static const double _fontSize = 14;
  static const double _lineHeight = 1.3;
  static const double _iconSize = 24;

  static String _messageFor(BuildContext context, WaitingLinkKind kind) => switch (kind) {
    WaitingLinkKind.wallpaper => context.l10n.onboardingWaitingWallpaper,
    WaitingLinkKind.profile => context.l10n.onboardingWaitingProfile,
    WaitingLinkKind.folder => context.l10n.onboardingWaitingFolder,
    WaitingLinkKind.folderInvite => context.l10n.onboardingWaitingFolderInvite,
    WaitingLinkKind.invite => context.l10n.coreReferralSaved(CoinPolicy.referral),
  };

  @override
  Widget build(BuildContext context) {
    final WaitingLink? link = this.link;
    final MediaQueryData media = MediaQuery.of(context);
    final TextStyle textStyle = PrismTextStyles.body(
      context,
    ).copyWith(color: OnboardingColors.textOnDark, fontSize: _fontSize, height: _lineHeight);

    return LayoutBuilder(
      builder: (context, constraints) {
        final String? message = link == null ? null : _messageFor(context, link.kind);
        double extraTop = 0;
        if (message != null) {
          final double horizontalInset = media.padding.left + media.padding.right + PrismSpace.page * 2;
          final double maxBannerWidth = math.min(
            OnboardingLayout.maxContentWidth,
            math.max(0.0, constraints.maxWidth - horizontalInset),
          );
          final double textMaxWidth = math.max(0.0, maxBannerWidth - PrismSpace.md * 2 - _iconSize - PrismSpace.sm);
          final TextPainter painter = TextPainter(
            text: TextSpan(text: message, style: textStyle),
            textDirection: Directionality.of(context),
            textScaler: media.textScaler,
          )..layout(maxWidth: textMaxWidth);
          final double naturalHeight = math.max(_iconSize, painter.height) + PrismSpace.sm * 2;
          painter.dispose();
          final double maxExtraTop = math.max(
            0.0,
            constraints.maxHeight - media.padding.top - media.padding.bottom - 120,
          );
          extraTop = math.min(PrismSpace.xs + naturalHeight, maxExtraTop);
        }

        return Semantics(
          container: true,
          explicitChildNodes: true,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Semantics(
                container: true,
                explicitChildNodes: true,
                sortKey: const OrdinalSortKey(1),
                child: MediaQuery(
                  data: link == null
                      ? media
                      : media.copyWith(padding: media.padding.copyWith(top: media.padding.top + extraTop)),
                  child: child,
                ),
              ),
              if (link != null && message != null)
                Positioned(
                  top: media.padding.top + PrismSpace.xs,
                  left: media.padding.left + PrismSpace.page,
                  right: media.padding.right + PrismSpace.page,
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    sortKey: const OrdinalSortKey(0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: OnboardingLayout.maxContentWidth),
                        child: WelcomeStaggeredFade(
                          delay: Duration.zero,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: OnboardingColors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(PrismRadius.lg),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md, vertical: PrismSpace.sm),
                              child: Row(
                                children: <Widget>[
                                  ExcludeSemantics(
                                    child: Icon(
                                      switch (link.kind) {
                                        WaitingLinkKind.wallpaper => Icons.wallpaper_rounded,
                                        WaitingLinkKind.profile => Icons.person_rounded,
                                        WaitingLinkKind.folder || WaitingLinkKind.folderInvite => Icons.folder_rounded,
                                        WaitingLinkKind.invite => Icons.card_giftcard_rounded,
                                      },
                                      size: _iconSize,
                                      color: OnboardingColors.textOnDark,
                                    ),
                                  ),
                                  const SizedBox(width: PrismSpace.sm),
                                  Expanded(child: Text(message, style: textStyle)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
