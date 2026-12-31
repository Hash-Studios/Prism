import 'dart:async';
import 'dart:convert';

import 'package:Prism/core/analytics/events/analytics_user_properties.dart';
import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:flutter/foundation.dart';
import 'package:mixpanel_flutter/mixpanel_flutter.dart';

abstract class MixpanelClient {
  Future<void> track(String eventName, {Map<String, Object>? properties});

  Future<void> identify(String userId);

  Future<void> reset();

  Future<void> registerSuperProperty({required String name, required Object value});

  Future<void> registerSuperPropertyOnce({required String name, required Object value});

  Future<void> unregisterSuperProperty({required String name});

  Future<void> setUserProperty({required String name, required Object value});

  Future<void> setUserPropertyOnce({required String name, required Object value});

  Future<void> unsetUserProperty({required String name});

  Future<void> flush();
}

class MixpanelFlutterClient implements MixpanelClient {
  MixpanelFlutterClient(this._mixpanel);

  final Mixpanel _mixpanel;

  @override
  Future<void> track(String eventName, {Map<String, Object>? properties}) {
    return _mixpanel.track(eventName, properties: properties);
  }

  @override
  Future<void> identify(String userId) {
    return _mixpanel.identify(userId);
  }

  @override
  Future<void> reset() {
    return _mixpanel.reset();
  }

  @override
  Future<void> registerSuperProperty({required String name, required Object value}) {
    return _mixpanel.registerSuperProperties(<String, Object>{name: value});
  }

  @override
  Future<void> registerSuperPropertyOnce({required String name, required Object value}) {
    return _mixpanel.registerSuperPropertiesOnce(<String, Object>{name: value});
  }

  @override
  Future<void> unregisterSuperProperty({required String name}) {
    return _mixpanel.unregisterSuperProperty(name);
  }

  @override
  Future<void> setUserProperty({required String name, required Object value}) async {
    _mixpanel.getPeople().set(name, value);
  }

  @override
  Future<void> setUserPropertyOnce({required String name, required Object value}) async {
    _mixpanel.getPeople().setOnce(name, value);
  }

  @override
  Future<void> unsetUserProperty({required String name}) async {
    _mixpanel.getPeople().unset(name);
  }

  @override
  Future<void> flush() {
    return _mixpanel.flush();
  }
}

class MixpanelAnalyticsProvider implements AnalyticsProvider {
  MixpanelAnalyticsProvider._(
    this._client, {
    bool hasIdentifiedUser = false,
    String? identifiedUserId,
    Map<String, String>? initialUserProperties,
    Map<String, String>? initialOnceUserProperties,
    Set<String>? initialUnsetUserProperties,
    SettingsLocalDataSource? settings,
  }) : _hasIdentifiedUser = hasIdentifiedUser,
       _identifiedUserId = identifiedUserId,
       _settings = settings,
       _lastUserProperties = <String, String>{},
       _onceUserProperties = <String, String>{},
       _unsetUserProperties = <String>{} {
    final _PersistedPeopleCache? cached = _readPersistedCache(settings, ownerId: _cacheOwnerId);
    if (cached != null) {
      _lastUserProperties.addAll(cached.properties);
      _onceUserProperties.addAll(cached.onceProperties);
      _unsetUserProperties.addAll(cached.unsetProperties);
    }
    if (initialUserProperties != null) {
      _lastUserProperties.addAll(initialUserProperties);
      _unsetUserProperties.removeAll(initialUserProperties.keys);
    }
    if (initialOnceUserProperties != null) {
      _onceUserProperties.addAll(initialOnceUserProperties);
      _unsetUserProperties.removeAll(initialOnceUserProperties.keys);
    }
    if (initialUnsetUserProperties != null) {
      for (final String key in initialUnsetUserProperties) {
        if (!_lastUserProperties.containsKey(key)) {
          _unsetUserProperties.add(key);
        }
      }
    }
  }

