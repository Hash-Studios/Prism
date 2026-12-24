import 'dart:async';

import 'package:Prism/core/auth/authenticated_user.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

/// Same as `SENDER_MIN_AGE_MS` in functions/src/gifts.ts and functions/src/tips.ts.
const Duration coinSendMinAccountAge = Duration(days: 7);

/// When the signed-in account may first send gifts and tips. Null when it already may, or when the account age is
/// unknown: the server decides then. A device clock from before the account existed counts as unknown.
DateTime? coinSendOpensAt() {
  if (authenticatedUserId == null) return null;
  final DateTime? created = FirebaseAuth.instance.currentUser?.metadata.creationTime;
  final DateTime now = DateTime.now();
  if (created == null || now.isBefore(created)) return null;
  final DateTime opensAt = created.add(coinSendMinAccountAge);
  return now.isBefore(opensAt) ? opensAt.toLocal() : null;
}

/// For a sheet that shows [coinSendOpensAt]: it builds again when that time comes, so the button turns on.
mixin CoinSendAgeWatcher<T extends StatefulWidget> on State<T> {
  Timer? _timer;

  /// Call this in [build].
  DateTime? watchCoinSendOpensAt() {
    _timer?.cancel();
    final DateTime? opensAt = coinSendOpensAt();
    if (opensAt == null) return null;
    final Duration left = opensAt.difference(DateTime.now());
    // At most a minute at a time, because a timer can stop while the phone sleeps.
    const Duration step = Duration(minutes: 1);
    _timer = Timer(left < step ? left : step, () => setState(() {}));
    return opensAt;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
