import 'dart:convert';

import 'package:Prism/core/state/app_state.dart' as app_state;

/// The account that uses the app now. Empty for a guest.
String currentHistoryOwner() => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

/// A history list as the phone stores it, with the account it belongs to. Sign-out clears these lists, but the phone can
/// fail to store that. The owner then still keeps the list from the next person.
class OwnedHistory<T> {
  const OwnedHistory(this.owner, this.items);

  /// Null for a list from a version that stored no owner, empty for a guest's list.
  final String? owner;
  final List<T> items;

  /// A guest's list goes along to the account they sign in to.
  bool visibleTo(String account) => owner == null || owner!.isEmpty || owner == account;

  List<T> itemsFor(String account) => visibleTo(account) ? items : <T>[];

  String encode(Object? Function(T item) toJson) =>
      jsonEncode(<String, Object?>{'owner': owner, 'items': items.map(toJson).toList(growable: false)});

  static OwnedHistory<T> decode<T extends Object>(String raw, T? Function(Object? json) parse) {
    final Object? decoded = raw.isEmpty ? null : jsonDecode(raw);
    final (Object? owner, Object? items) = decoded is Map ? (decoded['owner'], decoded['items']) : (null, decoded);
    return OwnedHistory<T>(
      owner is String ? owner : null,
      items is List ? items.map(parse).nonNulls.toList(growable: false) : <T>[],
    );
  }
}