  static const int flushBatchSize = 50;

  /// Persisted local cache of Mixpanel People property values and `$unset` markers so cold starts skip redundant
  /// `/engage` writes without bloating every tracked event with all 25 properties as Super Properties.
  static const String peopleCacheKey = 'analytics.mixpanel.people_cache.v1';

  /// Only compact core identity/tier keys are attached to every Mixpanel event as Super Properties. All 25 user
  /// properties continue to be synced to Mixpanel People and Firebase Analytics.
  static const Set<String> coreSuperPropertyNames = <String>{
    'logged_in',
    'is_premium',
    'subscription_tier',
    'app_version',
  };

  /// All schema-defined user property names, used to prune legacy non-core super properties on upgraded installs
  /// without touching Mixpanel's own internal `$*` / `mp_*` super properties.
  static final Set<String> _knownUserPropertyNames = <String>{
    for (final AnalyticsUserProperty property in AnalyticsUserProperty.values) property.wireName,
  };

  /// Super properties that are immutable acquisition traits and must never be overwritten via `People.set` on identify.
  static const Set<String> _onceOnlyPropertyNames = <String>{'install_cohort_week', 'install_source'};

  final MixpanelClient _client;
  final SettingsLocalDataSource? _settings;
  final Map<String, String> _lastUserProperties;
  final Map<String, String> _onceUserProperties;
  final Set<String> _unsetUserProperties;
  bool _hasIdentifiedUser;
  String? _identifiedUserId;
  bool _dirty = false;

  String get _cacheOwnerId => _hasIdentifiedUser ? (_identifiedUserId ?? '') : '';

  static SettingsLocalDataSource? _defaultSettings() {
    if (!getIt.isRegistered<SettingsLocalDataSource>()) return null;
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    return settings.isOpen ? settings : null;
  }

  static Future<MixpanelAnalyticsProvider> create({
    required String token,
    bool trackAutomaticEvents = false,
    SettingsLocalDataSource? settings,
  }) async {
    final Mixpanel mixpanel = await Mixpanel.init(token, trackAutomaticEvents: trackAutomaticEvents);
    // Mixpanel Flutter SDK caps flush batch size at 50 events per request (Android defaults to 40).
    mixpanel.setFlushBatchSize(flushBatchSize);
    final Map<Object?, Object?>? properties = await mixpanel.getSuperProperties();
    final Object? rawLoggedIn = properties?['logged_in'];
    final bool hasIdentifiedUser = rawLoggedIn == true || rawLoggedIn?.toString().trim() == '1';
    final Map<String, String> initialUserProperties = <String, String>{};
    final Map<String, String> initialOnceUserProperties = <String, String>{};
    if (properties != null) {
      for (final MapEntry<Object?, Object?> entry in properties.entries) {
        final Object? key = entry.key;
        final Object? value = entry.value;
        if (key is String && value != null) {
          final String trimmedKey = key.trim();
          final String trimmedValue = value.toString().trim();
          if (trimmedKey.isNotEmpty && trimmedValue.isNotEmpty) {
            if (_onceOnlyPropertyNames.contains(trimmedKey)) {
              initialOnceUserProperties[trimmedKey] = trimmedValue;
            } else {
              initialUserProperties[trimmedKey] = trimmedValue;
            }
          }
          // Prune legacy non-core user properties registered as super properties by older builds so every event
          // immediately drops those redundant keys from its wire payload.
          if (_knownUserPropertyNames.contains(trimmedKey) && !coreSuperPropertyNames.contains(trimmedKey)) {
            unawaited(mixpanel.unregisterSuperProperty(trimmedKey).catchError((Object _) {}));
          }
        }
      }
    }
    final String? distinctId = hasIdentifiedUser ? (await mixpanel.getDistinctId()).trim() : null;
    final String? identifiedUserId = (distinctId != null && distinctId.isNotEmpty) ? distinctId : null;
    final SettingsLocalDataSource? resolvedSettings = settings ?? _defaultSettings();
    return MixpanelAnalyticsProvider._(
      MixpanelFlutterClient(mixpanel),
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: identifiedUserId,
      initialUserProperties: initialUserProperties,
      initialOnceUserProperties: initialOnceUserProperties,
      settings: resolvedSettings,
    );
  }

