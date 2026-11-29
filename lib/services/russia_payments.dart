import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

typedef RussiaPaymentResponse = ({
  int status,
  Map<String, String> headers,
  List<int> body,
});

typedef RussiaPaymentTransport =
    Future<RussiaPaymentResponse> Function(
      Uri uri,
      String method,
      Map<String, String> headers,
      List<int>? body,
    );

class RussiaPaymentException implements Exception {
  const RussiaPaymentException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class RussiaPaymentProduct {
  const RussiaPaymentProduct({
    required this.id,
    required this.name,
    required this.description,
    required this.amount,
    required this.currencyCode,
    required this.entitlementDays,
    required this.payWay,
  });

  final String id;
  final String name;
  final String description;
  final double amount;
  final String currencyCode;
  final int entitlementDays;
  final String payWay;

  String get formattedPrice =>
      '${amount.toStringAsFixed(2)} ${currencyCode == 'RUB' ? '₽' : currencyCode}';

  bool sameTerms(RussiaPaymentProduct other) =>
      id == other.id &&
      amount == other.amount &&
      currencyCode == other.currencyCode &&
      entitlementDays == other.entitlementDays &&
      payWay == other.payWay;

  static RussiaPaymentProduct parse(Map<String, dynamic> json) {
    final id = _string(json, 'productId');
    final name = _string(json, 'name');
    final amountText = _string(json, 'amount');
    final amount = double.tryParse(amountText);
    final currency = _string(json, 'currencyCode');
    final days = _integer(json, 'entitlementDays');
    final payWay = _string(json, 'payWay');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
        name.trim().isEmpty ||
        amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        !_validMoney(amountText) ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
        days <= 0 ||
        payWay.trim().isEmpty) {
      throw const FormatException('Invalid payment product');
    }
    return RussiaPaymentProduct(
      id: id,
      name: name,
      description: json['description'] is String
          ? json['description'] as String
          : '',
      amount: amount,
      currencyCode: currency,
      entitlementDays: days,
      payWay: payWay,
    );
  }
}

class RussiaPaymentOrder {
  const RussiaPaymentOrder({
    required this.paymentRequestId,
    required this.merchantOrderId,
    required this.productId,
    required this.entitlementDays,
    required this.amount,
    required this.currencyCode,
    required this.status,
    required this.createdAt,
    required this.paidAt,
    required this.canRefund,
    required this.refundStatus,
    required this.refundRequestedAt,
    required this.refundSucceededAt,
    required this.refundFailedAt,
  });

  final String paymentRequestId;
  final String merchantOrderId;
  final String productId;
  final int entitlementDays;
  final double amount;
  final String currencyCode;
  final String status;
  final int createdAt;
  final int? paidAt;
  final bool canRefund;
  final String? refundStatus;
  final int? refundRequestedAt;
  final int? refundSucceededAt;
  final int? refundFailedAt;

  bool get allowsRefund =>
      status == 'success' && canRefund && refundStatus == null;
  bool get isProcessing =>
      const {'creating', 'pending'}.contains(status) ||
      const {'creating', 'pending'}.contains(refundStatus);
  bool get isConfirmedPaidOrder => status == 'success' && paidAt != null;

  static RussiaPaymentOrder parse(Map<String, dynamic> json) {
    final amountText = _string(json, 'amount');
    final amount = double.tryParse(amountText);
    final refund = json['refund'];
    final refundMap = refund is Map<String, dynamic> ? refund : null;
    final rawRefundStatus = refundMap?['status'];
    final refundStatus = refund == null
        ? null
        : rawRefundStatus is String && rawRefundStatus.trim().isNotEmpty
        ? rawRefundStatus.trim()
        : 'unknown';
    final requestId = _string(json, 'paymentRequestId');
    final currency = _string(json, 'currencyCode');
    if (!_validRequestId(requestId) ||
        amount == null ||
        amount <= 0 ||
        !_validMoney(amountText) ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const FormatException('Invalid payment order');
    }
    return RussiaPaymentOrder(
      paymentRequestId: requestId,
      merchantOrderId: _string(json, 'merchantOrderId'),
      productId: _string(json, 'productId'),
      entitlementDays: _integer(json, 'entitlementDays'),
      amount: amount,
      currencyCode: currency,
      status: _string(json, 'status'),
      createdAt: _integer(json, 'createdAt'),
      paidAt: _nullableInteger(json['paidAt']),
      canRefund: json['canRefund'] == true,
      refundStatus: refundStatus,
      refundRequestedAt: _nullableInteger(refundMap?['requestedAt']),
      refundSucceededAt: _nullableInteger(refundMap?['succeededAt']),
      refundFailedAt: _nullableInteger(refundMap?['failedAt']),
    );
  }
}

