import 'dart:io';
import 'dart:async';

import 'package:flutter/services.dart';

/// Android per-app VPN routing controls. Selected apps are excluded from the
/// next VPN interface created by Android's VpnService.Builder.
class AppBypassService {
  AppBypassService._();

  static const _channel = MethodChannel('vpn/app_bypass');
  static Future<void> _operationQueue = Future<void>.value();

  static Future<T> _enqueue<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    final next = _operationQueue.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    _operationQueue = next.catchError((Object _) {});
    return completer.future;
  }

  static bool get isSupported => Platform.isAndroid;

  static Future<List<AppBypassEntry>> load() async {
    return _enqueue(() async {
      final rows = await _channel.invokeListMethod<Object?>('list') ?? const [];
      return rows
          .whereType<Map<Object?, Object?>>()
          .map(AppBypassEntry.fromMap)
          .toList(growable: false);
    });
  }

  static Future<void> save(Set<String> packages) async {
    final snapshot = packages.toSet();
    await _enqueue(() async {
      await _channel.invokeMethod<void>('save', {
        'packages': snapshot.toList(),
      });
    });
  }
}

class AppBypassEntry {
  const AppBypassEntry({
    required this.packageName,
    required this.label,
    required this.selected,
    required this.icon,
  });

  final String packageName;
  final String label;
  final bool selected;
  final Uint8List? icon;

  factory AppBypassEntry.fromMap(Map<Object?, Object?> map) => AppBypassEntry(
    packageName: map['packageName']?.toString() ?? '',
    label: map['label']?.toString() ?? '',
    selected: map['selected'] == true,
    icon: map['icon'] is Uint8List ? map['icon'] as Uint8List : null,
  );
}
