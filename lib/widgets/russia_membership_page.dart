import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/russia_payments.dart';
import '../theme/app_theme.dart';
import 'subscription_action_button.dart';

class RussiaMembershipPage extends StatefulWidget {
  const RussiaMembershipPage({
    super.key,
    required this.payments,
    required this.hasMembership,
    required this.onBack,
    required this.onRefreshEntitlement,
    this.onExternalFlowChanged,
    this.onOrders,
    this.onPrivacy,
    this.onTerms,
  });

  final RussiaPayments? payments;
  final bool hasMembership;
  final VoidCallback onBack;
  final Future<void> Function() onRefreshEntitlement;
  final ValueChanged<bool>? onExternalFlowChanged;
  final VoidCallback? onOrders;
  final VoidCallback? onPrivacy;
  final VoidCallback? onTerms;

  @override
  State<RussiaMembershipPage> createState() => _RussiaMembershipPageState();
}

class _RussiaMembershipPageState extends State<RussiaMembershipPage>
    with WidgetsBindingObserver {
  List<RussiaPaymentProduct> _products = const [];
  List<RussiaPaymentOrder> _orders = const [];
  String? _catalogError;
  String? _entitlementError;
  String? _actionError;
  bool _loading = false;
  bool _ordersReady = true;
  bool _ordersLoadFailed = false;
  Completer<void>? _ordersWaiter;
  Future<void> _ordersLoad = Future<void>.value();
  final Set<String> _busyProducts = {};
  int _refreshGeneration = 0;
  Timer? _pendingPollTimer;
  int _pendingPollsRemaining = 0;
  bool _awaitingBrowserReturn = false;
  String? _selectedProductId;
  String? _selectedPayWay;

  RussiaPaymentProduct? get _selectedProduct {
    for (final product in _products) {
      if (product.id == _selectedProductId &&
          (_selectedPayWay == null || product.payWay == _selectedPayWay)) {
        return product;
      }
    }
    for (final product in _products) {
      if (_selectedPayWay == null || product.payWay == _selectedPayWay) {
        return product;
      }
    }
    return _products.isEmpty ? null : _products.first;
  }

  void _setProducts(List<RussiaPaymentProduct> products) {
    _products = products;
    if (!products.any((product) => product.payWay == _selectedPayWay)) {
      _selectedPayWay = products.isEmpty ? null : products.first.payWay;
    }
    if (!products.any((product) => product.id == _selectedProductId)) {
      _selectedProductId = _selectedProduct?.id;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pendingPollTimer?.cancel();
    _completeOrdersWaiter();
    super.dispose();
  }

  void _completeOrdersWaiter([Completer<void>? waiter]) {
    final target = waiter ?? _ordersWaiter;
    if (target != null && !target.isCompleted) target.complete();
  }

  @override
  void didUpdateWidget(covariant RussiaMembershipPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payments == null && widget.payments != null) {
      unawaited(_refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
      if (_awaitingBrowserReturn) {
        _awaitingBrowserReturn = false;
        _pendingPollsRemaining = 5;
        _schedulePendingPoll(const Duration(seconds: 3));
      }
    }
  }

  Future<void> _refresh() async {
    final generation = ++_refreshGeneration;
    _completeOrdersWaiter();
    final ordersWaiter = Completer<void>();
    _ordersWaiter = ordersWaiter;
    _ordersLoad = ordersWaiter.future;
    _ordersReady = false;
    _ordersLoadFailed = false;
    if (widget.payments == null) {
      try {
        await widget.onRefreshEntitlement();
      } catch (error) {
        if (mounted && generation == _refreshGeneration) {
          setState(() => _entitlementError = _errorText(error));
        }
      }
      if (!mounted || generation != _refreshGeneration) return;
    }
    final service = widget.payments;
    if (service == null) {
      if (mounted && generation == _refreshGeneration) {
        setState(() {
          _catalogError = 'Сервис оплаты ещё загружается.';
          _ordersReady = true;
        });
      }
      _completeOrdersWaiter(ordersWaiter);
      return;
    }
    if (!mounted) return;
    setState(() {
      _loading = true;
      _catalogError = null;
      _entitlementError = null;
    });
    final catalog = service
        .fetchProducts()
        .then<void>((items) {
          if (mounted && generation == _refreshGeneration) {
            setState(() => _setProducts(items));
          }
        })
        .catchError((Object error) {
          if (mounted && generation == _refreshGeneration) {
            setState(() => _catalogError = _errorText(error));
          }
        });
    unawaited(
      service
          .fetchOrders()
          .then<void>((items) {
            if (mounted && generation == _refreshGeneration) {
              setState(() {
                _orders = items;
                _ordersReady = true;
              });
            }
            _completeOrdersWaiter(ordersWaiter);
          })
          .catchError((Object error) {
            if (mounted && generation == _refreshGeneration) {
              setState(() {
                _ordersLoadFailed = true;
                _ordersReady = true;
              });
            }
            _completeOrdersWaiter(ordersWaiter);
          }),
    );
    final entitlement = widget.onRefreshEntitlement().catchError((
      Object error,
    ) {
      if (mounted && generation == _refreshGeneration) {
        setState(() => _entitlementError = _errorText(error));
      }
    });
    unawaited(entitlement);
    await catalog;
    if (mounted && generation == _refreshGeneration) {
      setState(() => _loading = false);
    }
  }

  void _schedulePendingPoll(Duration delay) {
    _pendingPollTimer?.cancel();
    if (!mounted || _pendingPollsRemaining <= 0) {
      return;
    }
    _pendingPollTimer = Timer(delay, () async {
      if (!mounted) return;
      _pendingPollsRemaining--;
      await _refresh();
      if (_pendingPollsRemaining > 0) {
        _schedulePendingPoll(const Duration(seconds: 3));
      }
    });
  }

  String _errorText(Object error) => error is RussiaPaymentException
      ? error.message
      : 'Не удалось связаться с сервером. Проверьте подключение и повторите попытку.';

  Future<String> _purchaseId(
    String productId, {
    bool newAttempt = false,
  }) async {
    while (true) {
      if (!mounted) {
        throw const RussiaPaymentException('Страница оплаты закрыта.');
      }
      final generation = _refreshGeneration;
      while (!_ordersReady) {
        if (!mounted) {
          throw const RussiaPaymentException('Страница оплаты закрыта.');
        }
        await _ordersLoad;
      }
      if (_ordersLoadFailed) {
        throw const RussiaPaymentException(
          'Не удалось проверить предыдущие заказы. Обновите страницу и повторите попытку.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) {
        throw const RussiaPaymentException('Страница оплаты закрыта.');
      }
      final key = 'ru_purchase_attempt_$productId';
      final existing = prefs.getString(key);
      final service = widget.payments;
      final requestId = existing == null || service == null
          ? null
          : await service.requestIdForPurchase(existing);
      if (!mounted) {
        throw const RussiaPaymentException('Страница оплаты закрыта.');
      }
      if (generation != _refreshGeneration || !_ordersReady) continue;
      final settledCurrentAttempt =
          requestId != null &&
          _orders.any(
            (order) =>
                order.productId == productId &&
                order.paymentRequestId == requestId &&
                (order.isConfirmedPaidOrder || order.refundStatus == 'success'),
          );
      final shouldRotate =
          newAttempt && (existing == null || settledCurrentAttempt);
      if (existing != null &&
          !shouldRotate &&
          RegExp(r'^[A-Za-z0-9_-]{8,128}$').hasMatch(existing)) {
        return existing;
      }
      final id =
          '${DateTime.now().microsecondsSinceEpoch}${Random.secure().nextInt(100000).toString().padLeft(5, '0')}';
      if (!await prefs.setString(key, id)) {
        throw const RussiaPaymentException(
          'Не удалось сохранить попытку оплаты.',
        );
      }
      if (!mounted) {
        throw const RussiaPaymentException('Страница оплаты закрыта.');
      }
      if (generation != _refreshGeneration || !_ordersReady) continue;
      return id;
    }
  }

  Future<void> _buy(
    RussiaPaymentProduct product, {
    bool newAttempt = false,
  }) async {
    final service = widget.payments;
    if (service == null || _busyProducts.contains(product.id)) return;
    setState(() {
      _busyProducts.add(product.id);
      _actionError = null;
    });
    widget.onExternalFlowChanged?.call(true);
    try {
      final uri = await service.createCheckout(
        product,
        purchaseId: await _purchaseId(product.id, newAttempt: newAttempt),
      );
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw const RussiaPaymentException(
          'Не удалось открыть страницу оплаты.',
        );
      }
      _awaitingBrowserReturn = true;
    } catch (error) {
      if (mounted) setState(() => _actionError = _errorText(error));
    } finally {
      widget.onExternalFlowChanged?.call(false);
      if (mounted) setState(() => _busyProducts.remove(product.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.page,
      appBar: AppBar(
        title: const Text('Подписка Pro'),
        leading: IconButton(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          if (widget.onOrders != null)
            IconButton(
              tooltip: 'История заказов',
              onPressed: widget.onOrders,
              icon: const Icon(Icons.receipt_long_outlined),
            ),
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(
              widget.hasMembership ? 'Подписка активна' : 'Преимущества Pro',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Сравните возможности Free и Pro',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.muted),
            ),
            if (_entitlementError != null) ...[
              const SizedBox(height: 8),
              _ErrorLine(message: _entitlementError!, onRetry: _refresh),
            ],
            const SizedBox(height: 18),
            RussiaMembershipFeatureTable(accent: colors.accent),
            if (_actionError != null) ...[
              const SizedBox(height: 8),
              _ErrorLine(message: _actionError!, onRetry: _refresh),
            ],
          ],
        ),
      ),
      bottomNavigationBar: _checkoutBar(context),
    );
  }

  Widget _checkoutBar(BuildContext context) {
    final colors = AppColors.of(context);
    final product = _selectedProduct;
    final payWays = _products.map((item) => item.payWay).toSet().toList();
    final plans = _products
        .where(
          (item) => _selectedPayWay == null || item.payWay == _selectedPayWay,
        )
        .toList();
    final selectedSettled =
        product != null &&
        _orders.any(
          (order) =>
              order.productId == product.id &&
              (order.isConfirmedPaidOrder || order.refundStatus == 'success'),
        );
    final maxHeight = MediaQuery.sizeOf(context).height * .58;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Тарифы', style: Theme.of(context).textTheme.titleSmall),
                if (_loading && _products.isEmpty)
                  const LinearProgressIndicator(minHeight: 2),
                if (_catalogError != null)
                  _ErrorLine(message: _catalogError!, onRetry: _refresh),
                if (payWays.length > 1) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final way in payWays)
                        ChoiceChip(
                          label: Text(_payWayLabel(way)),
                          selected: _selectedPayWay == way,
                          onSelected: (_) => setState(() {
                            _selectedPayWay = way;
                            _selectedProductId = _products
                                .where((item) => item.payWay == way)
                                .firstOrNull
                                ?.id;
                          }),
                        ),
                    ],
                  ),
                ],
                if (plans.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  for (final option in plans)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() {
                            _selectedProductId = option.id;
                          }),
                          child: Semantics(
                            button: true,
                            selected: product?.id == option.id,
                            label:
                                'Pro · ${option.entitlementDays} дней · ${option.formattedPrice}',
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 58),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: product?.id == option.id
                                      ? colors.accent
                                      : colors.border,
                                  width: product?.id == option.id ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    product?.id == option.id
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    color: product?.id == option.id
                                        ? colors.accent
                                        : colors.muted,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Pro · ${option.entitlementDays} дней',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    option.formattedPrice,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.credit_card_outlined, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        product == null
                            ? 'Способ оплаты появится после загрузки тарифов'
                            : 'Оплата: ${_payWayLabel(product.payWay)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (product != null)
                      Text(
                        product.formattedPrice,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SubscriptionActionButton(
                    onPressed:
                        product == null || _busyProducts.contains(product.id)
                        ? null
                        : () => _buy(product, newAttempt: selectedSettled),
                    child: _busyProducts.contains(product?.id)
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xffe0e5e9)
                                  : null,
                            ),
                          )
                        : Text(selectedSettled ? 'Купить снова' : 'Продолжить'),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton(
                        onPressed: widget.onPrivacy,
                        style: TextButton.styleFrom(
                          foregroundColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? colors.accent
                              : null,
                        ),
                        child: const Text('Политика конфиденциальности'),
                      ),
                      Text(' · ', style: TextStyle(color: colors.muted)),
                      TextButton(
                        onPressed: widget.onTerms,
                        style: TextButton.styleFrom(
                          foregroundColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? colors.accent
                              : null,
                        ),
                        child: const Text('Условия использования'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _payWayLabel(String way) {
    switch (way.toLowerCase()) {
      case 'card':
        return 'Банковская карта';
      case 'sbp':
        return 'СБП';
      default:
        return way.toUpperCase();
    }
  }
}

class RussiaMembershipFeatureTable extends StatelessWidget {
  const RussiaMembershipFeatureTable({super.key, required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    const features = [
      '100% без рекламы',
      'Без ограничения времени подключения',
      'Высокая скорость',
      'Доступ к узлам Pro',
      'Безопасный просмотр',
      'Раздельное туннелирование',
    ];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          Container(
            color: Theme.of(context).brightness == Brightness.dark
                ? colors.primary
                : accent,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: const Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'Преимущества',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Text('Free', style: TextStyle(color: Colors.white)),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      'Pro',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < features.length; i++)
            Container(
              key: ValueKey('membership-feature-row-$i'),
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      features[i],
                      style: TextStyle(color: colors.ink),
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Icon(Icons.remove, size: 18, color: Colors.grey),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Icon(Icons.check_circle, size: 19, color: accent),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
      IconButton(
        tooltip: 'Повторить',
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
      ),
    ],
  );
}
