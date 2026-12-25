// Device QA entry point: the Pro page, restore and manage. Only the RevenueCat channel is faked, so no store is called
// and nothing can be bought. It uses no API that this change added, so it also runs on the code from before it.
import 'package:Prism/core/analytics/analytics_runtime.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/purchases/manage_subscription.dart';
import 'package:Prism/core/purchases/purchases_service.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/creator_walls/domain/creator_walls_flag.dart';
import 'package:Prism/features/premium/views/pages/premium_page.dart';
import 'package:Prism/features/public_profile/views/widgets/gift_pass_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../support/fake_app_analytics.dart';

final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();
const MethodCodec _codec = StandardMethodCodec();

/// The store answer: null is an account with no Pro.
String? _store;
bool _restoreRefused = false;

Map<String, Object?> _customer() {
  final Map<String, Object?> entitlements = <String, Object?>{
    if (_store != null)
      'prism_v3_pro_access': <String, Object?>{
        'identifier': 'prism_v3_pro_access',
        'isActive': true,
        'willRenew': true,
        'latestPurchaseDate': '2026-12-01T00:00:00Z',
        'originalPurchaseDate': '2026-12-01T00:00:00Z',
        'productIdentifier': 'prism_v3_pro_annual',
        'isSandbox': true,
        'store': _store,
        'periodType': 'NORMAL',
        'expirationDate': '2027-12-01T00:00:00Z',
      },
  };
  return <String, Object?>{
    'entitlements': <String, Object?>{'all': entitlements, 'active': entitlements},
    'allPurchaseDates': <String, Object?>{},
    'activeSubscriptions': <String>[],
    'allPurchasedProductIdentifiers': <String>[],
    'nonSubscriptionTransactions': <Object?>[],
    'firstSeen': '',
    'originalAppUserId': 'qa',
    'allExpirationDates': <String, Object?>{},
    'requestDate': '',
  };
}

Map<String, Object?> _package(String id, String type, String product, double price) => <String, Object?>{
  'identifier': id,
  'packageType': type,
  'product': <String, Object?>{
    'identifier': product,
    'description': '',
    'title': '',
    'price': price,
    'priceString': '\$$price',
    'currencyCode': 'USD',
  },
  'presentedOfferingContext': <String, Object?>{'offeringIdentifier': 'v3_default'},
};

Object? _answer(MethodCall call) {
  switch (call.method) {
    case 'restorePurchases' when _restoreRefused:
      throw PlatformException(code: '7', message: 'The receipt is in use by another subscriber.');
    case 'restorePurchases' || 'getCustomerInfo':
      return _customer();
    case 'logIn':
      return <String, Object?>{'customerInfo': _customer(), 'created': false};
    case 'getCurrentOfferingForPlacement':
      final Map<String, Object?> annual = _package(r'$rc_annual', 'ANNUAL', 'prism_v3_pro_annual', 39.99);
      final Map<String, Object?> monthly = _package(r'$rc_monthly', 'MONTHLY', 'prism_v3_pro_monthly', 4.99);
      return <String, Object?>{
        'identifier': 'v3_default',
        'serverDescription': '',
        'metadata': <String, Object?>{},
        'availablePackages': <Object?>[annual, monthly],
        'annual': annual,
        'monthly': monthly,
      };
    default:
      return null;
  }
}

class _FakeStoreMessenger implements BinaryMessenger {
  _FakeStoreMessenger(this._real);

  final BinaryMessenger _real;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    if (channel != 'purchases_flutter' || message == null) return _real.send(channel, message);
    try {
      return _codec.encodeSuccessEnvelope(_answer(_codec.decodeMethodCall(message)));
    } on PlatformException catch (error) {
      return _codec.encodeErrorEnvelope(code: error.code, message: error.message);
    }
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) => _real.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data, PlatformMessageResponseCallback? callback) =>
      // ignore: deprecated_member_use
      _real.handlePlatformMessage(channel, data, callback);
}

class _QaBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() => _FakeStoreMessenger(super.createBinaryMessenger());
}

Future<void> _setUp({String? store, bool loggedIn = true, bool refused = false, bool android = false}) async {
  debugDefaultTargetPlatformOverride = android ? TargetPlatform.android : null;
  _store = store;
  _restoreRefused = refused;
  // The empty id keeps the fake account away from Firebase.
  app_state.prismUser = app_constants.createGuestPrismUser()
    ..id = ''
    ..name = 'Mira'
    ..premium = false
    ..subscriptionTier = 'free'
    ..loggedIn = loggedIn;
  await PurchasesService.instance.checkAndPersistPremium();
}

void main() {
  _QaBinding();
  AnalyticsRuntime.instance = FakeAppAnalytics();
  CreatorWallsFlag.debugEnabled = true;
  CoinsService.instance.balanceNotifier.value = 900;
  toasts.overlayResolver = () => _navigator.currentState?.overlay;
  runApp(
    MaterialApp(
      navigatorKey: _navigator,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: kLightTheme,
      darkTheme: kDarkTheme,
      home: const _Menu(),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu();

  Future<void> _page(Future<void> setUp) async {
    await setUp;
    await _navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const PremiumPage()));
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, VoidCallback> states = <String, VoidCallback>{
      'QA pro': () => _page(_setUp(store: 'APP_STORE')),
      'QA pro from Android': () => _page(_setUp(store: 'PLAY_STORE')),
      'QA manage from Android': () async {
        await _setUp(store: 'PLAY_STORE');
        if (context.mounted) await openManageSubscription(context.l10n, source: 'qa');
      },
      'QA guest': () => _page(_setUp(loggedIn: false)),
      'QA free': () => _page(_setUp()),
      'QA free refused': () => _page(_setUp(refused: true)),
      'QA free Android': () => _page(_setUp(android: true)),
      'QA gift': () => showPrismSheet<void>(
        context,
        builder: (_) => const GiftPassSheet(recipientUid: 'qa-ana', recipientName: 'Ana'),
      ),
    };
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final MapEntry<String, VoidCallback> state in states.entries)
              TextButton(onPressed: state.value, child: Text(state.key)),
          ],
        ),
      ),
    );
  }
}
