import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

enum PlanPeriod { weekly, monthly, annual, lifetime, unknown }

/// The Pro plan in the last CustomerInfo. [billingStore] is null when no subscription is left to manage.
typedef ActivePlan = ({PlanPeriod period, Store? billingStore, DateTime? endsAt, bool willRenew});

ActivePlan? activePlanFrom(CustomerInfo info, SubscriptionTier tier) {
  if (!tier.isPaid) return null;
  if (tier == SubscriptionTier.lifetime) {
    // Buying lifetime does not stop an older subscription, so it can still need cancelling.
    final Iterable<SubscriptionInfo> renewing = info.subscriptionsByProductIdentifier.values.where(
      (SubscriptionInfo s) => s.isActive && s.willRenew,
    );
    return (
      period: PlanPeriod.lifetime,
      billingStore: renewing.isEmpty ? null : _billingStore(renewing.first.store),
      endsAt: null,
      willRenew: false,
    );
  }
  for (final String key in PurchaseConstants.paidEntitlementKeys) {
    final EntitlementInfo? entitlement = info.entitlements.all[key];
    if (entitlement == null || !entitlement.isActive) continue;
    return (
      period: _periodOf(entitlement.productIdentifier),
      billingStore: _billingStore(entitlement.store),
      endsAt: DateTime.tryParse(entitlement.expirationDate ?? '')?.toUtc(),
      willRenew: entitlement.willRenew,
    );
  }
  return null;
}

/// Pro that Prism gave for free has no store page.
Store? _billingStore(Store store) => store == Store.promotional ? null : store;

PlanPeriod _periodOf(String productId) {
  final String id = productId.toLowerCase();
  if (id.contains('lifetime')) return PlanPeriod.lifetime;
  if (id.contains('annual') || id.contains('year')) return PlanPeriod.annual;
  if (id.contains('month')) return PlanPeriod.monthly;
  if (id.contains('week')) return PlanPeriod.weekly;
  return PlanPeriod.unknown;
}

/// The store that bills [plan] when this phone cannot open its subscription page.
Store? otherStoreOf(ActivePlan? plan, {required bool isIos}) => switch (plan?.billingStore) {
  Store.appStore || Store.macAppStore when !isIos => Store.appStore,
  Store.playStore when isIos => Store.playStore,
  _ => null,
};
