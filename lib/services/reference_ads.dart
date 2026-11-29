import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yandex_mobileads/mobile_ads.dart';

enum ReferenceAdScene {
  connect('connect'),
  connectSuccess('connect_success'),
  disconnect('disconnect'),
  reportBack('report_back'),
  subscribeBack('subscribe_back');

  const ReferenceAdScene(this.key);
  final String key;
}

class ReferenceAdsConfig {
  const ReferenceAdsConfig({
    required this.adUnitId,
    this.enabled = true,
    this.adFree = false,
    this.loadTimeout = const Duration(seconds: 10),
    this.enabledScenes = const {ReferenceAdScene.connect},
    this.showInterval = const Duration(seconds: 30),
    this.dailyClickLimit = 10,
    this.frequencyTypeName = 'f',
  });

  final String adUnitId;
  final bool enabled;
  final bool adFree;
  final Duration loadTimeout;
  final Set<ReferenceAdScene> enabledScenes;
  final Duration showInterval;
  final int dailyClickLimit;
  final String frequencyTypeName;

  factory ReferenceAdsConfig.fromEnvironment({bool? debugMode}) {
    const releaseId = String.fromEnvironment('YANDEX_INTERSTITIAL_ID');
    final isDebug = debugMode ?? kDebugMode;
    return ReferenceAdsConfig(
      adUnitId: releaseId.isNotEmpty
          ? releaseId
          : (isDebug ? 'demo-interstitial-yandex' : ''),
      enabled: releaseId.isNotEmpty || isDebug,
    );
  }
}

abstract interface class LoadedInterstitialAd {
  Future<void> show({
    required void Function() onShown,
    required void Function() onClicked,
  });
  Future<void> destroy();
}

abstract interface class InterstitialAdDriver {
  Future<void> initialize();
  Future<LoadedInterstitialAd?> load(String adUnitId);
}

abstract interface class AdsFrequencyStore {
  Future<int?> readInt(String key);
  Future<void> writeInt(String key, int value);
}

class SharedPreferencesAdsFrequencyStore implements AdsFrequencyStore {
  Future<SharedPreferences> get _preferences => SharedPreferences.getInstance();

  @override
  Future<int?> readInt(String key) async => (await _preferences).getInt(key);

  @override
  Future<void> writeInt(String key, int value) async {
    await (await _preferences).setInt(key, value);
  }
}

class YandexInterstitialDriver implements InterstitialAdDriver {
  @override
  Future<void> initialize() => YandexAds.initialize();

  @override
  Future<LoadedInterstitialAd?> load(String adUnitId) async {
    final ad = await InterstitialAdLoader().loadAd(
      adRequest: AdRequest(adUnitId: adUnitId),
    );
    return _YandexLoadedAd(ad);
  }
}

class _YandexLoadedAd implements LoadedInterstitialAd {
  _YandexLoadedAd(this.ad);
  final InterstitialAd ad;
  static const _beforeShownTimeout = Duration(seconds: 20);

  @override
  Future<void> show({
    required void Function() onShown,
    required void Function() onClicked,
  }) async {
    final finished = Completer<void>();
    var failedToShow = false;
    var didShow = false;
    Timer? beforeShownTimer;
    await ad
        .setAdEventListener(
          eventListener: InterstitialAdEventListener(
            onAdShown: () {
              didShow = true;
              beforeShownTimer?.cancel();
              onShown();
            },
            onAdClicked: onClicked,
            onAdDismissed: () {
              if (!finished.isCompleted) finished.complete();
            },
            onAdFailedToShow: (_) {
              failedToShow = true;
              if (!finished.isCompleted) {
                finished.complete();
              }
            },
          ),
        )
        .timeout(_beforeShownTimeout);
    // The SDK does not expose a close callback future. Fail open only while
    // it has not confirmed onAdShown; once visible, wait for dismissal.
    final noShowTimeout = Completer<void>();
    if (!didShow) {
      beforeShownTimer = Timer(_beforeShownTimeout, () {
        if (!didShow && !noShowTimeout.isCompleted) {
          noShowTimeout.completeError(
            TimeoutException('interstitial was not shown'),
          );
        }
      });
    }
    final display = () async {
      await ad.show();
      await finished.future;
    }();
    try {
      await Future.any([display, noShowTimeout.future]);
    } finally {
      beforeShownTimer?.cancel();
    }
    if (failedToShow) throw StateError('ad failed to show');
  }

