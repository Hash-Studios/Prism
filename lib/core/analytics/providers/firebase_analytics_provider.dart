import 'package:Prism/core/analytics/providers/analytics_provider.dart';
import 'package:firebase_analytics/firebase_analytics.dart';

class FirebaseAnalyticsProvider implements AnalyticsProvider {
  FirebaseAnalyticsProvider({FirebaseAnalytics? analytics}) : _analytics = analytics ?? FirebaseAnalytics.instance;

  static const int _maxEventNameLength = 40;
  static const int _maxEventParameters = 25;
  static const int _maxParamNameLength = 40;
  static const int _maxParamStringLength = 100;
  static const int _maxUserPropertyNameLength = 24;
  static const int _maxUserPropertyValueLength = 36;

  static const List<String> _priorityParameterKeys = <String>[
    'analytics_session_id',
    'analytics_schema_version',
    'screen_name',
    'screen_class',
    'result',
    'source',
    'duration_ms',
  ];

  final FirebaseAnalytics _analytics;
  final Set<String> _setOnceProperties = <String>{};

  /// iOS Info.plist denies ad storage, ad user data and ad personalization by default, so Analytics reads no
  /// advertising identifier. Firebase keeps a granted value across launches, so set it on every final ATT answer.
  static Future<void> setAdConsent({required bool granted}) => FirebaseAnalytics.instance.setConsent(
    adStorageConsentGranted: granted,
    adUserDataConsentGranted: granted,
    adPersonalizationSignalsConsentGranted: granted,
  );

  /// This install's Analytics id, or null when Analytics has none yet. RevenueCat stores it to join its events.
  static Future<String?> appInstanceId() => FirebaseAnalytics.instance.appInstanceId;

  @override
  Future<void> logEvent({required String name, Map<String, Object> parameters = const <String, Object>{}}) {
    final String sanitizedName = _truncate(name.trim(), _maxEventNameLength);
    final Map<String, Object>? sanitizedParams = _sanitizeParameters(parameters, maxEntries: _maxEventParameters);
    return _analytics.logEvent(name: sanitizedName, parameters: sanitizedParams);
  }

  @override
  Future<void> setUserId(String? userId) {
    return _analytics.setUserId(id: userId);
  }

  @override
  Future<void> setUserProperty({required String name, String? value}) {
    final String sanitizedName = _truncate(name.trim(), _maxUserPropertyNameLength);
    if (sanitizedName.isEmpty) {
      return Future<void>.value();
    }
    final String? sanitizedValue = value == null ? null : _truncate(value, _maxUserPropertyValueLength);
    return _analytics.setUserProperty(name: sanitizedName, value: sanitizedValue);
  }

  @override
  Future<void> setUserPropertyOnce({required String name, String? value}) async {
    final String sanitizedName = _truncate(name.trim(), _maxUserPropertyNameLength);
    if (sanitizedName.isEmpty || value == null || value.trim().isEmpty) {
      return;
    }
    if (_setOnceProperties.contains(sanitizedName)) {
      return;
    }
    final String sanitizedValue = _truncate(value, _maxUserPropertyValueLength);
    await _analytics.setUserProperty(name: sanitizedName, value: sanitizedValue);
    _setOnceProperties.add(sanitizedName);
  }

  @override
  Future<void> logScreenView({
    required String screenName,
    String? screenClass,
    Map<String, Object> parameters = const <String, Object>{},
  }) {
    final String sanitizedScreenName = _truncate(screenName, _maxParamStringLength);
    final String? sanitizedScreenClass = screenClass == null ? null : _truncate(screenClass, _maxParamStringLength);
    int reservedSlots = 0;
    if (!parameters.containsKey('screen_name')) {
      reservedSlots += 1;
    }
    if (sanitizedScreenClass != null && !parameters.containsKey('screen_class')) {
      reservedSlots += 1;
    }
    final int maxParams = _maxEventParameters - reservedSlots;
    final Map<String, Object>? sanitizedParams = _sanitizeParameters(parameters, maxEntries: maxParams);
    return _analytics.logScreenView(
      screenName: sanitizedScreenName,
      screenClass: sanitizedScreenClass,
      parameters: sanitizedParams,
    );
  }

  @override
  Future<void> flush() {
    return Future<void>.value();
  }

  Map<String, Object>? _sanitizeParameters(Map<String, Object> parameters, {required int maxEntries}) {
    if (parameters.isEmpty || maxEntries <= 0) {
      return null;
    }
    final Map<String, Object> sanitized = <String, Object>{};
    if (parameters.length <= maxEntries) {
      for (final MapEntry<String, Object> entry in parameters.entries) {
        final String key = _truncate(entry.key.trim(), _maxParamNameLength);
        if (key.isEmpty) continue;
        sanitized[key] = _sanitizeParamValue(entry.value);
      }
      return sanitized.isEmpty ? null : sanitized;
    }

    for (final String priorityKey in _priorityParameterKeys) {
      if (sanitized.length >= maxEntries) break;
      final Object? value = parameters[priorityKey];
      if (value != null) {
        sanitized[priorityKey] = _sanitizeParamValue(value);
      }
    }
    for (final MapEntry<String, Object> entry in parameters.entries) {
      if (sanitized.length >= maxEntries) break;
      final String key = _truncate(entry.key.trim(), _maxParamNameLength);
      if (key.isEmpty || sanitized.containsKey(key)) continue;
      sanitized[key] = _sanitizeParamValue(entry.value);
    }
    return sanitized.isEmpty ? null : sanitized;
  }

  Object _sanitizeParamValue(Object value) {
    if (value is num) {
      return value;
    }
    if (value is bool) {
      return value ? 1 : 0;
    }
    if (value is String) {
      return _truncate(value, _maxParamStringLength);
    }
    return _truncate(value.toString(), _maxParamStringLength);
  }

  String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) {
      return value;
    }
    int end = maxLength;
    if (end > 0 && _isHighSurrogate(value.codeUnitAt(end - 1))) {
      end -= 1;
    }
    return value.substring(0, end);
  }

  bool _isHighSurrogate(int codeUnit) => codeUnit >= 0xD800 && codeUnit <= 0xDBFF;
}
