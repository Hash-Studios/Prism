import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/constants/app_constants.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/features/session/data/repositories/session_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/in_memory_local_store.dart';

class _SessionStore extends SessionLocalDataSource {
  _SessionStore() : super(InMemoryLocalStore());

  bool failRead = false;
  bool failWrite = false;
  final List<Completer<void>> writeGates = <Completer<void>>[];
  final List<String> writtenIds = <String>[];
  int _inFlightWrites = 0;
  int maxConcurrentWrites = 0;

  @override
  PrismUsersV2 readCurrentUser() {
    if (failRead) throw StateError('disk read failed');
    return super.readCurrentUser();
  }

  @override
  Future<void> writeCurrentUser(PrismUsersV2 user) async {
    _inFlightWrites++;
    if (_inFlightWrites > maxConcurrentWrites) maxConcurrentWrites = _inFlightWrites;
    try {
      if (writeGates.isNotEmpty) await writeGates.removeAt(0).future;
      if (failWrite) throw StateError('disk write failed');
      writtenIds.add(user.id);
      await super.writeCurrentUser(user);
    } finally {
      _inFlightWrites--;
    }
  }
}

void main() {
  test('replacement and following edits survive a fresh repository and notify subscribers', () async {
    final local = _SessionStore();
    final repository = SessionRepositoryImpl(local);
    final observed = <String>[];
    final subscription = repository.watchCurrentUser().listen((user) => observed.add(user.id));
    addTearDown(subscription.cancel);
    await pumpEventQueue();
    final user = createGuestPrismUser()
      ..id = 'creator-7'
      ..loggedIn = true
      ..premium = true
      ..subscriptionTier = 'pro';

    final replacement = await repository.replaceCurrentUser(user);
    final update = await repository.updateFollowing(<String>['artist-1', 'artist-2']);
    await pumpEventQueue();

    expect(replacement.data?.userId, 'creator-7');
    expect(replacement.data?.loggedIn, isTrue);
    expect(replacement.data?.premium, isTrue);
    expect(replacement.data?.subscriptionTier, 'pro');
    expect(update.data?.userId, 'creator-7');
    expect(observed.last, 'creator-7');
    expect(observed.length, 3);
    expect(SessionRepositoryImpl(local).currentUser.following, <String>['artist-1', 'artist-2']);
  });

  test('reading a changed stored session refreshes the result without broadcasting another change', () async {
    final local = _SessionStore();
    final initial = createGuestPrismUser()..id = 'before';
    await local.writeCurrentUser(initial);
    final repository = SessionRepositoryImpl(local);
    final observed = <String>[];
    final subscription = repository.watchCurrentUser().listen((user) => observed.add(user.id));
    addTearDown(subscription.cancel);
    await pumpEventQueue();
    await local.writeCurrentUser(createGuestPrismUser()..id = 'after');

    final result = await repository.getSession();
    await pumpEventQueue();

    expect(result.data?.userId, 'after');
    expect(repository.currentUser.id, 'after');
    expect(observed, <String>['before']);
  });

  test('storage failures become actionable cache failures for each operation', () async {
    final local = _SessionStore();
    final repository = SessionRepositoryImpl(local);
    local.failRead = true;
    final read = await repository.getSession();
    expect(read.failure, isA<CacheFailure>());
    expect(read.failure?.message, 'Unable to read session: Bad state: disk read failed');

    local.failWrite = true;
    final replace = await repository.replaceCurrentUser(createGuestPrismUser());
    expect(replace.failure, isA<CacheFailure>());
    expect(replace.failure?.message, 'Unable to replace session: Bad state: disk write failed');
    final update = await repository.updateFollowing(<String>['artist']);
    expect(update.failure, isA<CacheFailure>());
    expect(update.failure?.message, 'Unable to update following: Bad state: disk write failed');
  });

  test(
    'a sign-out that the phone cannot store still reaches every page, and the last account does not return',
    () async {
      final local = _SessionStore();
      await local.writeCurrentUser(
        createGuestPrismUser()
          ..id = 'last-account'
          ..loggedIn = true,
      );
      final repository = SessionRepositoryImpl(local);
      final observed = <bool>[];
      final subscription = repository.watchCurrentUser().listen((user) => observed.add(user.loggedIn));
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      local.failWrite = true;
      await repository.replaceCurrentUser(createGuestPrismUser());
      await pumpEventQueue();
      final session = await repository.getSession();

      expect(observed, <bool>[true, false]);
      expect(session.data?.loggedIn, isFalse);
      expect(repository.currentUser.id, isEmpty);

      local.failWrite = false;
      await repository.replaceCurrentUser(createGuestPrismUser());
      await local.writeCurrentUser(createGuestPrismUser()..id = 'changed-on-disk');
      expect((await repository.getSession()).data?.userId, 'changed-on-disk');
    },
  );

  test(
    'parallel replaceCurrentUser calls serialize disk writes, emit once, and cannot resurrect the old user',
    () async {
      final local = _SessionStore();
      final repository = SessionRepositoryImpl(local);
      final observed = <String>[];
      final subscription = repository.watchCurrentUser().listen((user) => observed.add(user.id));
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      final firstGate = Completer<void>();
      final secondGate = Completer<void>();
      local.writeGates.addAll(<Completer<void>>[firstGate, secondGate]);

      final first = repository.replaceCurrentUser(
        createGuestPrismUser()
          ..id = 'account-a'
          ..loggedIn = true,
      );
      final second = repository.replaceCurrentUser(createGuestPrismUser());
      await pumpEventQueue();

      // Completing the second gate first would let the older write overwrite disk if writes were not serialized.
      secondGate.complete();
      await pumpEventQueue();
      firstGate.complete();
      await Future.wait(<Future<Object?>>[first, second]);
      await pumpEventQueue();

      expect(local.maxConcurrentWrites, 1);
      expect(local.writtenIds, <String>['account-a', '']);
      expect((await repository.getSession()).data?.loggedIn, isFalse);
      expect(repository.currentUser.id, isEmpty);
      expect(observed, <String>['', '']);
    },
  );

  test('parallel replaceCurrentUser and updateFollowing keep the latest following and emit once', () async {
    final local = _SessionStore();
    final repository = SessionRepositoryImpl(local);
    final observedFollowing = <List<String>>[];
    final subscription = repository.watchCurrentUser().listen(
      (user) => observedFollowing.add(List<String>.of(user.following)),
    );
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    final firstGate = Completer<void>();
    local.writeGates.add(firstGate);

    final replace = repository.replaceCurrentUser(
      createGuestPrismUser()
        ..id = 'creator-9'
        ..loggedIn = true,
    );
    final follow = repository.updateFollowing(<String>['artist-1']);
    await pumpEventQueue();

    firstGate.complete();
    await Future.wait(<Future<Object?>>[replace, follow]);
    await pumpEventQueue();

    expect(local.maxConcurrentWrites, 1);
    expect(observedFollowing, <List<String>>[
      <String>[],
      <String>['artist-1'],
    ]);
    expect(SessionRepositoryImpl(local).currentUser.following, <String>['artist-1']);
  });
}
