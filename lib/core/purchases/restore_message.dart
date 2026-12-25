import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// True when the store has the purchase but RevenueCat keeps it on a different Prism account.
bool isPurchaseOnOtherSignIn(Object error) {
  if (error is! PlatformException) return false;
  // PurchasesErrorHelper throws on a code that is not a number.
  final int? code = int.tryParse(error.code);
  return code == PurchasesErrorCode.receiptAlreadyInUseError.index ||
      code == PurchasesErrorCode.receiptInUseByOtherSubscriberError.index;
}

String restoreErrorMessage(AppLocalizations l10n, Object error) =>
    isPurchaseOnOtherSignIn(error) ? l10n.accountPurchaseOnOtherSignIn : l10n.accountCouldNotRestorePurchases;
