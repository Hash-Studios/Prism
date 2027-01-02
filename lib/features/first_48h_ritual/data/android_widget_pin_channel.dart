import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform channel bridge for Android 1-tap Wall of the Day widget pinning (`AppWidgetManager.requestPinAppWidget`).
///
/// Returns `false` safely on non-Android platforms or launchers that do not support programmatic pinning.
class AndroidWidgetPinChannel {
  const AndroidWidgetPinChannel();

  static const MethodChannel _channel = MethodChannel('prism/quick_settings');

  @visibleForTesting
  static Future<bool> Function()? canPinOverride;

  @visibleForTesting
  static Future<bool> Function()? requestPinOverride;

  /// True when the active Android launcher supports `AppWidgetManager.requestPinAppWidget`.
  Future<bool> canPinWotdWidget() async {
    if (canPinOverride case final Future<bool> Function() override) return override();
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('canPinWotdWidget') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Opens Android's native 1-tap widget pin confirmation sheet for the Wall of the Day widget.
  Future<bool> requestPinWotdWidget() async {
    if (requestPinOverride case final Future<bool> Function() override) return override();
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPinWotdWidget') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
