import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:mixpanel_flutter/mixpanel_flutter.dart';

abstract class MixpanelClient {
  Future<void> track(String eventName, {Map<String, Object>? properties});

  Future<void> identify(String userId);

  Future<void> reset();

  Future<void> setUserProperty({required String name, required Object value});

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
  Future<void> setUserProperty({required String name, required Object value}) async {
    await _mixpanel.registerSuperProperties(<String, Object>{name: value});
    _mixpanel.getPeople().set(name, value);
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
  }) : _hasIdentifiedUser = hasIdentifiedUser,
       _identifiedUserId = identifiedUserId,
       _lastUserProperties = Map<String, String>.from(initialUserProperties ?? const <String, String>{});

  static const int flushBatchSize = 50;

  final MixpanelClient _client;
  final Map<String, String> _lastUserProperties;
  bool _hasIdentifiedUser;
  String? _identifiedUserId;

  static Future<MixpanelAnalyticsProvider> create({required String token, bool trackAutomaticEvents = false}) async {
    final Mixpanel mixpanel = await Mixpanel.init(token, trackAutomaticEvents: trackAutomaticEvents);
    // Mixpanel Flutter SDK caps flush batch size at 50 events per request (Android defaults to 40).
    mixpanel.setFlushBatchSize(flushBatchSize);
    final Map<Object?, Object?>? properties = await mixpanel.getSuperProperties();
    final bool hasIdentifiedUser = properties?['logged_in']?.toString() == '1';
    final Map<String, String> initialUserProperties = <String, String>{};
    if (properties != null) {
      for (final MapEntry<Object?, Object?> entry in properties.entries) {
        final Object? key = entry.key;
        final Object? value = entry.value;
        if (key is String && value != null) {
          final String trimmedKey = key.trim();
          final String trimmedValue = value.toString().trim();
          if (trimmedKey.isNotEmpty && trimmedValue.isNotEmpty) {
            initialUserProperties[trimmedKey] = trimmedValue;
          }
        }
      }
    }
    return MixpanelAnalyticsProvider._(
      MixpanelFlutterClient(mixpanel),
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: hasIdentifiedUser ? await mixpanel.getDistinctId() : null,
      initialUserProperties: initialUserProperties,
    );
  }

  @visibleForTesting
  factory MixpanelAnalyticsProvider.forClient(
    MixpanelClient client, {
    bool hasIdentifiedUser = false,
    String? identifiedUserId,
    Map<String, String>? initialUserProperties,
  }) {
    return MixpanelAnalyticsProvider._(
      client,
      hasIdentifiedUser: hasIdentifiedUser,
      identifiedUserId: identifiedUserId,
      initialUserProperties: initialUserProperties,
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
    }
    await _client.identify(trimmed);
    if (newlyIdentified) {
      _lastUserProperties.clear();
    }
    _hasIdentifiedUser = true;
    _identifiedUserId = trimmed;
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) async {
    final String propertyName = name.trim();
    if (propertyName.isEmpty) {
      return;
    }
    final String? propertyValue = value?.trim();
    if (propertyValue == null || propertyValue.isEmpty) {
      return;
    }
    if (_lastUserProperties[propertyName] == propertyValue) {
      return;
    }
    await _client.setUserProperty(name: propertyName, value: propertyValue);
    _lastUserProperties[propertyName] = propertyValue;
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
