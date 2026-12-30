import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/wallpaper_upload/data/upload_limits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'maker-1'
      ..loggedIn = true;
  });

  tearDown(() {
    UploadLimits.callForTesting = null;
    UploadLimits.clockForTesting = null;
    app_state.prismUser = app_constants.createGuestPrismUser();
  });

  test('caches limits for 10 minutes per account and expires after TTL or UTC week rollover', () async {
    DateTime now = DateTime.utc(2026, 12, 27, 23, 55); // Sunday 23:55 UTC
    int calls = 0;
    UploadLimits.clockForTesting = () => now;
    UploadLimits.callForTesting = (Map<String, Object?> input) async {
      calls++;
      return <String, Object?>{'weeklyUsed': calls, 'canSell': input['seller'] == true ? true : null};
    };

    final UploadLimits? first = await UploadLimits.load();
    now = now.add(const Duration(minutes: 4)); // Sunday 23:59 UTC (within TTL & same week)
    final UploadLimits? cached = await UploadLimits.load();

    expect(calls, 1);
    expect(first?.weeklyUsed, 1);
    expect(cached?.weeklyUsed, 1);

    // Crosses Monday 00:00 UTC week boundary even though within 10-minute TTL -> must refetch.
    now = DateTime.utc(2026, 12, 28, 0, 1);
    final UploadLimits? newWeek = await UploadLimits.load();
    expect(calls, 2);
    expect(newWeek?.weeklyUsed, 2);

    // After 10-minute TTL -> must refetch.
    now = now.add(UploadLimits.cacheTtl + const Duration(seconds: 1));
    final UploadLimits? expired = await UploadLimits.load();
    expect(calls, 3);
    expect(expired?.weeklyUsed, 3);

    // Switching accounts misses the cache.
    app_state.prismUser.id = 'maker-2';
    final UploadLimits? otherUser = await UploadLimits.load();
    expect(calls, 4);
    expect(otherUser?.uid, 'maker-2');
  });

  test('coalesces concurrent in-flight calls and does not cache failures', () async {
    int calls = 0;
    final Completer<Object?> pending = Completer<Object?>();
    UploadLimits.callForTesting = (_) {
      calls++;
      if (calls == 1) return pending.future;
      if (calls == 2) return Future<Object?>.error(StateError('offline'));
      return Future<Object?>.value(<String, Object?>{'weeklyUsed': 2});
    };

    final Future<UploadLimits?> a = UploadLimits.load();
    final Future<UploadLimits?> b = UploadLimits.load();
    pending.complete(<String, Object?>{'weeklyUsed': 1});
    final List<UploadLimits?> results = await Future.wait(<Future<UploadLimits?>>[a, b]);

    expect(calls, 1);
    expect(results[0]?.weeklyUsed, 1);
    expect(results[1]?.weeklyUsed, 1);

    UploadLimits.invalidate(uid: 'maker-1');
    expect(await UploadLimits.load(), isNull);
    final UploadLimits? recovered = await UploadLimits.load();
    expect(calls, 3);
    expect(recovered?.weeklyUsed, 2);
  });

  test('seller cache entry satisfies plain weekly-limit read and invalidate clears user entries', () async {
    int calls = 0;
    UploadLimits.callForTesting = (Map<String, Object?> input) async {
      calls++;
      return <String, Object?>{'weeklyUsed': calls, if (input['seller'] == true) 'canSell': true};
    };

    final UploadLimits? sellerLimits = await UploadLimits.load(seller: true);
    expect(sellerLimits?.canSell, isTrue);
    expect(calls, 1);

    // Plain load reuses the richer seller entry without another round trip.
    final UploadLimits? plainLimits = await UploadLimits.load();
    expect(plainLimits?.weeklyUsed, 1);
    expect(calls, 1);

    // Invalidate forces a fresh fetch.
    UploadLimits.invalidate(uid: 'maker-1');
    final UploadLimits? refreshed = await UploadLimits.load();
    expect(refreshed?.weeklyUsed, 2);
    expect(calls, 2);
  });

  for (final String? uid in <String?>['maker-1', null]) {
    test('a read from before invalidate(uid: $uid) is not shared or cached after it', () async {
      final List<Completer<Object?>> replies = <Completer<Object?>>[];
      UploadLimits.callForTesting = (_) {
        replies.add(Completer<Object?>());
        return replies.last.future;
      };

      final Future<UploadLimits?> before = UploadLimits.load();
      UploadLimits.invalidate(uid: uid);
      final Future<UploadLimits?> after = UploadLimits.load();
      expect(replies, hasLength(2));

      replies[1].complete(<String, Object?>{'weeklyUsed': 2});
      expect((await after)?.weeklyUsed, 2);
      replies[0].complete(<String, Object?>{'weeklyUsed': 1});
      await before;
      expect((await UploadLimits.load())?.weeklyUsed, 2);
      expect(replies, hasLength(2));
    });
  }
}
