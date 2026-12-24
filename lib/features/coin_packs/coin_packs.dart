import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/widgets/prism_sheet/prism_sheet_route.dart';
import 'package:Prism/features/coin_packs/data/coin_pack_gateway.dart';
import 'package:Prism/features/coin_packs/domain/coin_packs_flag.dart';
import 'package:Prism/features/coin_packs/views/coin_packs_sheet.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/widgets.dart';

export 'data/coin_pack_gateway.dart';
export 'domain/coin_pack.dart';
export 'domain/coin_packs_flag.dart';
export 'views/coin_packs_sheet.dart';

/// Makes the gateway each new sheet uses. Local QA swaps in a store stub (lib/core/debug/local_qa_coin_packs.dart).
CoinPackGateway Function() coinPackGatewayFactory = RevenueCatCoinPackGateway.new;

/// Opens the "Get coins" sheet. [source] names the entry point for analytics, for example `download_gate`.
/// [message] is the reason shown above the packs, for example the short-balance text. Does nothing when
/// [CoinPacksFlag.available] is false.
Future<void> showCoinPacksSheet(
  BuildContext context, {
  required String source,
  String? message,
  CoinPackGateway? gateway,
}) async {
  if (!CoinPacksFlag.available) return;
  final CoinPackGateway sheetGateway = gateway ?? coinPackGatewayFactory();
  await showPrismSheet<void>(
    context,
    routeName: 'coin_packs_sheet',
    builder: (_) => CoinPacksSheet(source: source, message: message, gateway: sheetGateway),
  );
}

/// The short-balance answer for places that showed only a toast: the "Get coins" sheet with [message] when coin
/// packs are on, else the old error toast.
Future<void> showCoinShortfall(
  BuildContext context, {
  required String message,
  required String source,
  int? cost,
}) async {
  final int balance = CoinsService.instance.balanceNotifier.value;
  final int? missing = cost == null ? null : math.max(0, cost - balance);
  unawaited(
    analytics.track(
      CoinShortfallShownEvent(
        action: source,
        cost: cost,
        balance: balance,
        missing: missing,
        packsAvailable: CoinPacksFlag.available,
      ),
    ),
  );
  if (!CoinPacksFlag.available) {
    toasts.error(message);
    return;
  }
  await showCoinPacksSheet(context, source: source, message: message);
}
