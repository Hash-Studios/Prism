// ignore_for_file: require_trailing_commas
// Copyright 2020, the Chromium project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

part of '../cloud_functions.dart';

/// A reference to a particular Callable HTTPS trigger in Cloud Functions.
///
/// You can get an instance by calling [FirebaseFunctions.instance.httpsCallable].
class HttpsCallable {
  HttpsCallable._(this.delegate, [this.name]);

  /// Returns the underlying [HttpsCallablePlatform] delegate for this
  /// [HttpsCallable] instance. This is useful for testing purposes only.
  @visibleForTesting
  final HttpsCallablePlatform delegate;

  /// Callable name or URL used to create this handle.
  final String? name;

  /// Optional latency hook: callable name, elapsed ms, success.
  static void Function(String name, int ms, bool ok)? perfSink;

  /// Optional debug-only wire-byte hook: callable name, UTF-8 JSON request bytes,
  /// UTF-8 JSON response bytes, elapsed ms, success.
  static void Function(
    String name,
    int reqBytes,
    int respBytes,
    int elapsedMs,
    bool ok,
  )? wireByteSink;

  /// Executes this Callable HTTPS trigger asynchronously.
  ///
  /// The data passed into the trigger can be any of the following types:
  ///
  /// `null`
  /// `String`
  /// `num`
  /// [List], where the contained objects are also one of these types.
  /// [Map], where the values are also one of these types.
  ///
  /// The request to the Cloud Functions backend made by this method
  /// automatically includes a Firebase Instance ID token to identify the app
  /// instance. If a user is logged in with Firebase Auth, an auth ID token for
  /// the user is also automatically included.
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    assert(_debugIsValidParameterType(parameters));

    Object? updatedParameters;
    if (parameters is Map) {
      final Map<dynamic, dynamic> update = {};
      parameters.forEach((key, value) {
        update[key] = _updateRawDataToList(value);
      });
      updatedParameters = update;
    } else if (parameters is List) {
      final List<dynamic> update = parameters.map(_updateRawDataToList).toList();
      updatedParameters = update;
    } else {
      updatedParameters = _updateRawDataToList(parameters);
    }
    final void Function(String, int, bool)? sink = kReleaseMode ? null : perfSink;
    final void Function(String, int, int, int, bool)? byteSink = kReleaseMode ? null : wireByteSink;
    final Stopwatch? sw = (sink == null && byteSink == null) ? null : (Stopwatch()..start());
    final int reqBytes = byteSink == null ? 0 : _utf8JsonByteLength(updatedParameters);
    void report(bool success, [int respBytes = 0]) {
      final int elapsedMs = sw?.elapsedMilliseconds ?? 0;
      if (sink != null) {
        try {
          sink(name ?? 'unknown', elapsedMs, success);
        } catch (_) {
          // Diagnostics cannot change the callable result.
        }
      }
      if (byteSink != null) {
        try {
          byteSink(name ?? 'unknown', reqBytes, respBytes, elapsedMs, success);
        } catch (_) {
          // Diagnostics cannot change the callable result.
        }
      }
    }

    try {
      final Object? rawResult = await delegate.call(updatedParameters);
      final HttpsCallableResult<T> result = HttpsCallableResult<T>._(rawResult as T);
      report(true, byteSink == null ? 0 : _utf8JsonByteLength(rawResult));
      return result;
    } catch (error) {
      report(false);
      rethrow;
    }
  }

  /// Streams data to the specified HTTPS endpoint.
  ///
  /// The data passed into the trigger can be any of the following types:
  ///
  /// `null`
  /// `String`
  /// `num`
  /// [List], where the contained objects are also one of these types.
  /// [Map], where the values are also one of these types.
  ///
  /// The request to the Cloud Functions backend made by this method
  /// automatically includes a Firebase Instance ID token to identify the app
  /// instance. If a user is logged in with Firebase Auth, an auth ID token for
  /// the user is also automatically included.
  Stream<StreamResponse<T, R>> stream<T, R>([Object? input]) async* {
    await for (final value in delegate.stream(input)) {
      if (value is Map) {
        if (value.containsKey('message')) {
          yield Chunk<T, R>(value['message'] as T);
        } else if (value.containsKey('result')) {
          yield Result<T, R>(HttpsCallableResult._(value['result'] as R));
        }
      }
    }
  }
}

dynamic _updateRawDataToList(dynamic value) {
  if (value is Uint8List ||
      value is Int32List ||
      // Int64List is not supported by dart2js, skip the check on web.
      (!kIsWeb && value is Int64List) ||
      value is Float32List ||
      value is Float64List) {
    // ignore: avoid_dynamic_calls
    return value.toList();
  } else {
    return value;
  }
}

/// Whether a given call parameter is a valid type.
bool _debugIsValidParameterType(dynamic parameter, [bool isRoot = true]) {
  if (parameter is List) {
    for (final element in parameter) {
      if (!_debugIsValidParameterType(element, false)) {
        return false;
      }
    }
    return true;
  }

  if (parameter is Map) {
    for (final key in parameter.keys) {
      if (key is! String) {
        return false;
      }
    }
    for (final value in parameter.values) {
      if (!_debugIsValidParameterType(value, false)) {
        return false;
      }
    }
    return true;
  }

  return parameter == null || parameter is String || parameter is num || parameter is bool;
}

int _utf8JsonByteLength(Object? value, [int depth = 0]) {
  if (value == null) return 4;
  if (value is bool) return value ? 4 : 5;
  if (value is num) {
    if (value is double && !value.isFinite) return 4;
    return value.toString().length;
  }
  if (value is String) return _utf8JsonStringByteLength(value);
  if (depth >= 32) return 4;
  if (value is List) {
    int total = 2;
    for (int i = 0; i < value.length; i++) {
      if (i > 0) total += 1;
      total += _utf8JsonByteLength(value[i], depth + 1);
    }
    return total;
  }
  if (value is Map) {
    int total = 2;
    bool first = true;
    value.forEach((Object? key, Object? entryValue) {
      if (!first) total += 1;
      first = false;
      total += _utf8JsonStringByteLength(key?.toString() ?? 'null');
      total += 1;
      total += _utf8JsonByteLength(entryValue, depth + 1);
    });
    return total;
  }
  return _utf8JsonStringByteLength(value.toString());
}

int _utf8JsonStringByteLength(String value) {
  int total = 2; // Opening and closing quotes.
  for (final int rune in value.runes) {
    if (rune == 0x22 || rune == 0x5C || rune == 0x08 || rune == 0x0C || rune == 0x0A || rune == 0x0D || rune == 0x09) {
      total += 2;
    } else if (rune < 0x20) {
      total += 6;
    } else if (rune <= 0x7F) {
      total += 1;
    } else if (rune <= 0x7FF) {
      total += 2;
    } else if (rune <= 0xFFFF) {
      total += 3;
    } else {
      total += 4;
    }
  }
  return total;
}
