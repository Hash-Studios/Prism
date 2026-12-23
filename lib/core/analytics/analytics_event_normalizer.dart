import 'dart:convert';

class NormalizedAnalyticsEvent {
  const NormalizedAnalyticsEvent({required this.name, required this.parameters});

  final String name;
  final Map<String, Object> parameters;
}

class AnalyticsEventNormalizer {
  const AnalyticsEventNormalizer();

  static const int maxStringLength = 256;
  static const String _redactedLocalFile = 'local_file';

  static final RegExp _validEventNamePattern = RegExp(r'^[a-z][a-z0-9_]*$');
  static final RegExp _httpUrlPrefixPattern = RegExp('^https?://', caseSensitive: false);
  static final RegExp _urlQueryOrFragmentPattern = RegExp('[?#]');
  static final RegExp _localFileSchemePattern = RegExp('^(file|content)://', caseSensitive: false);
  static final RegExp _windowsPathPattern = RegExp(r'^[A-Za-z]:\\');
  static final RegExp _embeddedLocalPathPattern = RegExp(
    r'(?:(?:[Ff][Ii][Ll][Ee]|[Cc][Oo][Nn][Tt][Ee][Nn][Tt])://[^\s,;]+|[A-Za-z]:\\[^\s,;]+|(?:^|[\s(:=\x27"])(?:/data/|/var/|/private/var/|/Users/|/storage/|/sdcard/|/tmp/)[^\s,;)\x27"]+)',
  );
  // A quoted path can hold spaces, so it ends at its closing quote. A quote inside a file name is an
  // apostrophe, unless no later quote can close the path.
  static final RegExp _quotedLocalPathPattern = RegExp(
    r'''(["'])(?:(?:[Ff][Ii][Ll][Ee]|[Cc][Oo][Nn][Tt][Ee][Nn][Tt])://|[A-Za-z]:\\|/data/|/var/|/private/var/|/Users/|/storage/|/sdcard/|/tmp/)(?:[^\n]*?\1(?![\w\u0080-\uFFFF-]|\.\w)|[^\n]*?\1(?![\w\u0080-\uFFFF]))''',
  );
  static const List<String> _localPathPrefixes = <String>[
    '/data/',
    '/var/',
    '/private/var/',
    '/Users/',
    '/storage/',
    '/sdcard/',
    '/tmp/',
  ];

  NormalizedAnalyticsEvent normalizeEvent({required String name, Map<String, Object?>? parameters}) {
    return NormalizedAnalyticsEvent(name: normalizeEventName(name), parameters: normalizeParameters(parameters));
  }

  String normalizeEventName(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      return 'unknown_event';
    }

    if (_validEventNamePattern.hasMatch(trimmed)) {
      return trimmed;
    }

    final String normalized = _toSnakeCase(trimmed);
    if (normalized.isEmpty) {
      return 'unknown_event';
    }
    return normalized;
  }

  String normalizeScreenName(String screenName) {
    final String trimmed = screenName.trim();
    if (trimmed.isEmpty) {
      return 'unknown_screen';
    }

    final String withoutLeadingSlash = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    if (withoutLeadingSlash.isEmpty) {
      return 'root';
    }

    final String normalized = _toSnakeCase(withoutLeadingSlash);
    if (normalized.isEmpty) {
      return 'unknown_screen';
    }
    return normalized;
  }

  String normalizePropertyName(String name) {
    final String normalized = _toSnakeCase(name);
    if (normalized.isEmpty) {
      return 'unknown_property';
    }
    return normalized;
  }

  Map<String, Object> normalizeParameters(Map<String, Object?>? parameters) {
    if (parameters == null || parameters.isEmpty) {
      return const <String, Object>{};
    }

    final Map<String, Object> normalized = <String, Object>{};
    for (final MapEntry<String, Object?> entry in parameters.entries) {
      final String key = _toSnakeCase(entry.key);
      if (key.isEmpty) {
        continue;
      }
      final Object? value = _normalizeValue(entry.value);
      if (value == null) {
        continue;
      }
      normalized[key] = value;
    }
    return normalized;
  }

  String _toSnakeCase(String raw) {
    final String withWordBoundaries = raw
        .replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (Match m) => '${m.group(1)}_${m.group(2)}')
        .replaceAll(RegExp(r'[\s\-.\/]+'), '_')
        .replaceAll(RegExp('[^A-Za-z0-9_]'), '_')
        .replaceAll(RegExp('_+'), '_');

    return withWordBoundaries.replaceAll(RegExp(r'^_+|_+$'), '').toLowerCase();
  }

  Object? _normalizeValue(Object? value) {
    if (value is Iterable || value is Map) {
      return _truncate(jsonEncode(_toJsonSafe(value)), maxStringLength);
    }
    return _toJsonSafe(value);
  }

  Object? _toJsonSafe(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is bool) {
      return value ? 1 : 0;
    }
    if (value is num) {
      return value;
    }
    if (value is String) {
      return _sanitizeString(value);
    }
    if (value is DateTime) {
      return value.toUtc().toIso8601String();
    }
    if (value is Enum) {
      return value.name;
    }
    if (value is Uri) {
      return _sanitizeString(value.toString());
    }
    if (value is Iterable) {
      return value.map<Object?>((Object? item) => _toJsonSafe(item)).toList(growable: false);
    }
    if (value is Map) {
      return value.map<String, Object?>((Object? key, Object? nestedValue) {
        return MapEntry<String, Object?>(key.toString(), _toJsonSafe(nestedValue));
      });
    }
    return _sanitizeString(value.toString());
  }

  String _sanitizeString(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return _truncate(raw, maxStringLength);
    }
    if (_isLocalFilePath(trimmed)) {
      return _redactedLocalFile;
    }
    if (_httpUrlPrefixPattern.hasMatch(trimmed)) {
      return _truncate(_stripUrlQueryAndFragment(trimmed), maxStringLength);
    }
    final String unquoted = raw.replaceAllMapped(
      _quotedLocalPathPattern,
      (Match m) => '${m.group(1)}$_redactedLocalFile${m.group(1)}',
    );
    if (_embeddedLocalPathPattern.hasMatch(unquoted)) {
      final String redacted = unquoted.replaceAllMapped(_embeddedLocalPathPattern, (Match m) {
        final String match = m.group(0)!;
        final String lead = match.isNotEmpty && !match.startsWith('/') && !match.startsWith(RegExp('[A-Za-z]'))
            ? match[0]
            : '';
        return '$lead$_redactedLocalFile';
      });
      return _truncate(redacted, maxStringLength);
    }
    return _truncate(unquoted, maxStringLength);
  }

  bool _isLocalFilePath(String value) {
    if (_localFileSchemePattern.hasMatch(value) || _windowsPathPattern.hasMatch(value)) {
      return true;
    }
    for (final String prefix in _localPathPrefixes) {
      if (value.startsWith(prefix)) {
        return true;
      }
    }
    return false;
  }

  String _stripUrlQueryAndFragment(String rawUrl) {
    final Uri? parsed = Uri.tryParse(rawUrl);
    if (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty) {
      return Uri(
        scheme: parsed.scheme,
        host: parsed.host,
        port: parsed.hasPort ? parsed.port : null,
        path: parsed.path,
      ).toString();
    }
    final int cutIndex = rawUrl.indexOf(_urlQueryOrFragmentPattern);
    if (cutIndex == -1) {
      return rawUrl;
    }
    return rawUrl.substring(0, cutIndex);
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
