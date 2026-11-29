import 'package:flutter/services.dart';

/// Android bridge for the native OpenVPN3 VpnService.
class AndroidOpenVpnBridge {
  AndroidOpenVpnBridge._();

  static const MethodChannel _methods = MethodChannel('vpn/tunnelkit');
  static const EventChannel _events = EventChannel('vpn/tunnelkit/events');

  static Stream<Map<String, dynamic>> get events => _events
      .receiveBroadcastStream()
      .map((event) => Map<String, dynamic>.from(event as Map));

  static Future<Map<String, dynamic>> start({
    required String config,
    String? username,
    String? password,
  }) async {
    final result = await _methods.invokeMapMethod<String, dynamic>('start', {
      'config': config,
      'username': ?username,
      'password': ?password,
    });
    return result ?? const {'stage': 'connecting', 'message': ''};
  }

  static Future<Map<String, dynamic>> stop() async {
    final result = await _methods.invokeMapMethod<String, dynamic>('stop');
    return result ?? const {'stage': 'disconnecting', 'message': ''};
  }

  static Future<Map<String, dynamic>> status() async {
    final result = await _methods.invokeMapMethod<String, dynamic>('status');
    return result ?? const {'stage': 'disconnected', 'message': ''};
  }

  static Future<void> syncQuickControl({required String config}) =>
      _methods.invokeMethod<void>('syncQuickControl', {'config': config});

  static Future<void> setRussiaChannel({required bool enabled}) =>
      _methods.invokeMethod<void>('setRussiaChannel', {'enabled': enabled});

  static Future<Map<String, dynamic>> setDailyLimit(int limitMs) async {
    final result = await _methods.invokeMapMethod<String, dynamic>(
      'setDailyLimit',
      {'limitMs': limitMs},
    );
    return result ?? const <String, dynamic>{};
  }

  static Future<bool> requestQuickSettingsTile() async =>
      await _methods.invokeMethod<bool>('addQuickSettingsTile') ?? false;
}
