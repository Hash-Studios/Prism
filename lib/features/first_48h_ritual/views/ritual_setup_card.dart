import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Post-first-save "Complete your setup" card offering ONE platform-native passive lock-in.
///
/// Includes a single 56px [Glint] mark celebrating the first wallpaper set alongside plain text.
class RitualSetupCard extends StatelessWidget {
  const RitualSetupCard({
    super.key,
    required this.hookType,
    required this.onAccept,
    required this.onDismiss,
    this.alternateHookType,
    this.onSwitchAlternate,
    this.busy = false,
  });

  final RitualSetupHookType hookType;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;
  final RitualSetupHookType? alternateHookType;
  final VoidCallback? onSwitchAlternate;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final _SetupCopy copy = _copyFor(l10n, hookType);
    final String? altLabel = alternateHookType == null ? null : _altLabelFor(l10n, hookType);

    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              const Glint(mood: GlintMood.happy, size: 56),
              const SizedBox(width: PrismSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(l10n.ritual48hSetupSheetLabel, style: PrismTextStyles.eyebrow(context)),
                    const SizedBox(height: PrismSpace.xxs),
                    Semantics(header: true, child: Text(copy.title, style: PrismTextStyles.cardTitle(context))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.sm),
          Text(copy.body, style: PrismTextStyles.body(context)),
          const SizedBox(height: PrismSpace.lg),
          PrismButton(label: copy.cta, icon: copy.icon, expand: true, loading: busy, onPressed: busy ? null : onAccept),
          if (altLabel != null && onSwitchAlternate != null) ...<Widget>[
            const SizedBox(height: PrismSpace.xs),
            PrismButton(
              label: altLabel,
              variant: PrismButtonVariant.tonal,
              size: PrismButtonSize.compact,
              expand: true,
              onPressed: busy ? null : onSwitchAlternate,
            ),
          ],
          const SizedBox(height: PrismSpace.xxs),
          PrismButton(
            label: l10n.ritual48hNotNow,
            variant: PrismButtonVariant.ghost,
            size: PrismButtonSize.compact,
            expand: true,
            onPressed: busy ? null : onDismiss,
          ),
        ],
      ),
    );
  }

  static _SetupCopy _copyFor(AppLocalizations l10n, RitualSetupHookType hook) => switch (hook) {
    RitualSetupHookType.androidPinWidget => _SetupCopy(
      title: l10n.ritual48hSetupAndroidWidgetTitle,
      body: l10n.ritual48hSetupAndroidWidgetBody,
      cta: l10n.ritual48hSetupAndroidWidgetCta,
      icon: PrismIcons.widgets,
    ),
    RitualSetupHookType.androidMatchAccent => _SetupCopy(
      title: l10n.ritual48hSetupAndroidAccentTitle,
      body: l10n.ritual48hSetupAndroidAccentBody,
      cta: l10n.ritual48hSetupAndroidAccentCta,
      icon: PrismIcons.palette,
    ),
    RitualSetupHookType.androidAutoRotate => _SetupCopy(
      title: l10n.ritual48hSetupAndroidAutoRotateTitle,
      body: l10n.ritual48hSetupAndroidAutoRotateBody,
      cta: l10n.ritual48hSetupAndroidAutoRotateCta,
      icon: PrismIcons.autorenew,
    ),
    RitualSetupHookType.iosWidget => _SetupCopy(
      title: l10n.ritual48hSetupIosWidgetTitle,
      body: l10n.ritual48hSetupIosWidgetBody,
      cta: l10n.ritual48hSetupIosWidgetCta,
      icon: PrismIcons.widgets,
    ),
    RitualSetupHookType.iosShortcut => _SetupCopy(
      title: l10n.ritual48hSetupIosShortcutTitle,
      body: l10n.ritual48hSetupIosShortcutBody,
      cta: l10n.ritual48hSetupIosShortcutCta,
      icon: PrismIcons.autorenew,
    ),
  };

  static String? _altLabelFor(AppLocalizations l10n, RitualSetupHookType hook) => switch (hook) {
    RitualSetupHookType.androidPinWidget => l10n.ritual48hSetupAndroidWidgetAlt,
    RitualSetupHookType.androidMatchAccent => l10n.ritual48hSetupAndroidWidgetAlt,
    RitualSetupHookType.androidAutoRotate => l10n.ritual48hSetupAndroidAutoRotateAlt,
    RitualSetupHookType.iosWidget => l10n.ritual48hSetupIosWidgetAlt,
    RitualSetupHookType.iosShortcut => l10n.ritual48hSetupIosShortcutAlt,
  };
}

class _SetupCopy {
  const _SetupCopy({required this.title, required this.body, required this.cta, required this.icon});

  final String title;
  final String body;
  final String cta;
  final IconData icon;
}

/// Presents the calm half-height "Complete your setup" sheet after the first save.
///
/// Returns the accepted [RitualSetupHookType], or `null` if the user tapped `"Not now"` or dismissed.
Future<RitualSetupHookType?> showRitualSetupSheet(
  BuildContext context, {
  required RitualSetupHookType initialHook,
  required RitualSetupHookType Function(RitualSetupHookType current) alternateOf,
  required Future<bool> Function(RitualSetupHookType hook) onAcceptHook,
  ValueChanged<RitualSetupHookType>? onSwitchAlternate,
}) {
  return showPrismSheet<RitualSetupHookType>(
    context,
    routeName: 'ritual_48h_setup_sheet',
    detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
    builder: (BuildContext sheetContext) => _RitualSetupSheetContent(
      initialHook: initialHook,
      alternateOf: alternateOf,
      onAcceptHook: onAcceptHook,
      onSwitchAlternate: onSwitchAlternate,
    ),
  );
}

class _RitualSetupSheetContent extends StatefulWidget {
  const _RitualSetupSheetContent({
    required this.initialHook,
    required this.alternateOf,
    required this.onAcceptHook,
    this.onSwitchAlternate,
  });

  final RitualSetupHookType initialHook;
  final RitualSetupHookType Function(RitualSetupHookType current) alternateOf;
  final Future<bool> Function(RitualSetupHookType hook) onAcceptHook;
  final ValueChanged<RitualSetupHookType>? onSwitchAlternate;

  @override
  State<_RitualSetupSheetContent> createState() => _RitualSetupSheetContentState();
}

class _RitualSetupSheetContentState extends State<_RitualSetupSheetContent> {
  late RitualSetupHookType _hook = widget.initialHook;
  bool _busy = false;

  Future<void> _accept() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bool accepted = await widget.onAcceptHook(_hook);
      if (mounted) {
        Navigator.of(context).pop(accepted ? _hook : null);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _switchAlternate() {
    final RitualSetupHookType previous = _hook;
    final RitualSetupHookType next = widget.alternateOf(previous);
    widget.onSwitchAlternate?.call(previous);
    setState(() => _hook = next);
  }

  @override
  Widget build(BuildContext context) {
    final RitualSetupHookType alternate = widget.alternateOf(_hook);
    return PrismSheetBody(
      child: RitualSetupCard(
        hookType: _hook,
        alternateHookType: alternate,
        busy: _busy,
        onAccept: _accept,
        onSwitchAlternate: _switchAlternate,
        onDismiss: () => Navigator.of(context).pop(),
      ),
    );
  }
}