class RussiaRefundRecord {
  const RussiaRefundRecord(this.status);
  final String status;
}

class RussiaVipEntitlement {
  const RussiaVipEntitlement({
    required this.vip,
    required this.expireAt,
    required this.serverTime,
    required this.trialExpireAt,
  });

  final bool vip;
  final int expireAt;
  final int serverTime;
  final int? trialExpireAt;
  int get vipRemainingSeconds => (expireAt - serverTime).clamp(0, 1 << 62);
  int get trialRemainingSeconds =>
      ((trialExpireAt ?? 0) - serverTime).clamp(0, 1 << 62);
  bool get hasVip => vip && vipRemainingSeconds > 0;
  bool get hasTrial => trialExpireAt != null && trialRemainingSeconds > 0;

  static RussiaVipEntitlement parse(Map<String, dynamic> json) {
    if (json['vip'] is! bool) throw const FormatException('Invalid VIP state');
    final serverTime = _integer(json, 'serverTime');
    final expireAt = _nullableInteger(json['vipExpireAt']) ?? 0;
    final trial = json.containsKey('trialExpireAt')
        ? _nullableInteger(json['trialExpireAt']) ?? 0
        : null;
    if (serverTime <= 0 || expireAt < 0 || (trial ?? 0) < 0) {
      throw const FormatException('Invalid entitlement timestamps');
    }
    return RussiaVipEntitlement(
      vip: json['vip'] as bool,
      expireAt: expireAt,
      serverTime: serverTime,
      trialExpireAt: trial,
    );
  }
}

abstract interface class PaymentAttemptStore {
  Future<Map<String, dynamic>?> read(String purchaseId);
  Future<void> write(String purchaseId, Map<String, dynamic> attempt);
}

class SharedPreferencesPaymentAttemptStore implements PaymentAttemptStore {
  static const _prefix = 'russia_payment_attempt_';

  @override
  Future<Map<String, dynamic>?> read(String purchaseId) async {
    final value = (await SharedPreferences.getInstance()).getString(
      '$_prefix$purchaseId',
    );
    if (value == null) return null;
    final decoded = jsonDecode(value);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid saved payment attempt');
    }
    return decoded;
  }

  @override
  Future<void> write(String purchaseId, Map<String, dynamic> attempt) async {
    final ok = await (await SharedPreferences.getInstance()).setString(
      '$_prefix$purchaseId',
      jsonEncode(attempt),
    );
    if (!ok) {
      throw const RussiaPaymentException('Could not save payment attempt');
    }
  }
}

class RussiaPayments {
  RussiaPayments({
    required this.andId,
    required this.appVersion,
    required this.packageName,
    PaymentAttemptStore? store,
    RussiaPaymentTransport? transport,
    Uri? baseUri,
    int Function()? nowSeconds,
    String Function()? requestId,
  }) : _store = store ?? SharedPreferencesPaymentAttemptStore(),
       _transport = transport ?? _sendHttp,
       _baseUri = _checkBaseUri(baseUri ?? defaultBaseUri),
       _nowSeconds = nowSeconds ?? _unixSeconds,
       _requestId = requestId ?? _nextRequestId;

  static final Uri defaultBaseUri = Uri.parse('https://api.pnsaer.cc');
  final String appVersion;
  final String packageName;
  final String Function() andId;
  final PaymentAttemptStore _store;
  final RussiaPaymentTransport _transport;
  final Uri _baseUri;
  final int Function() _nowSeconds;
  final String Function() _requestId;
  Future<void> _checkoutLock = Future<void>.value();

  Future<String?> requestIdForPurchase(String purchaseId) async {
    final saved = await _store.read(purchaseId);
    if (saved == null || saved['request'] is! Map) return null;
    final request = _asMap(saved['request']);
    final value = request['requestId'];
    return value is String && _validRequestId(value) ? value : null;
  }

