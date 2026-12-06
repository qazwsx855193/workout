import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the screen from turning off while the app is in the foreground.
abstract final class ScreenAwake {
  static const _channel = MethodChannel('interval_timer/screen');

  static Future<void> set(bool on) async {
    try {
      await _channel.invokeMethod<void>('setKeepOn', on);
    } on MissingPluginException {
      // Not on Android (e.g. widget tests).
    } on PlatformException catch (e) {
      debugPrint('ScreenAwake: $e');
    }
  }
}
