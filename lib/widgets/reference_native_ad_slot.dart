import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/reference_ads.dart';

enum ReferenceNativeAdPlacement { home, report }

/// Android Yandex native slot. Debug builds use Yandex's documented native
/// demo unit; release builds require an owned ID via YANDEX_NATIVE_ID.
/// Other platforms collapse the slot because this project has no iOS bridge.
class ReferenceNativeAdSlot extends StatefulWidget {
  const ReferenceNativeAdSlot({
    super.key,
    required this.placement,
    this.adUnitId,
  });

  final ReferenceNativeAdPlacement placement;
  final String? adUnitId;

  @override
  State<ReferenceNativeAdSlot> createState() => _ReferenceNativeAdSlotState();
}

class _ReferenceNativeAdSlotState extends State<ReferenceNativeAdSlot> {
  static const _viewType = 'vpn/reference_native_ad';
  static const _eventPrefix = 'vpn/reference_native_ad/';
  static const _ownedReleaseId = String.fromEnvironment('YANDEX_NATIVE_ID');
  StreamSubscription<Object?>? _subscription;
  Timer? _timeout;
  bool _available = true;

  String get _adUnitId =>
      widget.adUnitId ??
      (_ownedReleaseId.isNotEmpty
          ? _ownedReleaseId
          : (kDebugMode ? 'demo-native-app-yandex' : ''));

  double get _height => switch (widget.placement) {
    ReferenceNativeAdPlacement.home => 118,
    ReferenceNativeAdPlacement.report => 96,
  };

  @override
  void didUpdateWidget(covariant ReferenceNativeAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.placement != widget.placement ||
        oldWidget.adUnitId != widget.adUnitId) {
      _reset();
    }
  }

  void _reset() {
    _subscription?.cancel();
    _timeout?.cancel();
    _available = true;
  }

  void _created(int id) {
    _subscription?.cancel();
    _subscription = EventChannel('$_eventPrefix$id')
        .receiveBroadcastStream()
        .listen(
          (event) => _onState(event?.toString() ?? ''),
          onError: (_) => _onState('no_fill'),
        );
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 12), () => _onState('no_fill'));
  }

  void _onState(String state) {
    if (!mounted) return;
    if (state == 'clicked') {
      ReferenceAds.markNativeExternalFlow();
    } else if (state == 'loaded') {
      _timeout?.cancel();
      setState(() => _available = true);
    } else if (state == 'no_fill') {
      _timeout?.cancel();
      // SDK no-fill is an implementation detail. Collapse the reserved area
      // without showing a status label; AnimatedSize handles the short reflow.
      setState(() => _available = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _adUnitId;
    if (defaultTargetPlatform != TargetPlatform.android || id.isEmpty) {
      return const SizedBox.shrink();
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: double.infinity,
        height: _available ? _height : 0,
        child: _available
            ? ClipRect(
                child: AndroidView(
                  key: ValueKey('${widget.placement}:$id'),
                  viewType: _viewType,
                  creationParams: <String, Object>{'adUnitId': id},
                  creationParamsCodec: const StandardMessageCodec(),
                  onPlatformViewCreated: _created,
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _timeout?.cancel();
    super.dispose();
  }
}
