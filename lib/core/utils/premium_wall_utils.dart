List<String>? _cachedPremiumSource;
List<String> _cachedPremiumSnapshot = const <String>[];
Set<String> _cachedPremiumSet = const <String>{};

Set<String> _premiumCollectionSet(List<String> premiumCollections) {
  if (identical(premiumCollections, _cachedPremiumSource) &&
      premiumCollections.length == _cachedPremiumSnapshot.length &&
      identical(premiumCollections.first, _cachedPremiumSnapshot.first) &&
      identical(premiumCollections.last, _cachedPremiumSnapshot.last)) {
    return _cachedPremiumSet;
  }
  if (premiumCollections.length == _cachedPremiumSnapshot.length) {
    bool same = true;
    for (int i = 0; i < premiumCollections.length; i++) {
      if (!identical(premiumCollections[i], _cachedPremiumSnapshot[i]) &&
          premiumCollections[i] != _cachedPremiumSnapshot[i]) {
        same = false;
        break;
      }
    }
    if (same) {
      _cachedPremiumSource = premiumCollections;
      return _cachedPremiumSet;
    }
  }
  _cachedPremiumSource = premiumCollections;
  _cachedPremiumSnapshot = List<String>.of(premiumCollections, growable: false);
  return _cachedPremiumSet = Set<String>.of(premiumCollections);
}

bool isPremiumWall(List<String> premiumCollections, List<Object?> wallCollections) {
  if (premiumCollections.isEmpty || wallCollections.isEmpty) {
    return false;
  }
  final Set<String> premiumSet = _premiumCollectionSet(premiumCollections);
  for (final Object? element in wallCollections) {
    final String value = (element is String ? element : element.toString()).trim();
    if (premiumSet.contains(value)) {
      return true;
    }
  }
  return false;
}
