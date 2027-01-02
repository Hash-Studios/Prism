import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

/// Saves a setup. It sits next to the picture, not on it, because a screenshot is full of icons already.
class SetupHeart extends StatelessWidget {
  const SetupHeart({super.key, required this.setup, required this.surface, this.filled = false});

  final HomeSetup setup;
  final String surface;

  /// Draws a neutral circle behind the heart.
  final bool filled;

  Future<void> _toggle(BuildContext context, bool saved) async {
    final AppLocalizations l10n = context.l10n;
    if (!await requireSignedInAction(context, triggerSource: 'setup_save', title: l10n.setupsSaveSignIn)) return;
    final SavedSetupsStore store = getIt<SavedSetupsStore>();
    // After a sign-in from this tap, the list of the new account loads first.
    await store.ensureLoaded().catchError((Object _) {});
    PrismHaptics.selection();
    if (!await store.setSaved(setup.id, saved: !saved, surface: surface)) toasts.error(l10n.setupsSaveError);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<String>>(
    valueListenable: getIt<SavedSetupsStore>(),
    builder: (BuildContext context, List<String> ids, _) {
      final bool saved = ids.contains(setup.id);
      return PrismIconButton(
        icon: saved ? PrismIcons.favoriteFilled : PrismIcons.favorite,
        tooltip: saved ? context.l10n.setupsUnsave(setup.name) : context.l10n.setupsSave(setup.name),
        filled: filled,
        color: saved ? Theme.of(context).colorScheme.primary : null,
        onPressed: () => _toggle(context, saved),
      );
    },
  );
}