  @override
  Future<void> destroy() => ad.destroy();
}

class ReferenceAds {
  static bool _nativeExternalFlowPending = false;

  /// Marks a native-ad click that may return from a browser or store later.
  static void markNativeExternalFlow() {
    _nativeExternalFlowPending = true;
  }

  /// Consumes the native-ad return marker at the app lifecycle resume gate.
  static bool consumeNativeExternalFlow() {
    final pending = _nativeExternalFlowPending;
    _nativeExternalFlowPending = false;
    return pending;
  }

  ReferenceAds({
    required this.config,
    required this.driver,
    AdsFrequencyStore? frequencyStore,
    DateTime Function()? clock,
  }) : frequencyStore = frequencyStore ?? SharedPreferencesAdsFrequencyStore(),
       clock = clock ?? DateTime.now;

  final ReferenceAdsConfig config;
  final InterstitialAdDriver driver;
  final AdsFrequencyStore frequencyStore;
  final DateTime Function() clock;
  final Map<ReferenceAdScene, Future<void>> _runs = {};
  Future<void>? _showing;
  Future<void>? _loading;
  LoadedInterstitialAd? _preloaded;
  bool _initialized = false;

  /// Whether a full-screen ad is currently awaiting dismissal.
  bool get isShowing => _showing != null;

