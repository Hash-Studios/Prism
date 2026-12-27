import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/restore_message.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

CustomerInfo _info({
  String product = 'prism_v3_pro_annual',
  Store store = Store.appStore,
  String? expires = '2099-03-04T10:00:00Z',
  bool willRenew = true,
  String? billingIssue,
  Map<String, SubscriptionInfo> subscriptions = const <String, SubscriptionInfo>{},
}) {
  final Map<String, EntitlementInfo> entitlements = <String, EntitlementInfo>{
    PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
      PurchaseConstants.entitlementV3ProAccess,
      true,
      willRenew,
      '2026-01-01T00:00:00Z',
      '2026-01-01T00:00:00Z',
      product,
      false,
      store: store,
      expirationDate: expires,
      billingIssueDetectedAt: billingIssue,
    ),
  };
  return CustomerInfo(
    EntitlementInfos(entitlements, entitlements),
    const <String, String?>{},
    const <String>[],
    const <String>[],
    const <StoreTransaction>[],
    '',
    'u1',
    const <String, String?>{},
    '',
    subscriptionsByProductIdentifier: subscriptions,
  );
}

SubscriptionInfo _subscription(String product, Store store, {bool willRenew = true, String? billingIssue}) =>
    SubscriptionInfo(
      product,
      '2026-01-01T00:00:00Z',
      false,
      true,
      willRenew,
      store: store,
      expiresDate: '2099-02-01T00:00:00Z',
      billingIssuesDetectedAt: billingIssue,
    );

Map<String, SubscriptionInfo> _byProduct(List<SubscriptionInfo> subscriptions) => <String, SubscriptionInfo>{
  for (final SubscriptionInfo s in subscriptions) s.productIdentifier: s,
};

