/*
 * This file is a part of the Yandex Advertising Network
 *
 * Version for Flutter (C) 2026 YANDEX
 *
 * You may not use this file except in compliance with the License.
 * You may obtain a copy of the License at https://legal.yandex.com/partner_ch/
 */

part of 'mobile_ads.dart';

/// Controls initial audio for native video ads, including banner video on iOS.
///
/// Use [YandexAds.adVolumeController] to access it. The SDK applies the settings
/// when it prepares new playback. The creative supplies the initial settings
/// until a setter is called. Playback controls can override these settings.
///
/// In-Stream, HTML/MRAID and mediated ads are outside the scope of this API.
class AdVolumeController {
  const AdVolumeController._();

  /// Mutes or unmutes ads without changing the saved volume.
  ///
  /// Explicitly passing false selects the publisher volume, or 1.0 if unset.
  Future<void> setMuted(bool muted) async {
    await YandexAds._channel.invokeMethod<void>('setAdMuted', muted);
  }

  /// Sets volume from 0.0 (silence) to 1.0 (full volume), preserving mute.
  ///
  /// The native SDK overrides the creative's initial volume with this value.
  /// It clamps values to this range and ignores NaN.
  Future<void> setVolume(double volume) async {
    await YandexAds._channel.invokeMethod<void>('setAdVolume', volume);
  }
}
