import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/premium/views/widgets/plan_label.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// Shows the store prices to a guest. It sells nothing: true means that the guest wants to sign in and go on to the
/// paywall. An offering with no plans has nothing to show, so the guest goes on.
Future<bool> showGuestPlansSheet(BuildContext context, Offering offering) async {
  final List<(PlanPeriod, String)> plans = <(PlanPeriod, String)>[
    for (final (PlanPeriod period, Package? package) in <(PlanPeriod, Package?)>[
      (PlanPeriod.annual, offering.annual),
      (PlanPeriod.monthly, offering.monthly),
      (PlanPeriod.weekly, offering.weekly),
      (PlanPeriod.lifetime, offering.lifetime),
    ])
      if (package != null) (period, package.storeProduct.priceString),
  ];
  if (plans.isEmpty) return true;
  final bool signIn =
      await showPrismSheet<bool>(
        context,
        detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
        routeName: 'guest_plans',
        builder: (BuildContext sheetContext) {
          final AppLocalizations l10n = sheetContext.l10n;
          // Beside a long price, large text leaves the plan name no room.
          final bool priceBelow = MediaQuery.textScalerOf(sheetContext).scale(1) > 1.3;
          return PrismSheetBody(
            title: l10n.premiumGuestPlansTitle,
            message: l10n.premiumGuestPlansMessage,
            actions: <Widget>[
              PrismButton(
                label: l10n.premiumGuestPlansSignIn,
                expand: true,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
            ],
            child: PrismGroup(
              children: <Widget>[
                for (final (PlanPeriod period, String price) in plans)
                  PrismRow(
                    title: planLabel(l10n, period) ?? '',
                    value: priceBelow ? null : price,
                    trailing: priceBelow ? Text(price, style: PrismTextStyles.body(sheetContext)) : null,
                    trailingBelow: true,
                  ),
              ],
            ),
          );
        },
      ) ??
      false;
  unawaited(
    analytics.track(
      PremiumPageCtaEvent(cta: signIn ? PremiumCtaValue.upgrade : PremiumCtaValue.close, surface: 'guest_plans'),
    ),
  );
  return signIn;
}
