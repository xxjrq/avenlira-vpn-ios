import 'package:flutter/services.dart';

/// Native iOS TunnelKit control channel.
class TunnelKitBridge {
  static const MethodChannel _methods = MethodChannel('vpn/tunnelkit');
  static const EventChannel _eventChannel = EventChannel(
    'vpn/tunnelkit/events',
  );

  static Stream<Map<String, dynamic>> get events =>
      _eventChannel.receiveBroadcastStream().map((event) {
        if (event is Map) return Map<String, dynamic>.from(event);
        return <String, dynamic>{'stage': event?.toString() ?? 'invalid'};
      });

  Future<Map<String, dynamic>> start({
    required String config,
    String? username,
    String? password,
  }) async {
    final response = await _methods.invokeMapMethod<String, dynamic>(
      'start',
      <String, dynamic>{
        'config': config,
        'username': ?username,
        'password': ?password,
      },
    );
    return response ?? <String, dynamic>{'stage': 'connecting'};
  }

  Future<Map<String, dynamic>> stop() async =>
      await _methods.invokeMapMethod<String, dynamic>('stop') ??
      <String, dynamic>{'stage': 'invalid'};

  Future<Map<String, dynamic>> status() async =>
      await _methods.invokeMapMethod<String, dynamic>('status') ??
      <String, dynamic>{'stage': 'invalid'};
}
