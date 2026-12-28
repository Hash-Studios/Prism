import 'package:firebase_remote_config/firebase_remote_config.dart';

/// Reads that give [fallback] while Remote Config does not know the key.
///
/// On a slow first start, the splash stops waiting before the defaults of `prepareRemoteConfig` are in place. The plugin
/// then answers `false`, `0` or an empty text for every key, which reads as "switched off".
extension RemoteConfigOrDefault on FirebaseRemoteConfig? {
  FirebaseRemoteConfig? _having(String key) => this?.getValue(key).source == ValueSource.valueStatic ? null : this;

  bool boolOr(String key, bool fallback) => _having(key)?.getBool(key) ?? fallback;
  int intOr(String key, int fallback) => _having(key)?.getInt(key) ?? fallback;
  String stringOr(String key, String fallback) => _having(key)?.getString(key) ?? fallback;
}