  Future<List<RussiaPaymentProduct>> fetchProducts() async {
    final data = await _jsonRequest('GET', 'vpls/payments/products');
    if (data is! List) throw const FormatException('Missing payment products');
    final products = data
        .map((value) => RussiaPaymentProduct.parse(_asMap(value)))
        .toList(growable: false);
    if (products.any((product) => product.currencyCode != 'RUB')) {
      throw const FormatException('Russia payment products must use RUB');
    }
    if (products.map((product) => product.id).toSet().length !=
        products.length) {
      throw const FormatException('Duplicate payment products');
    }
    return products;
  }

  Future<Uri> createCheckout(
    RussiaPaymentProduct selected, {
    required String purchaseId,
  }) async {
    if (selected.currencyCode != 'RUB') {
      throw const RussiaPaymentException('Russia checkout must use RUB');
    }
    if (!RegExp(r'^[A-Za-z0-9_-]{8,128}$').hasMatch(purchaseId)) {
      throw ArgumentError.value(purchaseId, 'purchaseId');
    }
    final previous = _checkoutLock;
    final completer = Completer<void>();
    _checkoutLock = completer.future;
    await previous;
    try {
      final fresh = (await fetchProducts()).where(
        (item) => item.id == selected.id,
      );
      if (fresh.isEmpty || !selected.sameTerms(fresh.first)) {
        throw const RussiaPaymentException('Product terms changed');
      }
      final id = _identity();
      final saved = await _store.read(purchaseId);
      final attempt =
          saved ??
          <String, dynamic>{
            'backend': _baseUri.toString(),
            'product': _productSnapshot(selected),
            'request': {
              'requestId': _requestId(),
              'andId': id['andId'],
              'productId': selected.id,
              'timestamp': id['timestamp'],
              'appVer': appVersion,
              'pkgName': packageName,
            },
          };
      if (attempt['backend'] != _baseUri.toString() ||
          !selected.sameTerms(
            RussiaPaymentProduct.parse(_asMap(attempt['product'])),
          )) {
        throw const RussiaPaymentException(
          'Saved payment attempt does not match',
        );
      }
      final body = _asMap(attempt['request']);
      if (body['andId'] != id['andId'] ||
          body['productId'] != selected.id ||
          !_validRequestId(body['requestId'] as String? ?? '')) {
        throw const RussiaPaymentException('Saved payment identity changed');
      }
      body['timestamp'] = _nowSeconds();
      attempt['request'] = body;
      await _store.write(purchaseId, attempt);
      final response = await _transport(
        _uri('vpls/payments/russ-pay/redirect'),
        'POST',
        _headers(json: true),
        utf8.encode(jsonEncode(body)),
      );
      if (response.status != 301) {
        throw RussiaPaymentException(
          'Checkout rejected',
          statusCode: response.status,
        );
      }
      final location = _header(response.headers, 'location');
      if (location == null) throw const FormatException('Missing checkout URL');
      final checkout = Uri.parse(location);
      if (checkout.scheme != 'https' ||
          checkout.userInfo.isNotEmpty ||
          checkout.host.isEmpty) {
        throw const FormatException('Invalid checkout URL');
      }
      return checkout;
    } finally {
      completer.complete();
    }
  }

  Future<List<RussiaPaymentOrder>> fetchOrders() async {
    final data = await _postData('vpls/payments/orders', _identity());
    final orders = data['orders'];
    if (orders is! List) throw const FormatException('Missing payment orders');
    return orders
        .map((value) => RussiaPaymentOrder.parse(_asMap(value)))
        .toList(growable: false);
  }

  Future<RussiaRefundRecord> requestRefund(
    String paymentRequestId, {
    String? reason,
  }) async {
    if (!_validRequestId(paymentRequestId)) {
      throw ArgumentError.value(paymentRequestId, 'paymentRequestId');
    }
    final normalized = reason?.trim();
    if (normalized != null && utf8.encode(normalized).length > 255) {
      throw ArgumentError.value(reason, 'reason');
    }
    final body = _identity()..['paymentRequestId'] = paymentRequestId;
    if (normalized?.isNotEmpty == true) body['reason'] = normalized;
    final data = await _postData('vpls/payments/refund', body);
    return RussiaRefundRecord(_string(data, 'status'));
  }

