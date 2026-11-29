/*
 * This file is a part of the Yandex Advertising Network
 *
 * Version for Flutter (C) 2023 YANDEX
 *
 * You may not use this file except in compliance with the License.
 * You may obtain a copy of the License at https://legal.yandex.com/partner_ch/
 */

part of '../mobile_ads.dart';

/// This class is responsible for loading and displaying a banner ad.
///
/// Create a [BannerAd] with the desired [BannerAdSize], then call [load]
/// to request an ad. Observe [loadStateStream] and [events] to react to
/// state changes and user interactions. Pass the instance to an [AdWidget]
/// to render it.
class BannerAd {
  static const _channelPath = 'yandex_mobileads.bannerAd';
  static var _idCount = 0;

  static const _adUnitIdKey = 'adUnitId';
  static const _pluginType = 'plugin_type';
  static const _pluginVersion = 'plugin_version';
  static const _flutter = 'flutter';

  final BannerAdSize adSize;
  final int _id = _idCount++;

  @visibleForTesting
  String get methodChannelName => '$_channelPath.${_lastViewId ?? _id}';

  Widget? _widget;
  bool _isDestroyed = false;
  int? _lastViewId;
  AdRequest? _adRequest;
  _BannerAdViewBinding? _binding;
  _AdWidgetState? _owner;
  Future<void>? _destroyFuture;

  final _loadStateController = StreamController<BannerAdLoadState>.broadcast();
  final _eventsController = StreamController<BannerAdEvent>.broadcast();

  BannerAdLoadState _loadState = BannerAdLoadStateInitial();

  /// The current load state of the ad.
  BannerAdLoadState get loadState => _loadState;

  /// A broadcast stream of load state changes.
  Stream<BannerAdLoadState> get loadStateStream => _loadStateController.stream;

  /// A broadcast stream of ad events (clicks, impressions).
  Stream<BannerAdEvent> get events => _eventsController.stream;

  BannerAd({required this.adSize}) {
    _loadStateController.stream.listen((state) {
      _loadState = state;
    });
  }

  /// Loads an ad with the given [adRequest].
  ///
  /// Can be called multiple times to reload. Emits [BannerAdLoadStateLoading]
  /// immediately, then [BannerAdLoadStateLoaded] or [BannerAdLoadStateError]
  /// when the native side responds.
  Future<void> load(AdRequest adRequest) async {
    if (_isDestroyed) {
      throw StateError('BannerAd is destroyed and cannot be used anymore.');
    }

    await (YandexAds._initFuture ?? Future<void>.value());

    if (_isDestroyed) return;

    _adRequest = adRequest;
    _widget ??= _BannerPlatformView(banner: this);
    _loadState = BannerAdLoadStateLoading();
    _loadStateController.add(_loadState);
    _binding?.load();
  }

  Future<void> destroy() {
    return _destroyFuture ??= _destroy();
  }

  Future<void> _destroy() async {
    _isDestroyed = true;
    _widget = null;
    try {
      await _binding?.dispose();
    } finally {
      await Future.wait([
        _loadStateController.close(),
        _eventsController.close(),
      ]);
    }
  }
}

class _BannerPlatformView extends StatefulWidget {
  final BannerAd banner;

  const _BannerPlatformView({required this.banner});

  @override
  State<_BannerPlatformView> createState() => _BannerPlatformViewState();
}

class _BannerPlatformViewState extends State<_BannerPlatformView> {
  _BannerAdViewBinding? _binding;

  @override
  void initState() {
    super.initState();
    final banner = widget.banner;
    if (banner._isDestroyed) return;
    banner._binding?.disposeFromWidget();
    final id = banner._lastViewId == null ? banner._id : BannerAd._idCount++;
    banner._lastViewId = id;
    final binding = _BannerAdViewBinding(banner: banner, id: id);
    _binding = binding;
    banner._binding = binding;
  }

  @override
  Widget build(BuildContext context) {
    return _binding?.build() ?? const SizedBox.shrink();
  }

  @override
  void dispose() {
    final binding = _binding;
    if (binding != null) {
      binding.disposeFromWidget();
      if (identical(widget.banner._binding, binding)) {
        widget.banner._binding = null;
      }
    }
    super.dispose();
  }
}

class _BannerAdViewBinding with _Ad {
  final BannerAd banner;
  final int id;
  late final _eventListener = _BannerAdEventListener(
    channelName: '$methodChannelName.events',
    loadStateController: banner._loadStateController,
    eventsController: banner._eventsController,
  );

  bool _isCreated = false;
  bool _isDisposed = false;
  bool _isNativeDestroyed = false;
  Future<void>? _disposeFuture;
  Future<bool>? _nativeDestroyFuture;

  _BannerAdViewBinding({required this.banner, required this.id});

  @override
  String get methodChannelName => '${BannerAd._channelPath}.$id';

