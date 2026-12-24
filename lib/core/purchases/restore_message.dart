import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// True when the store has the purchase but RevenueCat keeps it on a different Prism account.
bool isPurchaseOnOtherSignIn(Object error) =>
    error is PlatformException &&
    switch (PurchasesErrorHelper.getErrorCode(error)) {
      PurchasesErrorCode.receiptAlreadyInUseError || PurchasesErrorCode.receiptInUseByOtherSubscriberError => true,
      _ => false,
    };

String restoreErrorMessage(AppLocalizations l10n, Object error) =>
    isPurchaseOnOtherSignIn(error) ? l10n.accountPurchaseOnOtherSignIn : l10n.accountCouldNotRestorePurchases;
