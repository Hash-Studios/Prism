import 'dart:async';

import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Shown while the account is deleted. After [leaveAfter] the user can close it, and the deletion keeps running.
class DeletingAccountSheet extends StatefulWidget {
  const DeletingAccountSheet({super.key});

  static const Duration leaveAfter = Duration(seconds: 20);

  @override
  State<DeletingAccountSheet> createState() => _DeletingAccountSheetState();
}

class _DeletingAccountSheetState extends State<DeletingAccountSheet> {
  bool _canLeave = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(DeletingAccountSheet.leaveAfter, () => setState(() => _canLeave = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canLeave,
      child: PrismSheetBody(
        mood: GlintMood.curious,
        centered: true,
        title: context.l10n.accountDeletingYourAccount,
        message: context.l10n.accountDeletingKeepOpen,
        showCloseButton: false,
        showHandle: false,
        actions: <Widget>[
          if (_canLeave)
            PrismButton(
              label: context.l10n.accountDeletingKeepUsing,
              expand: true,
              variant: PrismButtonVariant.tonal,
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }
}