  Widget build() {
    return _PlatformInterface.instance.buildBannerAd(
      adSize: banner.adSize,
      id: id,
      onPlatformViewCreated: _onPlatformViewCreated,
    );
  }

  void _onPlatformViewCreated(int _) {
    _isCreated = true;
    if (_isDisposed ||
        banner._isDestroyed ||
        !identical(banner._binding, this)) {
      unawaited(_destroyCreatedView().catchError(_reportCleanupError));
      return;
    }
    _eventListener.setupCallbacks();
    load();
  }

  void load() {
    if (!_isCreated ||
        _isDisposed ||
        banner._isDestroyed ||
        !identical(banner._binding, this)) {
      return;
    }
    final adRequest = banner._adRequest;
    if (adRequest == null) return;
    final map = adRequest._toMap();
    map[BannerAd._adUnitIdKey] = adRequest.adUnitId;
    map['parameters'] = {
      BannerAd._pluginType: BannerAd._flutter,
      BannerAd._pluginVersion: YandexAds.pluginVersion,
    }..addAll(adRequest.parameters ?? {});
    _channel.invokeMethod('load', map);
  }

  void disposeFromWidget() {
    if (_disposeFuture != null) return;
    unawaited(dispose().catchError(_reportCleanupError));
  }

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    _isDisposed = true;
    final eventCleanup = _eventListener.dispose();
    final nativeCleanup = _destroyNative();
    await Future.wait<Object?>([eventCleanup, nativeCleanup]);
  }

  Future<void> _destroyCreatedView() async {
    final pendingOwnedCleanup = _nativeDestroyFuture;
    if (pendingOwnedCleanup != null) {
      try {
        if (await pendingOwnedCleanup) return;
      } catch (_) {
        return;
      }
    }
    await _destroyNative();
  }

  Future<bool> _destroyNative() {
    if (_isNativeDestroyed) return Future<bool>.value(true);
    return _nativeDestroyFuture ??= _invokeDestroy();
  }

  Future<bool> _invokeDestroy() async {
    try {
      await super.destroy();
      _isNativeDestroyed = true;
      return true;
    } on MissingPluginException {
      return false;
    } finally {
      _nativeDestroyFuture = null;
    }
  }

  static void _reportCleanupError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(FlutterErrorDetails(
      exception: error,
      stack: stackTrace,
      library: 'yandex_mobileads',
      context: ErrorDescription('while destroying a banner view'),
    ));
  }
}

/// A widget that displays a [BannerAd].
///
/// The widget automatically resizes when the ad loads.
class AdWidget extends StatefulWidget {
  final BannerAd bannerAd;

  const AdWidget({
    super.key,
    required this.bannerAd,
  });

  @override
  State<AdWidget> createState() => _AdWidgetState();
}

class _AdWidgetState extends State<AdWidget> {
  int _width = 0;
  int _height = BannerAdSize._initialHeight;
  BannerAd? _attachedBanner;
  StreamSubscription<BannerAdLoadState>? _subscription;

  @override
  void initState() {
    super.initState();
    _attachBanner();
  }

  @override
  void didUpdateWidget(AdWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bannerAd, widget.bannerAd)) {
      _releaseBanner();
      _attachBanner();
    }
  }

  @override
  void deactivate() {
    _releaseBanner();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _attachBanner();
  }

  void _attachBanner() {
    final banner = widget.bannerAd;
    if (banner._owner != null && !identical(banner._owner, this)) return;
    banner._owner = this;
    _attachedBanner = banner;
    _width = banner.adSize.width;
    _height = BannerAdSize._initialHeight;
    _applyCurrentState(banner.loadState);
    _subscription = banner.loadStateStream.listen((state) {
      if (!mounted || !identical(_attachedBanner, banner)) return;
      if (state is BannerAdLoadStateLoading ||
          state is BannerAdLoadStateLoaded) {
        setState(() => _applyCurrentState(state));
      }
    });
  }

  void _releaseBanner() {
    _subscription?.cancel();
    _subscription = null;
    final banner = _attachedBanner;
    _attachedBanner = null;
    if (banner != null && identical(banner._owner, this)) {
      banner._owner = null;
    }
  }

  void _applyCurrentState(BannerAdLoadState state) {
    if (state is BannerAdLoadStateLoaded) {
      _width = state.width;
      _height = state.height;
    }
  }

  @override
  void dispose() {
    _releaseBanner();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banner = _attachedBanner;
    if (banner == null || !identical(banner, widget.bannerAd)) {
      throw FlutterError(
        'This BannerAd is already mounted in another AdWidget. '
        'Unmount that AdWidget before mounting another for the same BannerAd.',
      );
    }
    return SizedBox(
      key: ValueKey(banner._id),
      width: _width.toDouble(),
      height: _height.toDouble(),
      child: banner._widget,
    );
  }
}
