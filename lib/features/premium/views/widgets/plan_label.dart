import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/l10n/l10n.dart';

/// Null when the store product does not say how long the plan runs.
String? planLabel(AppLocalizations l10n, PlanPeriod period) => switch (period) {
  PlanPeriod.weekly => l10n.premiumPlanWeekly,
  PlanPeriod.monthly => l10n.premiumPlanMonthly,
  PlanPeriod.annual => l10n.premiumPlanYearly,
  PlanPeriod.lifetime => l10n.premiumPlanLifetime,
  PlanPeriod.unknown => null,
};
