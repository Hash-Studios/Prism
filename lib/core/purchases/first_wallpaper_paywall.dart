import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/purchases/paywall_orchestrator.dart';
import 'package:Prism/core/startup/startup_sheet.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/logger/logger.dart';
import 'package:flutter/material.dart';

/// The one paywall a new person sees by itself. It opens right after their first wallpaper is set or saved, in
/// onboarding or later in the app, so it never comes before Prism did something for them.
// ignore: avoid_classes_with_only_static_members
abstract final class FirstWallpaperPaywall {
  /// The placement the old paywall at the end of onboarding used, so reports compare the two.
  static const String placement = 'onboarding_completion';
  static const String dueKey = 'first_wallpaper_paywall_due';

  static bool _inFlight = false;

  @visibleForTesting
  static Future<PaywallResultValue> Function(BuildContext context, String source)? presentOverride;

  /// Onboarding ended, or is about to end. The next wallpaper opens the paywall.
  static Future<void> arm(SettingsLocalDataSource settings) => settings.set(dueKey, true);

  /// Clears any waiting paywall, such as when a returning account signs in or an account signs out.
  static Future<void> disarm(SettingsLocalDataSource settings) async {
    if (!settings.isOpen || !settings.get<bool>(dueKey, defaultValue: false)) return;
    await settings.set(dueKey, false);
  }

  /// True when the paywall showed, so the caller opens nothing else. It stays due when the plans did not load.
  static Future<bool> maybeShow(BuildContext context, {required String source, bool Function()? canPresent}) async {
    if (_inFlight) return false;
    _inFlight = true;
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return false;
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      if (!settings.isOpen || !settings.get<bool>(dueKey, defaultValue: false)) return false;
      if (!app_state.prismUser.loggedIn) return false;
      final String ownerId = app_state.prismUser.id;
      if (app_state.prismUser.premium) {
        await _clearDue(settings);
        return false;
      }
      if (PaywallOrchestrator.instance.presenting.value || StartupModalSlot.isHeld) return false;
      bool canShow() =>
          context.mounted &&
          ModalRoute.of(context)?.isCurrent != false &&
          app_state.prismUser.loggedIn &&
          app_state.prismUser.id == ownerId &&
          !app_state.prismUser.premium &&
          (canPresent?.call() ?? true);
      if (!canShow()) return false;
      late final PaywallResultValue result;
      await StartupModalSlot.holdWhile(() async {
        result =
            await (presentOverride?.call(context, source) ??
                PaywallOrchestrator.instance.present(
                  placement: placement,
                  source: source,
                  context: context,
                  quietWhenUnavailable: true,
                  canPresent: canShow,
                ));
      }, markShown: false);
      if (!_shown.contains(result)) {
        if (app_state.prismUser.loggedIn && app_state.prismUser.id == ownerId && app_state.prismUser.premium) {
          await _clearDue(settings);
        }
        return false;
      }
      if (app_state.prismUser.loggedIn && app_state.prismUser.id == ownerId) {
        await _clearDue(settings);
      }
      return true;
    } catch (error, stackTrace) {
      logger.w('The paywall after the first wallpaper failed.', error: error, stackTrace: stackTrace);
      return false;
    } finally {
      _inFlight = false;
    }
  }

  static Future<void> _clearDue(SettingsLocalDataSource settings) async {
    try {
      if (settings.isOpen) await settings.set(dueKey, false);
    } catch (error, stackTrace) {
      logger.w('Could not clear the first-wallpaper paywall flag.', error: error, stackTrace: stackTrace);
    }
  }

  static const Set<PaywallResultValue> _shown = <PaywallResultValue>{
    PaywallResultValue.purchased,
    PaywallResultValue.restored,
    PaywallResultValue.cancelled,
    PaywallResultValue.paymentPending,
  };
}
