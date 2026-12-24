import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/popup/sign_in_pop_up.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/ads/biz/coin_gate.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/features/drops/biz/bloc/drops_bloc.j.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/views/widgets/unlock_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens the sign-in sheet and completes with true once the user signed in. Tests replace it.
@visibleForTesting
Future<bool> Function(BuildContext context) dropSignIn = (context) => googleSignInPopUp(context, () {});

/// Opens the unlock sheet for a locked [wall], or for every wall left when [wall] is null, and sends the choice to the
/// bloc. A guest signs in first, then gets the sheet unless the account already owns what they asked for.
void askToUnlock(BuildContext context, DropsState state, DropWall? wall) {
  if (state.drop == null) return;
  if (app_state.prismUser.loggedIn) {
    _showUnlockSheet(context, state, wall);
    return;
  }
  final DropsBloc bloc = context.read<DropsBloc>();
  unawaited(
    dropSignIn(context).then((bool signedIn) {
      if (!signedIn || !context.mounted || !app_state.prismUser.loggedIn) return;
      if (wall == null ? bloc.state.lockedWalls.isEmpty : bloc.state.unlocked.containsKey(wall.id)) return;
      _showUnlockSheet(context, bloc.state, wall);
    }),
  );
}

void _showUnlockSheet(BuildContext context, DropsState state, DropWall? wall) {
  final DropEntity? drop = state.drop;
  if (drop == null) return;
  final DropsBloc bloc = context.read<DropsBloc>();
  unawaited(
    showDropUnlockSheet(
      context,
      drop: drop,
      wall: wall,
      locked: state.lockedWalls,
      onUnlock: (wallId) => bloc.add(DropsEvent.unlockRequested(wallId: wallId)),
      onWatch: () => CoinGate.forContext(
        context,
      ).watchAdForCoins(sourceTag: 'drops.unlock.ad', upsellSource: 'drops_unlock', isMounted: () => context.mounted),
    ),
  );
}

void toastUnlockResult(BuildContext context, DropUnlockResult result) {
  final AppLocalizations l10n = context.l10n;
  switch (result.outcome) {
    case DropUnlockOutcome.unlocked:
      toasts.success(l10n.economyDropUnlockedCountToast(result.unlocked.length));
    case DropUnlockOutcome.alreadyUnlocked:
      toasts.info(l10n.economyDropAlreadyUnlocked);
    case DropUnlockOutcome.notLive:
      toasts.error(l10n.economyDropOver);
    case DropUnlockOutcome.insufficient:
      showCoinShortfall(context, message: l10n.economyNotEnoughCoins, source: 'drops', cost: result.price);
    case DropUnlockOutcome.failed:
      toasts.error(l10n.economyDropUnlockFailed);
  }
}

/// Admins only: asks for a new name for [drop] and sends it to the bloc.
Future<void> askToRenameDrop(BuildContext context, DropEntity drop) async {
  final DropsBloc bloc = context.read<DropsBloc>();
  final String? title = await showPrismSheet<String>(
    context,
    routeName: 'drop_rename_sheet',
    builder: (_) => _RenameDropSheet(initial: drop.displayTitle(context.l10n)),
  );
  if (title == null || title.isEmpty) return;
  bloc.add(DropsEvent.renameRequested(title: title));
}

/// Owns its text controller, so the controller lives until the sheet's exit animation ends.
class _RenameDropSheet extends StatefulWidget {
  const _RenameDropSheet({required this.initial});

  final String initial;

  @override
  State<_RenameDropSheet> createState() => _RenameDropSheetState();
}

class _RenameDropSheetState extends State<_RenameDropSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      title: context.l10n.economyDropRename,
      actions: <Widget>[
        PrismButton(
          label: context.l10n.actionDone,
          expand: true,
          onPressed: () => Navigator.of(context).pop(_name.text.trim()),
        ),
      ],
      child: PrismTextField(
        controller: _name,
        hint: context.l10n.economyDropRenameHint,
        maxLength: 40,
        autofocus: true,
      ),
    );
  }
}

void toastRenameResult(BuildContext context, DropRenameResult result) {
  if (result.ok) {
    toasts.success(context.l10n.economyDropRenamed);
  } else {
    toasts.error(context.l10n.economyDropRenameFailed);
  }
}
