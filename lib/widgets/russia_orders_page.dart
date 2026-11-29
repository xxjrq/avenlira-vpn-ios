import 'package:flutter/material.dart';

import '../services/russia_payments.dart';
import '../theme/app_theme.dart';
import 'support_center_page.dart';

class RussiaOrdersPage extends StatefulWidget {
  const RussiaOrdersPage({
    super.key,
    required this.payments,
    required this.onBack,
    required this.onCreateTicket,
  });

  final RussiaPayments? payments;
  final VoidCallback onBack;
  final ValueChanged<RussiaSupportOrderDraft> onCreateTicket;

  @override
  State<RussiaOrdersPage> createState() => _RussiaOrdersPageState();
}

class _RussiaOrdersPageState extends State<RussiaOrdersPage> {
  List<RussiaPaymentOrder> _orders = const [];
  bool _loading = false;
  bool _ordersLoaded = false;
  String? _error;
  final Set<String> _busyRefunds = {};
  final Set<String> _confirmingRefunds = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant RussiaOrdersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payments == null && widget.payments != null) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final service = widget.payments;
    if (service == null) {
      setState(() {
        _loading = false;
        _error = 'Сервис оплаты ещё загружается.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await service.fetchOrders();
      if (mounted) {
        setState(() {
          _orders = orders;
          _ordersLoaded = true;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _errorText(Object error) => error is RussiaPaymentException
      ? error.message
      : 'Не удалось связаться с сервером. Проверьте подключение и повторите попытку.';

  Future<void> _refund(RussiaPaymentOrder order) async {
    final requestId = order.paymentRequestId;
    if (_busyRefunds.contains(requestId) ||
        _confirmingRefunds.contains(requestId)) {
      return;
    }
    setState(() => _confirmingRefunds.add(requestId));
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Запросить возврат?'),
          content: const Text('Запрос будет отправлен продавцу для обработки.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Запросить'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _confirmingRefunds.remove(requestId));
    }
    if (!mounted || confirmed != true || !_ordersLoaded) return;
    final service = widget.payments;
    final currentOrder = _orders
        .where((candidate) => candidate.paymentRequestId == requestId)
        .firstOrNull;
    if (service == null || currentOrder?.allowsRefund != true) return;
    if (_busyRefunds.contains(requestId)) return;
    setState(() => _busyRefunds.add(requestId));
    try {
      await service.requestRefund(requestId);
      if (!mounted) return;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _busyRefunds.remove(requestId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.page,
      appBar: AppBar(
        title: const Text('История заказов'),
        leading: IconButton(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_loading && _orders.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Повторить',
                    onPressed: _loading ? null : _refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            if (!_loading && _orders.isEmpty && _error == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text('Заказов пока нет.'),
              ),
            for (final order in _orders)
              Card(
                margin: const EdgeInsets.only(top: 8),
                color: colors.surface,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pro · ${order.entitlementDays} дней',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${order.amount.toStringAsFixed(2)} ${order.currencyCode}',
                      ),
                      const SizedBox(height: 2),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: _statusColor(
                            context,
                            order,
                          ).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: _statusColor(
                              context,
                              order,
                            ).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            'Статус: ${_status(order)}',
                            style: TextStyle(
                              color: _statusColor(context, order),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (_statusDetail(order) != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          _statusDetail(order)!,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        order.merchantOrderId,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: colors.muted),
                      ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: () => widget.onCreateTicket(
                              RussiaSupportOrderDraft(
                                merchantOrderId: order.merchantOrderId,
                                productId: order.productId,
                                amount: order.amount,
                                currencyCode: order.currencyCode,
                                status: order.status,
                              ),
                            ),
                            icon: const Icon(Icons.support_agent_outlined),
                            label: const Text('Помощь по заказу'),
                          ),
                          TextButton.icon(
                            onPressed:
                                order.allowsRefund &&
                                    _ordersLoaded &&
                                    !_busyRefunds.contains(
                                      order.paymentRequestId,
                                    ) &&
                                    !_confirmingRefunds.contains(
                                      order.paymentRequestId,
                                    )
                                ? () => _refund(order)
                                : null,
                            icon: _busyRefunds.contains(order.paymentRequestId)
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.undo),
                            label: Text(
                              order.allowsRefund
                                  ? 'Запросить возврат'
                                  : 'Возврат недоступен',
                            ),
                          ),
                          if (order.status == 'success' &&
                              !order.allowsRefund &&
                              order.refundStatus == null)
                            TextButton(
                              onPressed: () => _showOrderDetails(order),
                              child: const Text('Подробнее'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _status(RussiaPaymentOrder order) {
    if (order.refundStatus != null) {
      switch (order.refundStatus) {
        case 'creating':
        case 'pending':
          return 'Возврат обрабатывается';
        case 'success':
          return 'Возврат выполнен';
        case 'fail':
          return 'Возврат не выполнен';
        case 'create_failed':
        default:
          return 'Статус возврата уточняется';
      }
    }
    switch (order.status) {
      case 'success':
        return order.isConfirmedPaidOrder
            ? 'Оплачен'
            : 'Оплата не подтверждена';
      case 'refunded':
        return 'Возврат выполнен';
      case 'creating':
      case 'pending':
        return 'Ожидает оплаты';
      case 'failed':
      case 'fail':
        return 'Оплата не выполнена';
      case 'create_failed':
      default:
        return 'Статус заказа уточняется';
    }
  }

  String? _statusDetail(RussiaPaymentOrder order) {
    if (order.refundStatus == 'success' ||
        (order.refundStatus == null && order.status == 'refunded')) {
      return null;
    }
    if (order.refundStatus == 'creating' || order.refundStatus == 'pending') {
      return 'Запрос на возврат принят и ожидает обработки.';
    }
    if (order.refundStatus == 'fail' ||
        order.refundStatus == 'create_failed' ||
        (order.refundStatus != null && order.refundStatus != 'success')) {
      return 'Проверьте детали заказа или обратитесь в поддержку.';
    }
    if (order.status == 'success' && !order.allowsRefund) {
      return 'Возврат для этого заказа недоступен.';
    }
    if (order.refundStatus == null && order.status != 'success') {
      return 'Возврат можно запросить только для оплаченного заказа.';
    }
    if (order.status == 'create_failed' ||
        (!const {
          'success',
          'refunded',
          'creating',
          'pending',
          'failed',
          'fail',
        }.contains(order.status))) {
      return 'Текущий статус требует проверки.';
    }
    return null;
  }

  Color _statusColor(BuildContext context, RussiaPaymentOrder order) {
    final colors = AppColors.of(context);
    if (order.refundStatus == 'success' ||
        (order.refundStatus == null && order.status == 'refunded')) {
      return colors.success;
    }
    if (order.refundStatus == 'fail' ||
        order.refundStatus == 'create_failed' ||
        order.status == 'failed' ||
        order.status == 'fail') {
      return Theme.of(context).colorScheme.error;
    }
    if (order.refundStatus != null ||
        order.status == 'create_failed' ||
        !const {
          'success',
          'refunded',
          'creating',
          'pending',
          'failed',
          'fail',
        }.contains(order.status)) {
      return colors.muted;
    }
    return colors.ink;
  }

  Future<void> _showOrderDetails(RussiaPaymentOrder order) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Детали заказа'),
        content: Text(
          'Заказ: ${order.merchantOrderId}\n'
          'Сумма: ${order.amount.toStringAsFixed(2)} ${order.currencyCode}\n'
          'Статус: ${_status(order)}\n'
          '${_statusDetail(order) ?? ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }
}
