import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_error_code.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/firestore/firestore_runtime.dart';

/// True when the name shouts: three or more ASCII letters and no lowercase ASCII letter.
bool isAllCapsUsername(String username) =>
    RegExp('[A-Za-z]').allMatches(username).length >= 3 && !RegExp('[a-z]').hasMatch(username);

/// Canonical usernames are published only by the server's reservation transaction.
class UsernameService {
  UsernameService({Future<Object?> Function(Map<String, Object?> data)? request}) : _request = request ?? _call;

  static UsernameService instance = UsernameService();
  final Future<Object?> Function(Map<String, Object?> data) _request;

  /// [ownsSession] turns false when another account takes over. The result is then not that account's event.
  Future<String> claim(String username, {bool initial = false, bool Function()? ownsSession}) async {
    void track(UsernameClaimResultEvent event) {
      if (ownsSession?.call() ?? true) unawaited(analytics.track(event));
    }

    try {
      final Object? response = await _request(<String, Object?>{'username': username, if (initial) 'initial': true});
      if (response is! Map) throw StateError('Invalid username response.');
      final Object? claimed = response['username'];
      if (claimed is! String || !RegExp(r'^\w{3,30}$').hasMatch(claimed)) {
        throw StateError('Invalid canonical username.');
      }
      track(UsernameClaimResultEvent(result: BinaryResultValue.success, initial: initial));
      return claimed;
    } catch (error) {
      track(
        UsernameClaimResultEvent(
          result: BinaryResultValue.failure,
          initial: initial,
          errorCode: analyticsErrorCode(error),
        ),
      );
      rethrow;
    }
  }

  /// A hint for editing only. The callable rechecks ownership atomically at save time.
  Future<bool> isAvailable(String username, String uid) async {
    final String? owner = await firestoreClient.getById<String>(
      'usernames',
      username.toLowerCase(),
      (data, _) => data['uid'] is String ? data['uid'] as String : '',
      sourceTag: 'profile.edit.usernameReservation',
    );
    return owner == null || owner == uid;
  }

  static Future<Object?> _call(Map<String, Object?> data) async =>
      (await appFunctions.httpsCallable('claimUsername').call<Object?>(data)).data;
}
