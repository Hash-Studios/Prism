import 'package:Prism/core/purchases/active_plan.dart';
import 'package:Prism/core/purchases/purchase_constants.dart';
import 'package:Prism/core/purchases/restore_message.dart';
import 'package:Prism/core/purchases/subscription_tier.dart';
import 'package:Prism/l10n/generated/app_localizations_en.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

CustomerInfo _info({
  String product = 'prism_v3_pro_annual',
  Store store = Store.appStore,
  String? expires = '2099-03-04T10:00:00Z',
  Map<String, SubscriptionInfo> subscriptions = const <String, SubscriptionInfo>{},
}) {
  final Map<String, EntitlementInfo> entitlements = <String, EntitlementInfo>{
    PurchaseConstants.entitlementV3ProAccess: EntitlementInfo(
      PurchaseConstants.entitlementV3ProAccess,
      true,
      true,
      '2026-01-01T00:00:00Z',
      '2026-01-01T00:00:00Z',
      product,
      false,
      store: store,
      expirationDate: expires,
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