void main() {
  test('reads the period, store and end date of a subscription', () {
    for (final (String product, PlanPeriod period) in <(String, PlanPeriod)>[
      ('prism_v3_pro_annual', PlanPeriod.annual),
      ('prism_v3_pro_monthly', PlanPeriod.monthly),
      ('prism_v3_pro_weekly', PlanPeriod.weekly),
      ('prism_other', PlanPeriod.unknown),
    ]) {
      expect(activePlanFrom(_info(product: product), SubscriptionTier.pro), (
        period: period,
        billingStore: Store.appStore,
        endsAt: DateTime.utc(2099, 3, 4, 10),
        willRenew: true,
      ));
    }
    expect(activePlanFrom(_info(), SubscriptionTier.free), isNull);
  });

  test('Pro that Prism gave for free has no store to manage it in', () {
    expect(activePlanFrom(_info(store: Store.promotional), SubscriptionTier.pro)?.billingStore, isNull);
  });

  test('lifetime has a store only while an older subscription still renews', () {
    const SubscriptionInfo renewing = SubscriptionInfo(
      'prism_v3_pro_monthly',
      '2026-01-01T00:00:00Z',
      false,
      true,
      true,
      store: Store.playStore,
    );
    expect(activePlanFrom(_info(expires: null), SubscriptionTier.lifetime)?.billingStore, isNull);
    expect(
      activePlanFrom(
        _info(expires: null, subscriptions: const <String, SubscriptionInfo>{'prism_v3_pro_monthly': renewing}),
        SubscriptionTier.lifetime,
      )?.billingStore,
      Store.playStore,
    );
  });

  group('two sources of Pro', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('a free month from Prism does not hide the subscription that still bills', () {
      final ActivePlan? plan = activePlanFrom(
        _info(
          product: 'rc_promo_prism_v3_pro_access_monthly',
          store: Store.promotional,
          willRenew: false,
          subscriptions: _byProduct(<SubscriptionInfo>[_subscription('prism_v3_pro_annual', Store.playStore)]),
        ),
        SubscriptionTier.pro,
      );
      expect(plan, (
        period: PlanPeriod.annual,
        billingStore: Store.playStore,
        endsAt: DateTime.utc(2099, 2),
        willRenew: true,
      ));
    });

    for (final (SubscriptionTier tier, String? expires) in <(SubscriptionTier, String?)>[
      (SubscriptionTier.pro, '2099-03-04T10:00:00Z'),
      (SubscriptionTier.lifetime, null),
    ]) {
      test('with both stores billing, a ${tier.name} member manages the one this phone can open', () {
        final CustomerInfo info = _info(
          expires: expires,
          subscriptions: _byProduct(<SubscriptionInfo>[
            _subscription('prism_v3_pro_annual', Store.appStore),
            _subscription('prism_v3_pro_monthly', Store.playStore),
          ]),
        );
        expect(activePlanFrom(info, tier)?.billingStore, Store.playStore);
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        expect(activePlanFrom(info, tier)?.billingStore, Store.appStore);
      });
    }

    test('lifetime keeps the store of an older subscription with a failed payment', () {
      final SubscriptionInfo failed = _subscription(
        'prism_v3_pro_monthly',
        Store.playStore,
        willRenew: false,
        billingIssue: '2026-12-01T00:00:00Z',
      );
      expect(
        activePlanFrom(
          _info(expires: null, subscriptions: _byProduct(<SubscriptionInfo>[failed])),
          SubscriptionTier.lifetime,
        )?.billingStore,
        Store.playStore,
      );
    });
  });

  test('free Pro is not named after a plan the person never bought', () {
    ActivePlan free(String duration) => activePlanFrom(
      _info(product: 'rc_promo_prism_v3_pro_access_$duration', store: Store.promotional, willRenew: false),
      SubscriptionTier.pro,
    )!;
    expect(free('monthly').period, PlanPeriod.unknown);
    expect(free('monthly').endsAt, DateTime.utc(2099, 3, 4, 10));
    // RevenueCat gives free lifetime access an end date about 200 years away.
    expect(free('lifetime').period, PlanPeriod.lifetime);
    expect(free('lifetime').endsAt, isNull);
  });

  test('a failed payment does not read as a plan that ends', () {
    final ActivePlan? plan = activePlanFrom(
      _info(willRenew: false, billingIssue: '2026-12-01T00:00:00Z'),
      SubscriptionTier.pro,
    );
    expect(plan?.billingStore, Store.appStore);
    expect(plan?.endsAt, isNull);
  });

  test('names the other store only when this phone cannot manage the plan', () {
    ActivePlan plan(Store store) => activePlanFrom(_info(store: store), SubscriptionTier.pro)!;
    expect(otherStoreOf(plan(Store.appStore), isIos: true), isNull);
    expect(otherStoreOf(plan(Store.playStore), isIos: false), isNull);
    expect(otherStoreOf(plan(Store.appStore), isIos: false), Store.appStore);
    expect(otherStoreOf(plan(Store.playStore), isIos: true), Store.playStore);
    expect(otherStoreOf(plan(Store.unknownStore), isIos: true), isNull);
    expect(otherStoreOf(null, isIos: true), isNull);
  });

  test('a restore refused for another Prism account says so', () {
    final AppLocalizationsEn l10n = AppLocalizationsEn();
    for (final PurchasesErrorCode code in <PurchasesErrorCode>[
      PurchasesErrorCode.receiptAlreadyInUseError,
      PurchasesErrorCode.receiptInUseByOtherSubscriberError,
    ]) {
      expect(restoreErrorMessage(l10n, PlatformException(code: '${code.index}')), l10n.accountPurchaseOnOtherSignIn);
    }
    expect(
      restoreErrorMessage(l10n, PlatformException(code: '${PurchasesErrorCode.networkError.index}')),
      l10n.accountCouldNotRestorePurchases,
    );
    expect(restoreErrorMessage(l10n, PlatformException(code: 'restore_failed')), l10n.accountCouldNotRestorePurchases);
    expect(restoreErrorMessage(l10n, StateError('x')), l10n.accountCouldNotRestorePurchases);
  });
}
