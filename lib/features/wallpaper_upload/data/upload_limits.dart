import 'package:Prism/core/constants/app_functions.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/logger/logger.dart';
import 'package:flutter/foundation.dart';

/// How often one rejected wall may be sent again. Mirrors submitWallResubmission in functions/src/wallResubmissions.ts.
const int maxResubmissions = 3;

/// The upload limits as the server counts them. The server still checks each one when the upload is sent.
class UploadLimits {
  const UploadLimits({this.weeklyUsed = 0, this.resubmissionsUsed, this.canSell});

  final int weeklyUsed;

  /// Null when it was not asked for, or the wall is not this account's.
  final int? resubmissionsUsed;

  /// Null when it was not asked for.
  final bool? canSell;

  @visibleForTesting
  static Future<Object?> Function(Map<String, Object?> input)? callForTesting;

  /// Null when the limits are unknown: signed out, offline, or a server without this callable. Callers then show the
  /// written rule and let the server decide, as before.
  static Future<UploadLimits?> load({String? rejectedDocId, bool seller = false}) async {
    final String uid = app_state.prismUser.id;
    if (!app_state.prismUser.loggedIn || uid.isEmpty) return null;
    final Map<String, Object?> input = <String, Object?>{
      if (rejectedDocId != null) 'rejectedDocId': rejectedDocId,
      if (seller) 'seller': true,
    };
    try {
      final Object? reply =
          await (callForTesting?.call(input) ??
                  appFunctions.httpsCallable('getUploadLimits').call<Object?>(input).then((result) => result.data))
              .timeout(const Duration(seconds: 10));
      if (reply is! Map || app_state.prismUser.id != uid) return null;
      final Object? weekly = reply['weeklyUsed'];
      final Object? resubmissions = reply['resubmissionsUsed'];
      final Object? canSell = reply['canSell'];
      return UploadLimits(
        weeklyUsed: weekly is num ? weekly.toInt() : 0,
        resubmissionsUsed: resubmissions is num ? resubmissions.toInt() : null,
        canSell: canSell is bool ? canSell : null,
      );
    } catch (error) {
      logger.w('Upload limits are unavailable: $error', tag: 'Upload');
      return null;
    }
  }
}