  Future<void> preload() {
    if (!config.enabled || config.adFree || config.adUnitId.isEmpty) {
      return Future<void>.value();
    }
    if (_preloaded != null) return Future<void>.value();
    final active = _loading;
    if (active != null) return active;
    final future = _loadIntoCache();
    _loading = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_loading, future)) _loading = null;
      }),
    );
    return future;
  }

  Future<void> _loadIntoCache() async {
    if (!_initialized) {
      _log(null, 'init');
      try {
        await driver.initialize().timeout(config.loadTimeout);
        _initialized = true;
      } on TimeoutException {
        _log(null, 'init timeout');
        return;
      } catch (_) {
        _log(null, 'init error');
        return;
      }
    }

    _log(null, 'load');
    LoadedInterstitialAd? ad;
    Future<LoadedInterstitialAd?>? loadFuture;
    try {
      final pendingLoad = driver.load(config.adUnitId);
      loadFuture = pendingLoad;
      ad = await pendingLoad.timeout(config.loadTimeout);
    } on TimeoutException {
      _log(null, 'load timeout');
      final pendingLoad = loadFuture;
      if (pendingLoad != null) {
        unawaited(
          pendingLoad.then((lateAd) async {
            if (lateAd != null) await _destroy(lateAd);
          }, onError: (Object _) {}),
        );
      }
      return;
    } catch (error) {
      _log(null, _loadErrorEvent(error));
      return;
    }
    if (ad == null) {
      _log(null, 'load no_fill');
      return;
    }
    _preloaded = ad;
    _log(null, 'load ready');
  }

  Future<void> run(ReferenceAdScene scene, Future<void> Function() action) {
    final existing = _runs[scene];
    if (existing != null) return existing;

    final completer = Completer<void>();
    final future = completer.future;
    _runs[scene] = future;
    unawaited(() async {
      try {
        await _show(scene);
        await action();
        completer.complete();
      } catch (error, stack) {
        completer.completeError(error, stack);
      } finally {
        if (identical(_runs[scene], future)) _runs.remove(scene);
      }
    }());
    return future;
  }

  Future<void> show(ReferenceAdScene scene) => _show(scene);

  Future<void> _show(ReferenceAdScene scene) async {
    if (!config.enabled ||
        config.adFree ||
        config.adUnitId.isEmpty ||
        !config.enabledScenes.contains(scene)) {
      return;
    }
    if (_showing != null) return;
    final ad = _preloaded;
    if (ad == null) {
      unawaited(preload());
      return;
    }

    final completer = Completer<void>();
    final active = completer.future;
    _showing = active;
    final blockReason = await _frequencyBlockReason();
    if (blockReason != null) {
      _log(scene, 'frequency $blockReason');
      if (blockReason == 'daily_click_limit') {
        _preloaded = null;
        await _destroy(ad);
      }
      if (!completer.isCompleted) completer.complete();
      if (identical(_showing, active)) _showing = null;
      return;
    }
    _preloaded = null;
    Future<void>? shownWrite;
    var clickWrites = Future<void>.value();
    try {
      _log(scene, 'show');
      try {
        await ad.show(
          onShown: () {
            // Captured by the SDK wrapper's pre-show guard.
            shownWrite ??= _recordShown();
          },
          onClicked: () {
            clickWrites = clickWrites.then((_) => _recordClick());
          },
        );
      } on TimeoutException {
        _log(scene, 'show timeout');
      } catch (_) {
        _log(scene, 'show error');
      }
      await shownWrite;
      await clickWrites;
      _log(scene, 'dismiss');
    } finally {
      await _destroy(ad);
      if (!completer.isCompleted) completer.complete();
      if (identical(_showing, active)) _showing = null;
      unawaited(preload());
    }
  }

  String get _frequencyPrefix =>
      '${_safeUnit(config.frequencyTypeName)}_${_safeUnit(config.adUnitId)}';

  Future<String?> _frequencyBlockReason() async {
    try {
      final now = clock();
      final lastShownMs = await frequencyStore.readInt(
        'ad_last_show_$_frequencyPrefix',
      );
      if (config.showInterval > Duration.zero &&
          lastShownMs != null &&
          now.isBefore(
            DateTime.fromMillisecondsSinceEpoch(
              lastShownMs,
            ).add(config.showInterval),
          )) {
        return 'interval';
      }
      final clicks =
          await frequencyStore.readInt(
            'ad_click_${_dayKey(now)}_${_safeUnit(config.adUnitId)}',
          ) ??
          0;
      if (config.dailyClickLimit > 0 && clicks >= config.dailyClickLimit) {
        return 'daily_click_limit';
      }
      return null;
    } catch (_) {
      return 'storage_error';
    }
  }

  Future<void> _recordShown() async {
    try {
      await frequencyStore.writeInt(
        'ad_last_show_$_frequencyPrefix',
        clock().millisecondsSinceEpoch,
      );
    } catch (_) {
      _log(null, 'frequency_store_error');
    }
  }

  Future<void> _recordClick() async {
    try {
      final key = 'ad_click_${_dayKey(clock())}_${_safeUnit(config.adUnitId)}';
      final count = await frequencyStore.readInt(key) ?? 0;
      await frequencyStore.writeInt(key, count + 1);
      _log(null, 'ad clicked');
    } catch (_) {
      _log(null, 'frequency_store_error');
    }
  }

  String _dayKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}${value.month.toString().padLeft(2, '0')}${value.day.toString().padLeft(2, '0')}';

  String _safeUnit(String value) =>
      value.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');

  Future<void> _destroy(LoadedInterstitialAd ad) async {
    try {
      await ad.destroy().timeout(const Duration(seconds: 2));
    } catch (_) {
      _log(null, 'destroy timeout/error');
    }
  }

  void _log(ReferenceAdScene? scene, String event) {
    if (kDebugMode) {
      debugPrint('[ReferenceAds] ${scene?.key ?? 'sdk'} $event');
    }
  }

  String _loadErrorEvent(Object error) {
    if (error is AdRequestError) {
      return 'load error code=${error.code}';
    }
    return 'load error ${error.runtimeType}';
  }
}
