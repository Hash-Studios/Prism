import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/coins/coin_policy.dart';
import 'package:Prism/core/coins/coin_send_age.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/coin_packs/coin_packs.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Confirms a 24 hour Pro pass for another user and sends it.
class GiftPassSheet extends StatefulWidget {
  const GiftPassSheet({super.key, required this.recipientUid, required this.recipientName});

  final String recipientUid;
  final String recipientName;

  @override
  State<GiftPassSheet> createState() => _GiftPassSheetState();
}

class _GiftPassSheetState extends State<GiftPassSheet> with CoinSendAgeWatcher<GiftPassSheet> {
  bool _sending = false;
  bool _completedAction = false;
  final LifecycleDwellSession _dwell = LifecycleDwellSession();

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
    final bool short = CoinsService.instance.balanceNotifier.value < CoinPolicy.giftPremiumPass;
    unawaited(
      analytics.track(GiftPassActionEvent(action: 'opened', recipientUid: widget.recipientUid, isShort: short)),
    );
  }

  @override
  void dispose() {
    if (!_completedAction) {
      final bool short = CoinsService.instance.balanceNotifier.value < CoinPolicy.giftPremiumPass;
      unawaited(
        analytics.track(
          GiftPassActionEvent(
            action: 'dismissed',
            recipientUid: widget.recipientUid,
            isShort: short,
            durationMs: _dwell.finish(),
          ),
        ),
      );
    }
    _dwell.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    _completedAction = true;
    setState(() => _sending = true);
    final GiftResult result = await CoinsService.instance.giftPremiumPass(widget.recipientUid);
    if (result.outcome == GiftOutcome.sent) {
      unawaited(analytics.track(GiftSentEvent(recipientUid: widget.recipientUid)));
    }
    unawaited(
      analytics.track(
        GiftPassActionEvent(
          action: 'outcome',
          recipientUid: widget.recipientUid,
          outcome: result.outcome.name,
          durationMs: _dwell.finish(),
        ),
      ),
    );
    if (!mounted) return;
    final AppLocalizations l10n = context.l10n;
    Navigator.of(context).pop();
    final String name = widget.recipientName;
    switch (result.outcome) {
      case GiftOutcome.sent:
        toasts.success(l10n.accountPassSentToPerson(name));
      case GiftOutcome.insufficient:
        showCoinShortfall(
          context,
          message: l10n.accountNotEnoughCoinsEarnInRewards,
          source: 'gift_pass',
          cost: CoinPolicy.giftPremiumPass,
        );
      case GiftOutcome.limit:
        toasts.info(l10n.accountGiftLimitReached);
      case GiftOutcome.recipientPremium:
        toasts.info(l10n.accountPersonAlreadyHasPro(name));
      case GiftOutcome.senderTooNew:
        toasts.info(l10n.accountGiftsOpenAfterSevenDays);
      case GiftOutcome.blocked:
        toasts.info(l10n.accountCannotGiftThisAccount);
      case GiftOutcome.failed:
        toasts.error(l10n.accountCouldNotSendGift);
    }
  }

  void _earnCoins() {
    _completedAction = true;
    unawaited(
      analytics.track(
        GiftPassActionEvent(
          action: 'earn_coins',
          recipientUid: widget.recipientUid,
          isShort: true,
          durationMs: _dwell.finish(),
        ),
      ),
    );
    final StackRouter router = context.router;
    Navigator.of(context).pop();
    router.pushPath('/rewards');
  }

  @override
  Widget build(BuildContext context) {
    final int price = CoinPolicy.giftPremiumPass;
    final AppLocalizations l10n = context.l10n;
    final DateTime? opensAt = watchCoinSendOpensAt();
    return ValueListenableBuilder<int>(
      valueListenable: CoinsService.instance.balanceNotifier,
      builder: (BuildContext context, int balance, _) {
        // More coins do not help an account that is too new, so it gets no Buy or Earn button.
        final bool short = opensAt == null && balance < price;
        return PopScope(
          canPop: !_sending,
          child: PrismSheetBody(
            title: context.l10n.accountGiftPassTitle,
            message: context.l10n.accountGiftPassMessage(widget.recipientName, price),
            actions: <Widget>[
              PrismButton(
                label: context.l10n.accountSendGift,
                expand: true,
                loading: _sending,
                onPressed: short || opensAt != null ? null : _send,
              ),
              if (short && CoinPacksFlag.available)
                PrismButton(
                  label: context.l10n.coinPacksBuyCoins,
                  expand: true,
                  variant: PrismButtonVariant.tonal,
                  onPressed: _sending
                      ? null
                      : () {
                          unawaited(
                            analytics.track(
                              GiftPassActionEvent(
                                action: 'buy_coins',
                                recipientUid: widget.recipientUid,
                                isShort: true,
                                durationMs: _dwell.elapsedMs,
                              ),
                            ),
                          );
                          showCoinPacksSheet(context, source: 'gift_pass');
                        },
                ),
              if (short)
                PrismButton(
                  label: context.l10n.accountEarnCoins,
                  expand: true,
                  variant: PrismButtonVariant.ghost,
                  onPressed: _earnCoins,
                ),
            ],
            child: opensAt == null
                ? null
                : Text(
                    l10n.accountGiftsOpenOn(DateFormat.MMMd(l10n.localeName).add_jm().format(opensAt)),
                    style: PrismTextStyles.body(context),
                  ),
          ),
        );
      },
    );
  }
}
