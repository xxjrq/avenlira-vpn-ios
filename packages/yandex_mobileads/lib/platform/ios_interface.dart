/*
 * This file is a part of the Yandex Advertising Network
 *
 * Version for Flutter (C) 2023 YANDEX
 *
 * You may not use this file except in compliance with the License.
 * You may obtain a copy of the License at https://legal.yandex.com/partner_ch/
 */

part of '../mobile_ads.dart';

class _IosInterface implements _PlatformInterface {
  @override
  Widget buildBannerAd({
    required BannerAdSize adSize,
    required int id,
    required void Function(int id) onPlatformViewCreated,
  }) {
    return _IosBannerView(
      adSize: adSize,
      id: id,
      onPlatformViewCreated: onPlatformViewCreated,
    );
  }
}

class _IosBannerView extends StatefulWidget {
  final BannerAdSize adSize;
  final int id;
  final void Function(int id) onPlatformViewCreated;

  const _IosBannerView({
    required this.adSize,
    required this.id,
    required this.onPlatformViewCreated,
  });

  @override
  State<_IosBannerView> createState() => _IosBannerViewState();
}

class _IosBannerViewState extends State<_IosBannerView> {
  final _viewKey = GlobalKey();
  final _activePointers = <int>{};

  void _onDown(PointerDownEvent event) {
    final firstPointer = _activePointers.isEmpty;
    _activePointers.add(event.pointer);
    if (firstPointer) {
      unawaited(_acceptGesture());
    }
  }

  Future<void> _acceptGesture() async {
    RenderUiKitView? platformView;
    void visit(RenderObject node) {
      if (node is RenderUiKitView) {
        platformView ??= node;
        return;
      }
      node.visitChildren(visit);
    }

    final root = _viewKey.currentContext?.findRenderObject();
    if (root != null) visit(root);
    final render = platformView;
    if (render == null) return;
    try {
      await render.viewController.acceptGesture();
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'yandex_mobileads',
        context: ErrorDescription('while accepting a banner gesture'),
      ));
    }
  }

  void _onEnd(PointerEvent event) {
    _activePointers.remove(event.pointer);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onDown,
      onPointerUp: _onEnd,
      onPointerCancel: _onEnd,
      child: UiKitView(
        key: _viewKey,
        viewType: '<banner-ad>',
        layoutDirection: TextDirection.ltr,
        creationParams: {
          'id': widget.id,
          'width': widget.adSize.width,
          'height': widget.adSize.height,
          'type': widget.adSize._type.name,
        },
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{
          Factory<TapGestureRecognizer>(TapGestureRecognizer.new),
        },
        onPlatformViewCreated: widget.onPlatformViewCreated,
      ),
    );
  }
}
