import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NotificationSettingsService {
  static const MethodChannel _channel = MethodChannel(
    'vpn/notification_settings',
  );

  Future<bool> areNotificationsEnabled() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return false;
    }
    return await _channel.invokeMethod<bool>('areNotificationsEnabled') ??
        false;
  }

  Future<void> openSettings() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    await _channel.invokeMethod<void>('openSettings');
  }
}