  @visibleForTesting
  factory MixpanelAnalyticsProvider.forClient(
    MixpanelClient client, {
    bool hasIdentifiedUser = false,
    String? identifiedUserId,
    Map<String, String>? initialUserProperties,
    Map<String, String>? initialOnceUserProperties,
    Set<String>? initialUnsetUserProperties,
    SettingsLocalDataSource? settings,
  }) {
    return MixpanelAnalyticsProvider._(
      client,
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: identifiedUserId,
      initialUserProperties: initialUserProperties,
      initialOnceUserProperties: initialOnceUserProperties,
      initialUnsetUserProperties: initialUnsetUserProperties,
      settings: settings,
    );
  }

  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) async {
    _dirty = true;
    await _client.track(name, properties: parameters.isEmpty ? null : parameters);
  }

  @override
  Future<void> setUserId(String? userId) async {
    final String trimmed = userId?.trim() ?? '';
    if (trimmed.isEmpty) {
      if (_hasIdentifiedUser) {
        _dirty = true;
        await _client.reset();
        _lastUserProperties.clear();
        _onceUserProperties.clear();
        _unsetUserProperties.clear();
        _clearPersistedCache();
      }
      _hasIdentifiedUser = false;
      _identifiedUserId = null;
      return;
    }
    final bool accountSwitched = _hasIdentifiedUser && _identifiedUserId != null && _identifiedUserId != trimmed;
    final bool newlyIdentified = !_hasIdentifiedUser;
    if (accountSwitched) {
      _dirty = true;
      await _client.reset();
      _lastUserProperties.clear();
      _onceUserProperties.clear();
      _unsetUserProperties.clear();
      _clearPersistedCache();
    }
    _dirty = true;
    await _client.identify(trimmed);
    _hasIdentifiedUser = true;
    _identifiedUserId = trimmed;
    if (newlyIdentified) {
      _unsetUserProperties.clear();
      for (final MapEntry<String, String> entry in _lastUserProperties.entries) {
        if (_onceOnlyPropertyNames.contains(entry.key) || _onceUserProperties.containsKey(entry.key)) {
          continue;
        }
        await _client.setUserProperty(name: entry.key, value: entry.value);
      }
      for (final MapEntry<String, String> entry in _onceUserProperties.entries) {
        await _client.setUserPropertyOnce(name: entry.key, value: entry.value);
      }
      _persistCache();
    }
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    final String propertyName = name.trim();
    if (propertyName.isEmpty) {
      return;
    }
    final bool isCoreSuper = coreSuperPropertyNames.contains(propertyName);
    final String? propertyValue = value?.trim();
    if (propertyValue == null || propertyValue.isEmpty) {
      final bool hadCachedValue = _lastUserProperties.containsKey(propertyName);
      if (!hadCachedValue && _unsetUserProperties.contains(propertyName)) {
        return;
      }
      if (isCoreSuper) {
        _dirty = true;
        await _client.unregisterSuperProperty(name: propertyName);
      }
      if (_hasIdentifiedUser) {
        _dirty = true;
        await _client.unsetUserProperty(name: propertyName);
      }
      _lastUserProperties.remove(propertyName);
      _unsetUserProperties.add(propertyName);
      _persistCache();
      return;
    }
    if (_lastUserProperties[propertyName] == propertyValue) {
      return;
    }
    if (isCoreSuper) {
      _dirty = true;
      await _client.registerSuperProperty(name: propertyName, value: propertyValue);
    }
    if (_hasIdentifiedUser) {
      _dirty = true;
      await _client.setUserProperty(name: propertyName, value: propertyValue);
    }
    _unsetUserProperties.remove(propertyName);
    _lastUserProperties[propertyName] = propertyValue;
    _persistCache();
  }

  @override
  Future<void> setUserPropertyOnce({required String name, String? value}) async {
    final String propertyName = name.trim();
    if (propertyName.isEmpty) {
      return;
    }
    final String? propertyValue = value?.trim();
    if (propertyValue == null || propertyValue.isEmpty) {
      return;
    }
    if (_onceUserProperties.containsKey(propertyName)) {
      return;
    }
    if (coreSuperPropertyNames.contains(propertyName)) {
      _dirty = true;
      await _client.registerSuperPropertyOnce(name: propertyName, value: propertyValue);
    }
    if (_hasIdentifiedUser) {
      _dirty = true;
      await _client.setUserPropertyOnce(name: propertyName, value: propertyValue);
    }
    _onceUserProperties[propertyName] = propertyValue;
    _persistCache();
  }

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object> parameters = const <String, Object>{},
  }) async {
    _dirty = true;
    final Map<String, Object> properties = <String, Object>{
      'screen_name': screenName,
      if (screenClass != null && screenClass.trim().isNotEmpty) 'screen_class': screenClass,
      ...parameters,
    };
    await _client.track('screen_view', properties: properties);
  }

  @override
  Future<void> flush() {
    if (!_dirty) return Future<void>.value();
    _dirty = false;
    return _client.flush();
  }

  void _persistCache() {
    final SettingsLocalDataSource? settings = _settings;
    if (settings == null || !settings.isOpen) return;
    final List<String> sortedUnset = _unsetUserProperties.toList()..sort();
    final String encoded = jsonEncode(<String, Object>{
      'uid': _cacheOwnerId,
      'props': _lastUserProperties,
      'once': _onceUserProperties,
      'unset': sortedUnset,
    });
    unawaited(settings.set(peopleCacheKey, encoded).catchError((Object _) {}));
  }

  void _clearPersistedCache() {
    final SettingsLocalDataSource? settings = _settings;
    if (settings == null || !settings.isOpen) return;
    unawaited(settings.delete(peopleCacheKey).catchError((Object _) {}));
  }

  static _PersistedPeopleCache? _readPersistedCache(SettingsLocalDataSource? settings, {required String ownerId}) {
    if (settings == null || !settings.isOpen) return null;
    try {
      final String raw = settings.get<String>(peopleCacheKey, defaultValue: '');
      if (raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Object? uid = decoded['uid'];
      if (uid is! String || uid != ownerId) return null;
      final Map<String, String> props = <String, String>{};
      final Object? rawProps = decoded['props'];
      if (rawProps is Map) {
        for (final MapEntry<Object?, Object?> entry in rawProps.entries) {
          if (entry.key is String && entry.value is String) {
            props[entry.key! as String] = entry.value! as String;
          }
        }
      }
      final Map<String, String> once = <String, String>{};
      final Object? rawOnce = decoded['once'];
      if (rawOnce is Map) {
        for (final MapEntry<Object?, Object?> entry in rawOnce.entries) {
          if (entry.key is String && entry.value is String) {
            once[entry.key! as String] = entry.value! as String;
          }
        }
      }
      final Set<String> unset = <String>{};
      final Object? rawUnset = decoded['unset'];
      if (rawUnset is List) {
        for (final Object? item in rawUnset) {
          if (item is String && item.isNotEmpty) unset.add(item);
        }
      }
      return _PersistedPeopleCache(properties: props, onceProperties: once, unsetProperties: unset);
    } catch (_) {
      return null;
    }
  }
}

class _PersistedPeopleCache {
  const _PersistedPeopleCache({required this.properties, required this.onceProperties, required this.unsetProperties});

  final Map<String, String> properties;
  final Map<String, String> onceProperties;
  final Set<String> unsetProperties;
}
