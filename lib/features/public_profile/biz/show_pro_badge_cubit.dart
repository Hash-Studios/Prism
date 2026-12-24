import 'dart:async';

import 'package:Prism/core/firestore/firestore_client.dart';
import 'package:Prism/core/firestore/firestore_collections.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

typedef ShowProBadgeState = ({bool loaded, bool shown});

/// The Settings switch for showing the Pro badge on the viewer's profile. A missing field means shown. A failed write
/// goes back and returns false.
class ShowProBadgeCubit extends Cubit<ShowProBadgeState> {
  ShowProBadgeCubit(this._firestore, this._viewerUid) : super((loaded: false, shown: true));

  final FirestoreClient _firestore;
  final String Function() _viewerUid;
  bool _confirmedShown = true;
  int _intent = 0;
  Future<void> _writeTail = Future<void>.value();

  Future<void> load() async {
    bool shown = true;
    try {
      shown =
          await _firestore.getById<bool>(
            FirebaseCollections.usersV2,
            _viewerUid(),
            (data, _) => data['showProBadge'] != false,
            sourceTag: 'pro_badge.setting.read',
          ) ??
          true;
    } catch (_) {}
    if (!isClosed && _intent == 0) {
      _confirmedShown = shown;
      emit((loaded: true, shown: shown));
    }
  }

  Future<bool> setShown(bool shown) {
    final int intent = ++_intent;
    emit((loaded: true, shown: shown));
    final Completer<bool> completer = Completer<bool>();
    final Future<void> previous = _writeTail;
    final Future<void> next = previous.catchError((Object _) {}).then((_) async {
      if (isClosed) {
        completer.complete(false);
        return;
      }
      if (intent != _intent) {
        completer.complete(true);
        return;
      }
      try {
        await _firestore.updateDoc(FirebaseCollections.usersV2, _viewerUid(), <String, dynamic>{
          'showProBadge': shown,
        }, sourceTag: 'pro_badge.setting.write');
        _confirmedShown = shown;
        completer.complete(true);
      } catch (_) {
        if (!isClosed && intent == _intent) {
          emit((loaded: true, shown: _confirmedShown));
        }
        completer.complete(false);
      }
    });
    _writeTail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return completer.future;
  }
}
