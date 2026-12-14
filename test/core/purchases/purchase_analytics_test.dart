import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/purchases/purchase_analytics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  const package = Package(
    'annual',
    PackageType.annual,
    StoreProduct('pro_annual', '', '', 499, '₹499', 'INR'),
    PresentedOfferingContext('main', null, null),
  );

  List<AnalyticsEvent> purchase(
    String id,
    List<String> recorded, {
    String productId = 'pro_annual',
    bool freeTrial = false,
  }) => verifiedPurchaseEvents(
    transaction: StoreTransaction(id, productId, ''),
    selectedPackage: package,
    recordedTransactions: recorded,
    source: 'settings',
    placement: 'upsell',
    subscriptionTier: 'pro',
    freeTrial: freeTrial,
  );

  test('selected package is catalog context and never actual revenue', () {
    final events = purchase('tx1', <String>[]);
    final receipt = events.whereType<PurchaseVerifiedEvent>().single;
    expect(receipt.productId, 'pro_annual');
    expect(receipt.transactionId, 'tx1');
    expect(receipt.amount, isNull);
    final conversion = events.whereType<SubscriptionConversionEvent>().single;
    expect(conversion.price, 499);
    expect(conversion.currency, 'INR');
    expect(conversion.priceType, 'catalog');
    expect(events.whereType<RevenueRecordedEvent>(), isEmpty);
  });

  test('duplicate and missing receipts cannot count twice; history stays bounded', () {
    final recorded = <String>[];
    expect(purchase('', recorded), isEmpty);
    expect(purchase('tx1', recorded), hasLength(2));
    expect(purchase('tx1', recorded), isEmpty);
    for (int i = 2; i < 110; i++) {
      purchase('tx$i', recorded);
    }
    expect(recorded, hasLength(100));
  });

  test('unmatched product cannot borrow selected package price', () {
    final events = purchase('tx2', <String>[], productId: 'other_product');
    expect(events.whereType<PurchaseVerifiedEvent>(), hasLength(1));
    expect(events.whereType<SubscriptionConversionEvent>(), isEmpty);
  });

  test('a trial start has price 0 and says no money was charged', () {
    final conversion = purchase('tx3', <String>[], freeTrial: true).whereType<SubscriptionConversionEvent>().single;
    expect(conversion.freeTrial, isTrue);
    expect(conversion.price, 0);
    expect(conversion.currency, 'INR');
    expect(conversion.toWireParameters()['free_trial'], 1);
    final paid = purchase('tx4', <String>[]).whereType<SubscriptionConversionEvent>().single;
    expect(paid.freeTrial, isFalse);
    expect(paid.price, 499);
  });

  test('only a trial entitlement for the bought product counts as a free trial', () {
    EntitlementInfo entitlement(String productId, PeriodType periodType) =>
        EntitlementInfo('prism_v3_pro_access', true, true, '', '', productId, false, periodType: periodType);
    CustomerInfo info(EntitlementInfo e) => CustomerInfo(
      EntitlementInfos(<String, EntitlementInfo>{e.identifier: e}, <String, EntitlementInfo>{e.identifier: e}),
      const <String, String?>{},
      const <String>[],
      const <String>[],
      const <StoreTransaction>[],
      '',
      'u1',
      const <String, String?>{},
      '',
    );

    expect(startsFreeTrial(info(entitlement('pro_annual', PeriodType.trial)), 'pro_annual'), isTrue);
    expect(startsFreeTrial(info(entitlement('pro_annual', PeriodType.normal)), 'pro_annual'), isFalse);
    expect(startsFreeTrial(info(entitlement('pro_monthly', PeriodType.trial)), 'pro_annual'), isFalse);
  });

  test('restore grants receipt context with no revenue or new conversion', () {
    final events = restoredPurchaseEvents(<String>['pro_annual', 'pro_annual']);
    expect(events, hasLength(1));
    final event = events.single as PurchaseVerifiedEvent;
    expect(event.restored, isTrue);
    expect(event.amount, isNull);
    expect(event.transactionId, isNull);
  });
}
