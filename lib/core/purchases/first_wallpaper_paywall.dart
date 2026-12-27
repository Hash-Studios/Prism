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

  /// The account that saw the paywall while the phone could not store that. It keeps the paywall closed in this session.
  static String? _shownButNotStoredFor;

  @visibleForTesting
  static Future<PaywallResultValue> Function(BuildContext context, String source)? presentOverride;

  /// Forgets what this session showed, as a new start of the app does.
  @visibleForTesting
  static void resetSession() => _shownButNotStoredFor = null;

  /// Onboarding ended, or is about to end. The next wallpaper opens the paywall.
  static Future<void> arm(SettingsLocalDataSource settings) => settings.set(dueKey, true);

  /// Clears any waiting paywall, such as when a returning account signs in or an account signs out.
  static Future<void> disarm(SettingsLocalDataSource settings) async {
    if (!settings.isOpen || !settings.get<bool>(dueKey, defaultValue: false)) return;
    await settings.set(dueKey, false);
  }

  /// True when the paywall showed, so the caller opens nothing else. Once it was on screen it never opens by itself
  /// again, also when a purchase could not be confirmed. It stays due only when it never showed.
  static Future<bool> maybeShow(BuildContext context, {required String source, bool Function()? canPresent}) async {
    if (_inFlight) return false;
    _inFlight = true;
    try {
      if (!getIt.isRegistered<SettingsLocalDataSource>()) return false;
      final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
      if (!settings.isOpen || !settings.get<bool>(dueKey, defaultValue: false)) return false;
      if (!app_state.prismUser.loggedIn) return false;
      final String ownerId = app_state.prismUser.id;
      if (app_state.prismUser.premium || _shownButNotStoredFor == ownerId) {
        await _clearDue(settings, ownerId);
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
      bool shown = false;
      Future<void>? stored;
      bool isOwner() => app_state.prismUser.loggedIn && app_state.prismUser.id == ownerId;
      void store() {
        if (isOwner()) stored ??= _clearDue(settings, ownerId);
      }

      void onPresented() {
        shown = true;
        store();
      }

      await StartupModalSlot.holdWhile(() async {
        result =
            await (presentOverride?.call(context, source) ??
                PaywallOrchestrator.instance.present(
                  placement: placement,
                  source: source,
                  context: context,
                  quietWhenUnavailable: true,
                  canPresent: canShow,
                  // The phone can end the app while the native page is open, so this must not wait for its result.
                  onOpening: store,
                  onPresented: onPresented,
                ));
      }, markShown: false);
      // An account change ends the load with one of these before a page opens.
      final bool stoppedByAccountChange =
          !isOwner() && (result == PaywallResultValue.error || result == PaywallResultValue.guestSignInRequired);
      if (!_neverShown.contains(result) && !stoppedByAccountChange) onPresented();
      await stored;
      if (!shown && isOwner()) {
        if (app_state.prismUser.premium) {
          await _clearDue(settings, ownerId);
        } else if (stored != null) {
          // The native page did not open after all.
          _shownButNotStoredFor = null;
          await arm(settings);
        }
      }
      return shown;
    } catch (error, stackTrace) {
      logger.w('The paywall after the first wallpaper failed.', error: error, stackTrace: stackTrace);
      return false;
    } finally {
      _inFlight = false;
    }
  }

  static Future<void> _clearDue(SettingsLocalDataSource settings, String ownerId) async {
    _shownButNotStoredFor = ownerId;
    try {
      if (!settings.isOpen) return;
      await settings.set(dueKey, false);
      _shownButNotStoredFor = null;
    } catch (error, stackTrace) {
      logger.w('Could not clear the first-wallpaper paywall flag.', error: error, stackTrace: stackTrace);
    }
  }

  static const Set<PaywallResultValue> _neverShown = <PaywallResultValue>{
    PaywallResultValue.noOffering,
    PaywallResultValue.rcError,
    PaywallResultValue.notPresented,
  };
}
