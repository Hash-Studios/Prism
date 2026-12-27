import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/widgets.dart';

/// Says "Quest done" where the user is when a quest pays. It sits above the tabs, so it works on every screen.
/// The awards stay in [CoinsService.questAwardsNotifier] for the Rewards page to record.
class QuestAwardToasts extends StatefulWidget {
  const QuestAwardToasts({super.key, required this.child});

  final Widget child;

  @override
  State<QuestAwardToasts> createState() => _QuestAwardToastsState();
}

class _QuestAwardToastsState extends State<QuestAwardToasts> {
  final ValueNotifier<List<QuestAward>> _awards = CoinsService.instance.questAwardsNotifier;
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    _seen = _awards.value.length;
    _awards.addListener(_onAwards);
  }

  @override
  void dispose() {
    _awards.removeListener(_onAwards);
    super.dispose();
  }

  void _onAwards() {
    if (!mounted) return;
    final List<QuestAward> fresh = _awards.value.skip(_seen).toList(growable: false);
    _seen = _awards.value.length;
    if (fresh.isEmpty) return;
    toasts.success(
      context.l10n.economyQuestDoneMessage(
        fresh.fold<int>(0, (int sum, QuestAward a) => sum + a.coins),
        fresh.fold<int>(0, (int sum, QuestAward a) => sum + a.xp),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
