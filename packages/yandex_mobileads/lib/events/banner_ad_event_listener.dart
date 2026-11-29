/*
 * This file is a part of the Yandex Advertising Network
 *
 * Version for Flutter (C) 2023 YANDEX
 *
 * You may not use this file except in compliance with the License.
 * You may obtain a copy of the License at https://legal.yandex.com/partner_ch/
 */

part of '../mobile_ads.dart';

class _BannerAdEventListener {
  final String channelName;
  final StreamController<BannerAdLoadState> loadStateController;
  final StreamController<BannerAdEvent> eventsController;

  bool _isListening = false;
  bool _isDisposed = false;
  Future<void>? _disposeFuture;
  late final _channel = MethodChannel(channelName);

  _BannerAdEventListener({
    required this.channelName,
    required this.loadStateController,
    required this.eventsController,
  });

  void setupCallbacks() {
    if (_isDisposed || _isListening) return;
    _isListening = true;
    // EventChannel reports missing native handlers through FlutterError on cancel,
    // so catching subscription.cancel() cannot suppress the error.
    // Handle cancellation directly: https://st.yandex-team.ru/PCODE-51284.
    _channel.binaryMessenger.setMessageHandler(channelName, (message) async {
      if (_isDisposed) return null;
      if (message == null) {
        unawaited(dispose().catchError(_reportEventError));
        return null;
      }
      try {
        final result = const StandardMethodCodec().decodeEnvelope(message);
        _dispatchEvent(result);
      } catch (error, stackTrace) {
        _reportEventError(error, stackTrace);
      }
      return null;
    });
    unawaited(
        _channel.invokeMethod<void>('listen').catchError(_reportEventError));
  }

  void _dispatchEvent(dynamic result) {
    final map = result as Map;
    switch (_CallbackName.find(map['name'])) {
      case _CallbackName.onAdLoaded:
        loadStateController.add(BannerAdLoadStateLoaded(
          width: map['width'],
          height: map['height'],
        ));
        break;
      case _CallbackName.onAdFailedToLoad:
        loadStateController.add(BannerAdLoadStateError(
          error:
              AdRequestError(map['code'], map['description'], map['adUnitId']),
        ));
        break;
      case _CallbackName.onAdClicked:
        eventsController.add(BannerAdClickedEvent());
        break;
      case _CallbackName.onImpression:
        eventsController.add(BannerAdImpressionEvent(
          impressionData:
              _SimpleImpressionData(rawData: map['impressionData'] ?? ""),
        ));
        break;
      default:
        break;
    }
  }

  void _reportEventError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(FlutterErrorDetails(
      exception: error,
      stack: stackTrace,
      library: 'yandex_mobileads',
      context: ErrorDescription('while handling banner events'),
    ));
  }

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    _isDisposed = true;
    if (!_isListening) return;
    _isListening = false;
    _channel.binaryMessenger.setMessageHandler(channelName, null);
    try {
      await _channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      return;
    }
  }
}
