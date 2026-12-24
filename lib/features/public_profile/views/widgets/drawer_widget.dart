import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/state/auth_runtime.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/share/create_dynamic_link.dart';
import 'package:Prism/features/onboarding_v2/src/common/onboarding_v2_keys.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/main.dart' as main;
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The end drawer of the signed-in user's own profile: Pro status, their content, account links and log out.
class ProfileDrawer extends StatelessWidget {
  const ProfileDrawer({super.key});

  void _trackDrawerAction(AnalyticsActionValue action, {required String sourceContext}) {
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.profileDrawer,
          action: action,
          sourceContext: sourceContext,
          itemType: ItemTypeValue.user,
          itemId: app_state.prismUser.id,
        ),
      ),
    );
  }

  /// Closes the drawer, then opens [route].
  void _go(BuildContext context, PageRouteInfo route) {
    final StackRouter router = context.router;
    Navigator.pop(context);
    unawaited(router.push(route));
  }

  Future<void> _shareProfile(BuildContext context) async {
    final AppLocalizations l10n = context.l10n;
    // The drawer sits on the user's own profile, so its loaded walls feed the link preview card.
    final PublicProfileState profile = context.read<PublicProfileBloc>().state;
    final bool ownWalls = profile.status == LoadStatus.success && profile.profileId == app_state.prismUser.id;
    try {
      final bool shared = await createUserDynamicLink(
        app_state.prismUser.name,
        app_state.prismUser.username,
        app_state.prismUser.email,
        app_state.prismUser.bio,
        app_state.prismUser.profilePhoto,
        context: context,
        wallpaperCount: ownWalls && !profile.hasMoreWalls ? profile.walls.length : null,
        gallery: ownWalls
            ? profile.walls.map((wall) => wall.wallpaperThumb ?? wall.wallpaperUrl).toList()
            : const <String>[],
        l10n: l10n,
      );
      unawaited(
        analytics.track(
          SettingsMaintenanceResultEvent(
            action: 'share_profile',
            result: shared ? 'success' : 'blocked',
            detail: 'drawer',
          ),
        ),
      );
    } catch (_) {
      unawaited(
        analytics.track(
          const SettingsMaintenanceResultEvent(action: 'share_profile', result: 'failure', detail: 'drawer'),
        ),
      );
      toasts.error(l10n.accountCouldNotCreateLink);
    }
  }

  Future<void> _openPro(BuildContext context) async {
    PrismHaptics.tap();
    _trackDrawerAction(AnalyticsActionValue.buyPremiumTapped, sourceContext: 'profile_drawer_pro_card');
    await PaywallOrchestrator.instance.presentOrRequireSignIn(
      context,
      placement: PaywallPlacement.mainUpsell,
      source: 'profile_drawer_pro_card',
    );
  }

  Future<void> _logOut(BuildContext context) async {
    final AppLocalizations l10n = context.l10n;
    _trackDrawerAction(AnalyticsActionValue.drawerLogoutTapped, sourceContext: 'profile_drawer_logout');
    final bool confirmed = await showPrismConfirm(
      context,
      title: l10n.accountLogOutOfPrismQuestion,
      message: l10n.accountLogoutConfirmation,
      confirmLabel: l10n.accountLogOut,
    );
    if (!confirmed) {
      unawaited(
        analytics.track(
          const SettingsAuthActionResultEvent(
            action: AnalyticsActionValue.drawerLogoutTapped,
            result: EventResultValue.cancelled,
            reason: AnalyticsReasonValue.userCancelled,
          ),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    // Finish signing out before the restart, or the restarted app still sees the old
    // session and stays on the splash screen. The restart closes this drawer.
    final bool signedOut = await globalGoogleAuth.signOutGoogle();
    unawaited(
      analytics.track(
        SettingsAuthActionResultEvent(
          action: AnalyticsActionValue.drawerLogoutTapped,
          result: signedOut ? EventResultValue.success : EventResultValue.failure,
          reason: signedOut ? null : AnalyticsReasonValue.error,
        ),
      ),
    );
    if (!signedOut) {
      toasts.error(l10n.accountLogoutFailed);
      return;
    }
    await resetOnboardingLocalState(getIt<SettingsLocalDataSource>());
    if (context.mounted) {
      main.RestartWidget.restartApp(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool premium = app_state.prismUser.premium;
    return Drawer(
      backgroundColor: cs.surface,
      width: math.min(340, MediaQuery.sizeOf(context).width * 0.84),
      child: ListView(
        padding: EdgeInsetsDirectional.fromSTEB(
          PrismSpace.page,
          MediaQuery.paddingOf(context).top + PrismSpace.md,
          PrismSpace.page,
          MediaQuery.paddingOf(context).bottom + PrismSpace.xl,
        ),
        children: <Widget>[
          PrismCard(
            // Members who are not Pro yet can open the offer from here. Pro members only see their benefits.
            onTap: premium ? null : () => unawaited(_openPro(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.workspace_premium_rounded, size: 22, color: cs.primary),
                    const SizedBox(width: PrismSpace.xs),
                    Text(context.l10n.accountPrismPro, style: PrismTextStyles.cardTitle(context)),
                  ],
                ),
                const SizedBox(height: PrismSpace.xxs),
                Text(
                  premium ? context.l10n.accountPremiumBenefitsActive : context.l10n.accountPremiumBenefitsInactive,
                  style: PrismTextStyles.body(context),
                ),
                if (!premium) ...<Widget>[
                  const SizedBox(height: PrismSpace.sm),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          context.l10n.wallpaperSeePrismPro,
                          style: PrismTextStyles.rowTitle(context).copyWith(color: cs.primary),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 20, color: cs.primary),
                    ],
                  ),
                ],
              ],
            ),
          ),
          PrismSectionHeader(title: context.l10n.accountYourContent, small: true),
          PrismGroup(
            children: <Widget>[
              PrismRow(
                icon: Icons.photo_library_rounded,
                title: context.l10n.accountLibrary,
                onTap: () {
                  _trackDrawerAction(AnalyticsActionValue.drawerLibraryTapped, sourceContext: 'profile_drawer_library');
                  _go(context, LibraryRoute());
                },
              ),
            ],
          ),
          PrismSectionHeader(title: context.l10n.accountAccount, small: true),
          PrismGroup(
            children: <Widget>[
              PrismRow(
                icon: Icons.ios_share_rounded,
                title: context.l10n.accountShareProfile,
                onTap: () {
                  PrismHaptics.tap();
                  _trackDrawerAction(
                    AnalyticsActionValue.drawerSharePrismTapped,
                    sourceContext: 'profile_drawer_share_profile',
                  );
                  unawaited(_shareProfile(context));
                },
              ),
              PrismRow(
                icon: Icons.settings_rounded,
                title: context.l10n.accountSettings,
                onTap: () {
                  _trackDrawerAction(AnalyticsActionValue.settingsOpened, sourceContext: 'profile_drawer_settings');
                  _go(context, const SettingsRoute());
                },
              ),
              PrismRow(
                icon: Icons.info_outline_rounded,
                title: context.l10n.accountAbout,
                onTap: () {
                  _trackDrawerAction(AnalyticsActionValue.actionChipTapped, sourceContext: 'profile_drawer_about');
                  _go(context, AboutRoute());
                },
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          PrismGroup(
            children: <Widget>[
              PrismRow(
                icon: Icons.logout_rounded,
                title: context.l10n.accountLogOut,
                destructive: true,
                showChevron: false,
                onTap: () => unawaited(_logOut(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
