import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

enum PlanPeriod { weekly, monthly, annual, lifetime, unknown }

/// The Pro plan in the last CustomerInfo. [billingStore] is null when no subscription is left to manage. [endsAt] is
/// null when there is no date to promise: lifetime, or a failed payment that the store still retries.
typedef ActivePlan = ({PlanPeriod period, Store? billingStore, DateTime? endsAt, bool willRenew});

ActivePlan? activePlanFrom(CustomerInfo info, SubscriptionTier tier) {
  if (!tier.isPaid) return null;
  final bool isIos = defaultTargetPlatform == TargetPlatform.iOS;
  final List<SubscriptionInfo> billing = info.subscriptionsByProductIdentifier.values.where(_stillBills).toList();
  // Two stores can bill the same person. The one that this phone can open comes first.
  final SubscriptionInfo? billedHere = billing
      .where((SubscriptionInfo s) => _otherStore(s.store, isIos: isIos) == null)
      .firstOrNull;
  final SubscriptionInfo? subscription = billedHere ?? billing.firstOrNull;
  if (tier == SubscriptionTier.lifetime) {
    // Buying lifetime does not stop an older subscription, so it can still need cancelling.
    return (period: PlanPeriod.lifetime, billingStore: subscription?.store, endsAt: null, willRenew: false);
  }
  for (final String key in PurchaseConstants.paidEntitlementKeys) {
    final EntitlementInfo? entitlement = info.entitlements.all[key];
    if (entitlement == null || !entitlement.isActive) continue;
    // The entitlement names only the source that ends last. A free month from Prism, a cancelled plan or the other
    // store can hide a subscription that still bills.
    if (subscription != null &&
        (!entitlement.willRenew || (billedHere != null && _otherStore(entitlement.store, isIos: isIos) != null))) {
      return (
        period: _periodOf(subscription.productIdentifier),
        billingStore: subscription.store,
        endsAt: subscription.willRenew ? _utc(subscription.expiresDate) : null,
        willRenew: subscription.willRenew,
      );
    }
    final bool free = entitlement.store == Store.promotional;
    final PlanPeriod period = _periodOf(entitlement.productIdentifier);
    final bool paymentFailed = entitlement.billingIssueDetectedAt != null && entitlement.unsubscribeDetectedAt == null;
    return (
      // Free Pro is a gift for some time, not a plan that the person bought.
      period: free && period != PlanPeriod.lifetime ? PlanPeriod.unknown : period,
      billingStore: free ? null : entitlement.store,
      endsAt: period == PlanPeriod.lifetime || paymentFailed ? null : _utc(entitlement.expirationDate),
      willRenew: entitlement.willRenew,
    );
  }
  return null;
}

/// RevenueCat reports willRenew as false after a failed payment, but the store tries again until the person cancels.
bool _stillBills(SubscriptionInfo s) =>
    s.isActive &&
    s.store != Store.promotional &&
    (s.willRenew || (s.billingIssuesDetectedAt != null && s.unsubscribeDetectedAt == null));

DateTime? _utc(String? date) => DateTime.tryParse(date ?? '')?.toUtc();

PlanPeriod _periodOf(String productId) {
  final String id = productId.toLowerCase();
  if (id.contains('lifetime')) return PlanPeriod.lifetime;
  if (id.contains('annual') || id.contains('year')) return PlanPeriod.annual;
  if (id.contains('month')) return PlanPeriod.monthly;
  if (id.contains('week')) return PlanPeriod.weekly;
  return PlanPeriod.unknown;
}

/// The store that bills [plan] when this phone cannot open its subscription page.
Store? otherStoreOf(ActivePlan? plan, {required bool isIos}) => _otherStore(plan?.billingStore, isIos: isIos);

Store? _otherStore(Store? store, {required bool isIos}) => switch (store) {
  Store.appStore || Store.macAppStore when !isIos => Store.appStore,
  Store.playStore when isIos => Store.playStore,
  _ => null,
};