  Future<RussiaVipEntitlement> fetchEntitlement({String? channel}) async {
    final body = _identity()
      ..['appVer'] = appVersion
      ..['pkgName'] = packageName;
    if (channel != null) body['channel'] = channel;
    final data = await _postData('vpls/payments/entitlement', body);
    return RussiaVipEntitlement.parse(data);
  }

  Map<String, dynamic> _identity() {
    final id = andId();
    if (id.length < 4 || id.length > 128) {
      throw const FormatException('Invalid device identity');
    }
    return {'andId': id, 'timestamp': _nowSeconds()};
  }

  Future<dynamic> _jsonRequest(
    String method,
    String path, [
    Object? body,
  ]) async {
    final response = await _transport(
      _uri(path),
      method,
      _headers(json: body != null),
      body == null ? null : utf8.encode(jsonEncode(body)),
    );
    if (response.status < 200 || response.status >= 300) {
      throw RussiaPaymentException(
        'Payment request failed',
        statusCode: response.status,
      );
    }
    final envelope = _decodeObject(response.body);
    if (envelope['code'] != 0) {
      throw RussiaPaymentException(
        'Payment service rejected request',
        statusCode: envelope['code'] is int ? envelope['code'] as int : null,
      );
    }
    if (!envelope.containsKey('data')) {
      throw const FormatException('Missing response data');
    }
    return envelope['data'];
  }

  Future<Map<String, dynamic>> _postData(
    String path,
    Map<String, dynamic> body,
  ) async {
    final value = await _jsonRequest('POST', path, body);
    return _asMap(value);
  }

  Uri _uri(String path) =>
      _baseUri.replace(path: '/$path', query: null, fragment: null);
  Map<String, String> _headers({required bool json}) => {
    'Accept': 'application/json',
    if (json) 'Content-Type': 'application/json',
  };

  static Uri _checkBaseUri(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(
        uri,
        'baseUri',
        'Must be a clean HTTPS base URL',
      );
    }
    return uri;
  }

  static Future<RussiaPaymentResponse> _sendHttp(
    Uri uri,
    String method,
    Map<String, String> headers,
    List<int>? body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      return await (() async {
        final request = await client.openUrl(method, uri);
        request.followRedirects = false;
        headers.forEach(request.headers.set);
        if (body != null) request.add(body);
        final response = await request.close();
        final bytes = <int>[];
        const maxResponseBytes = 1024 * 1024;
        await for (final chunk in response) {
          if (chunk.length > maxResponseBytes - bytes.length) {
            throw const FormatException('Payment response too large');
          }
          bytes.addAll(chunk);
        }
        final responseHeaders = <String, String>{};
        response.headers.forEach((name, values) {
          responseHeaders[name] = values.join(', ');
        });
        return (
          status: response.statusCode,
          headers: responseHeaders,
          body: bytes,
        );
      })().timeout(const Duration(seconds: 25));
    } finally {
      client.close(force: true);
    }
  }

  static Map<String, dynamic> _decodeObject(List<int> body) {
    final decoded = jsonDecode(utf8.decode(body));
    return _asMap(decoded);
  }

  static String? _header(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }
}

int _unixSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
String _nextRequestId() => 'payment-${DateTime.now().microsecondsSinceEpoch}';
Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.from(value);
  }
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  throw const FormatException('Expected object');
}

String _string(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  if (value is num) return value.toString();
  throw FormatException('Missing $key');
}

int _integer(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is String) return int.parse(value);
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw FormatException('Invalid $key');
}

int? _nullableInteger(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is String) return int.parse(value);
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw const FormatException('Invalid timestamp');
}

bool _validMoney(String value) =>
    RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(value);
bool _validRequestId(String value) =>
    RegExp(r'^[A-Za-z0-9_.:@-]{8,128}$').hasMatch(value);

Map<String, dynamic> _productSnapshot(RussiaPaymentProduct product) => {
  'productId': product.id,
  'name': product.name,
  'description': product.description,
  'amount': product.amount.toStringAsFixed(2),
  'currencyCode': product.currencyCode,
  'entitlementDays': product.entitlementDays,
  'payWay': product.payWay,
};
