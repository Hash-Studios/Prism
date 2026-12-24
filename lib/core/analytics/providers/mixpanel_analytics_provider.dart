import 'package:Prism/core/analytics/providers/analytics_provider.dart';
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
  }) : _hasIdentifiedUser = hasIdentifiedUser,
       _identifiedUserId = identifiedUserId,
       _lastUserProperties = Map<String, String>.from(initialUserProperties ?? const <String, String>{}),
       _onceUserProperties = Map<String, String>.from(initialOnceUserProperties ?? const <String, String>{});

  static const int flushBatchSize = 50;

  /// Super properties that are immutable acquisition traits and must never be overwritten via `People.set` on identify.
  static const Set<String> _onceOnlyPropertyNames = <String>{'install_cohort_week', 'install_source'};

  final MixpanelClient _client;
  final Map<String, String> _lastUserProperties;
  final Map<String, String> _onceUserProperties;
  final Set<String> _unsetUserProperties = <String>{};
  bool _hasIdentifiedUser;
  String? _identifiedUserId;

  static Future<MixpanelAnalyticsProvider> create({required String token, bool trackAutomaticEvents = false}) async {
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
        }
      }
    }
    final String? distinctId = hasIdentifiedUser ? (await mixpanel.getDistinctId()).trim() : null;
    final String? identifiedUserId = (distinctId != null && distinctId.isNotEmpty) ? distinctId : null;
    return MixpanelAnalyticsProvider._(
      MixpanelFlutterClient(mixpanel),
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: identifiedUserId,
      initialUserProperties: initialUserProperties,
      initialOnceUserProperties: initialOnceUserProperties,
    );
  }

  @visibleForTesting
  factory MixpanelAnalyticsProvider.forClient(
    MixpanelClient client, {
    bool hasIdentifiedUser = false,
    String? identifiedUserId,
    Map<String, String>? initialUserProperties,
    Map<String, String>? initialOnceUserProperties,
  }) {
    return MixpanelAnalyticsProvider._(
      client,
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: identifiedUserId,
      initialUserProperties: initialUserProperties,
      initialOnceUserProperties: initialOnceUserProperties,
    );
  }

  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) async {
    await _client.track(name, properties: parameters.isEmpty ? null : parameters);
  }

  @override
  Future<void> setUserId(String? userId) async {
    final String trimmed = userId?.trim() ?? '';
    if (trimmed.isEmpty) {
      if (_hasIdentifiedUser) {
        await _client.reset();
        _lastUserProperties.clear();
        _onceUserProperties.clear();
        _unsetUserProperties.clear();
      }
      _hasIdentifiedUser = false;
      _identifiedUserId = null;
      return;
    }
    final bool accountSwitched = _hasIdentifiedUser && _identifiedUserId != null && _identifiedUserId != trimmed;
    final bool newlyIdentified = !_hasIdentifiedUser;
    if (accountSwitched) {
      await _client.reset();
      _lastUserProperties.clear();
      _onceUserProperties.clear();
      _unsetUserProperties.clear();
    }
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
    }
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    final String propertyName = name.trim();
    if (propertyName.isEmpty) {
      return;
    }
    final String? propertyValue = value?.trim();
    if (propertyValue == null || propertyValue.isEmpty) {
      final bool hadCachedValue = _lastUserProperties.containsKey(propertyName);
      if (!hadCachedValue && _unsetUserProperties.contains(propertyName)) {
        return;
      }
      await _client.unregisterSuperProperty(name: propertyName);
      if (_hasIdentifiedUser) {
        await _client.unsetUserProperty(name: propertyName);
      }
      _lastUserProperties.remove(propertyName);
      _unsetUserProperties.add(propertyName);
      return;
    }
    if (_lastUserProperties[propertyName] == propertyValue) {
      return;
    }
    await _client.registerSuperProperty(name: propertyName, value: propertyValue);
    if (_hasIdentifiedUser) {
      await _client.setUserProperty(name: propertyName, value: propertyValue);
    }
    _unsetUserProperties.remove(propertyName);
    _lastUserProperties[propertyName] = propertyValue;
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
    await _client.registerSuperPropertyOnce(name: propertyName, value: propertyValue);
    if (_hasIdentifiedUser) {
      await _client.setUserPropertyOnce(name: propertyName, value: propertyValue);
    }
    _onceUserProperties[propertyName] = propertyValue;
  }

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object> parameters = const <String, Object>{},
  }) async {
    final Map<String, Object> properties = <String, Object>{
      'screen_name': screenName,
      if (screenClass != null && screenClass.trim().isNotEmpty) 'screen_class': screenClass,
      ...parameters,
    };
    await _client.track('screen_view', properties: properties);
  }

  @override
  Future<void> flush() {
    return _client.flush();
  }
}
