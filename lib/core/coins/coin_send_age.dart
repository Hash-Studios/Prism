import 'package:Prism/core/auth/authenticated_user.dart';
import 'package:firebase_auth/firebase_auth.dart';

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
