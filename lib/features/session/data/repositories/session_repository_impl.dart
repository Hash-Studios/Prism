import 'dart:async';

import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/persistence/data_sources/session_local_data_source.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/session/domain/entities/session_entity.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: SessionRepository)
class SessionRepositoryImpl implements SessionRepository {
  SessionRepositoryImpl(this._sessionLocal) {
    _currentUser = _readStoredUser();
  }

  final SessionLocalDataSource _sessionLocal;
  final StreamController<PrismUsersV2> _currentUserController = StreamController<PrismUsersV2>.broadcast();

  late PrismUsersV2 _currentUser;

  @override
  PrismUsersV2 get currentUser => _currentUser;

  @override
  Stream<PrismUsersV2> watchCurrentUser() async* {
    yield _currentUser;
    yield* _currentUserController.stream;
  }

  PrismUsersV2 _readStoredUser() {
    return _sessionLocal.readCurrentUser();
  }

  int _change = 0;
  int _storedChange = 0;
  Future<void>? _writeTail;

  /// Pages hear about the change also when the phone cannot store it. A sign-out must hide the account's files then too.
  Future<void> _persistAndEmitCurrentUser() {
    final int change = ++_change;
    final PrismUsersV2 user = _currentUser;
    Future<void> run() async {
      try {
        await _sessionLocal.writeCurrentUser(user);
        if (change == _change) _storedChange = change;
      } finally {
        if (change == _change) _emitCurrentUser();
      }
    }

    final Future<void>? previous = _writeTail;
    final Future<void> result = previous == null ? run() : previous.then((_) => run());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {}).whenComplete(() {
      if (identical(_writeTail, tail)) _writeTail = null;
    });
    _writeTail = tail;
    return result;
  }

  void _emitCurrentUser() {
    if (_currentUserController.isClosed) {
      return;
    }
    _currentUserController.add(_currentUser);
  }

  SessionEntity _toEntity() {
    return SessionEntity(
      userId: _currentUser.id,
      loggedIn: _currentUser.loggedIn,
      nameless: _currentUser.nameless,
      premium: _currentUser.premium,
      subscriptionTier: _currentUser.subscriptionTier,
    );
  }

  @override
  Future<Result<SessionEntity>> getSession() async {
    try {
      // Read without emitting: an emit here would make SessionBloc's stream listener re-dispatch started in a loop.
      // While a sign-out is not stored yet, or could not be, the stored user is still the last account.
      if (_storedChange == _change) _currentUser = _readStoredUser();
      return Result.success(_toEntity());
    } catch (error) {
      return Result.error(CacheFailure('Unable to read session: $error'));
    }
  }

  @override
  Future<Result<SessionEntity>> replaceCurrentUser(PrismUsersV2 user) async {
    try {
      _currentUser = user;
      await _persistAndEmitCurrentUser();
      return Result.success(_toEntity());
    } catch (error) {
      return Result.error(CacheFailure('Unable to replace session: $error'));
    }
  }

  @override
  Future<Result<SessionEntity>> updateFollowing(List<String> following) async {
    try {
      _currentUser.following = following;
      await _persistAndEmitCurrentUser();
      return Result.success(_toEntity());
    } catch (error) {
      return Result.error(CacheFailure('Unable to update following: $error'));
    }
  }
}
