import 'dart:async';
import 'dart:io';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/firestore/firestore_error.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';

const int _maxErrorCodeLength = 64;
final RegExp _nonCodeChars = RegExp('[^a-z0-9]+');
final RegExp _edgeUnderscores = RegExp(r'^_+|_+$');

String _normalizeErrorCode(String? raw, {required String fallback}) {
  if (raw == null) return fallback;
  final String normalized = raw.trim().toLowerCase().replaceAll(_nonCodeChars, '_').replaceAll(_edgeUnderscores, '');
  if (normalized.isEmpty) return fallback;
  return normalized.length <= _maxErrorCodeLength ? normalized : normalized.substring(0, _maxErrorCodeLength);
}

/// Returns a stable, obfuscation-safe analytics error code for [error].
///
/// Never falls back to `error.runtimeType.toString()`, which minifies into unstable symbols under `--obfuscate`.
String analyticsErrorCode(Object error) {
  if (error is FirebaseAuthException) {
    return _normalizeErrorCode(error.code, fallback: 'firebase_error');
  }
  if (error is FirebaseFunctionsException) {
    return _normalizeErrorCode(error.code, fallback: 'firebase_error');
  }
  if (error is FirebaseException) {
    return _normalizeErrorCode(error.code, fallback: 'firebase_error');
  }
  if (error is FirestoreError) {
    if (error.code != null && error.code!.trim().isNotEmpty) {
      return _normalizeErrorCode(error.code, fallback: 'firestore_error');
    }
    if (error.original != null) {
      return analyticsErrorCode(error.original!);
    }
    return 'firestore_error';
  }
  if (error is Failure) {
    if (error.code != null && error.code!.trim().isNotEmpty) {
      return _normalizeErrorCode(error.code, fallback: 'unknown');
    }
    return switch (error) {
      NetworkFailure() => 'network_error',
      ServerFailure() => 'server_error',
      CacheFailure() => 'cache_error',
      ValidationFailure() => 'validation_error',
      UnknownFailure() => 'unknown',
      _ => 'unknown',
    };
  }
  if (error is PlatformException) {
    return _normalizeErrorCode(error.code, fallback: 'platform_error');
  }
  if (error is TimeoutException) return 'timeout';
  if (error is SocketException) return 'socket_error';
  if (error is HttpException) return 'http_error';
  if (error is FormatException) return 'format_error';
  if (error is FlutterError) return 'flutter_error';
  if (error is TypeError) return 'type_error';
  if (error is AssertionError) return 'assertion_error';
  if (error is RangeError) return 'range_error';
  if (error is ArgumentError) return 'argument_error';
  if (error is UnimplementedError) return 'unimplemented_error';
  if (error is UnsupportedError) return 'unsupported_error';
  if (error is StateError) return 'state_error';
  return 'unknown';
}
