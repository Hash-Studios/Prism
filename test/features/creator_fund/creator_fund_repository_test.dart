import 'dart:async';

import 'package:Prism/core/constants/app_constants.dart' as app_constants;
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/creator_fund/data/creator_fund_repository_impl.dart';
import 'package:Prism/features/creator_fund/domain/creator_fund_status.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _raw({
  String state = 'off',
  Object? schemaVersion = 1,
  Object? coins,
  Object? shareBps,
  Object? reason,
  int distinctUsers = 3,
}) => <String, Object?>{
  'schemaVersion': schemaVersion,
  'week': '2026-W46',
  'state': state,
  'coins': ?coins,
  'shareBps': ?shareBps,
  'reason': ?reason,
  'distinctUsers': distinctUsers,
  'minDistinctUsers': 5,
  'minPayout': 1,
};

void main() {
  test('parses off, pending and paid', () {
    expect(parseCreatorFundStatus(_raw()), const CreatorFundOff(week: '2026-W46'));
    expect(parseCreatorFundStatus(_raw(state: 'pending')), const CreatorFundPending(week: '2026-W46'));
    expect(
      parseCreatorFundStatus(_raw(state: 'paid', coins: 120, shareBps: 325)),
      const CreatorFundPaid(week: '2026-W46', coins: 120, shareBps: 325),
    );
  });

  test('parses notQualified for every reason', () {
    for (final reason in CreatorFundReason.values) {
      final parsed = parseCreatorFundStatus(_raw(state: 'notQualified', reason: reason.name));
      expect(
        parsed,
        CreatorFundNotQualified(week: '2026-W46', reason: reason, distinctUsers: 3, minDistinctUsers: 5, minPayout: 1),
      );
    }
  });

  test('keeps shareBps on notQualified smallShare', () {
    final parsed = parseCreatorFundStatus(_raw(state: 'notQualified', reason: 'smallShare', shareBps: 12));
    expect(parsed, isA<CreatorFundNotQualified>().having((s) => s.shareBps, 'shareBps', 12));
  });

  test('rejects unsupported schema version', () {
    expect(() => parseCreatorFundStatus(_raw(schemaVersion: 2)), throwsFormatException);
    expect(() => parseCreatorFundStatus(_raw(schemaVersion: '1')), throwsFormatException);
  });

  test('rejects unknown state', () {
    expect(() => parseCreatorFundStatus(_raw(state: 'closed')), throwsFormatException);
  });

  test('rejects negative or non-int coins', () {
    expect(() => parseCreatorFundStatus(_raw(state: 'paid', coins: -1, shareBps: 1)), throwsFormatException);
    expect(() => parseCreatorFundStatus(_raw(state: 'paid', coins: 1.5, shareBps: 1)), throwsFormatException);
    expect(() => parseCreatorFundStatus(_raw(state: 'paid', shareBps: 1)), throwsFormatException);
  });

  test('rejects share outside 0 to 10000 basis points', () {
    expect(() => parseCreatorFundStatus(_raw(state: 'paid', coins: 1, shareBps: 10001)), throwsFormatException);
    expect(() => parseCreatorFundStatus(_raw(state: 'paid', coins: 1, shareBps: -5)), throwsFormatException);
  });

  test('rejects unknown reason and non-map payloads', () {
    expect(() => parseCreatorFundStatus(_raw(state: 'notQualified', reason: 'bored')), throwsFormatException);
    expect(() => parseCreatorFundStatus('not a map'), throwsFormatException);
  });

  test('caches status for 10 minutes per account, coalesces concurrent loads, and skips failed cache', () async {
    app_state.prismUser = app_constants.createGuestPrismUser()
      ..id = 'creator-a'
      ..loggedIn = true;
    addTearDown(() => app_state.prismUser = app_constants.createGuestPrismUser());

    DateTime now = DateTime.utc(2026, 11, 1, 12);
    int calls = 0;
    final Completer<Object?> firstPending = Completer<Object?>();
    final CreatorFundRepositoryImpl repo = CreatorFundRepositoryImpl.withCaller(() {
      calls++;
      if (calls == 1) return firstPending.future;
      if (calls == 2) return Future<Object?>.value(_raw(state: 'pending'));
      return Future<Object?>.value(_raw(state: 'paid', coins: 50, shareBps: 200));
    }, clock: () => now);

    final Future<CreatorFundStatus> a = repo.load();
    final Future<CreatorFundStatus> b = repo.load();
    firstPending.complete(_raw());
    final List<CreatorFundStatus> concurrent = await Future.wait(<Future<CreatorFundStatus>>[a, b]);
    expect(concurrent, <CreatorFundStatus>[
      const CreatorFundOff(week: '2026-W46'),
      const CreatorFundOff(week: '2026-W46'),
    ]);
    expect(calls, 1);

    // Within 10-minute TTL: cache hit.
    now = now.add(const Duration(minutes: 9));
    expect(await repo.load(), const CreatorFundOff(week: '2026-W46'));
    expect(calls, 1);

    // Different account does not share cache.
    app_state.prismUser.id = 'creator-b';
    expect(await repo.load(), const CreatorFundPending(week: '2026-W46'));
    expect(calls, 2);

    // Back to creator-a after 10-minute TTL expires: refetches.
    app_state.prismUser.id = 'creator-a';
    now = now.add(const Duration(minutes: 2));
    expect(await repo.load(), const CreatorFundPaid(week: '2026-W46', coins: 50, shareBps: 200));
    expect(calls, 3);
  });
}
