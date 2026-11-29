import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

typedef SupportRequest = Future<http.Response> Function(http.Request request);

class SupportApiException implements Exception {
  const SupportApiException({
    required this.statusCode,
    required this.message,
    this.retryAfter,
  });

  final int statusCode;
  final String message;
  final Duration? retryAfter;

  bool get isSessionExpired => statusCode == 401;
  bool get isRateLimited => statusCode == 429;

  @override
  String toString() => 'SupportApiException($statusCode): $message';
}

class SupportStorageException implements Exception {
  const SupportStorageException();

  @override
  String toString() => 'Unable to access secure support storage.';
}

/// JSON API for customer support tickets. Session credentials are kept only in
/// secure storage and are never included in URLs or diagnostics.
class SupportApi {
  SupportApi({
    String baseUrl = 'https://api.pnsaer.cc',
    http.Client? client,
    FlutterSecureStorage? storage,
    this.request,
    this.requestTimeout = const Duration(seconds: 25),
  }) : _baseUri = _normalizeBaseUri(baseUrl),
       _client = client ?? http.Client(),
       _ownsClient = client == null,
       _storage = storage ?? _defaultStorage;

  static const _tokenKey = 'avenlira_support_token_v1';
  static const _invalidKey = 'avenlira_support_session_invalid_v1';
  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  final Uri _baseUri;
  final http.Client _client;
  final bool _ownsClient;
  final FlutterSecureStorage _storage;
  final SupportRequest? request;
  final Duration requestTimeout;
  String? _token;
  bool _sessionInvalid = false;
  Future<void>? _initializing;

  /// Loads the existing session or obtains and securely persists one.
  /// Concurrent callers share the same initialization request.
  Future<void> initialize() {
    if (_sessionInvalid) return Future.error(_sessionExpired());
    final pending = _initializing;
    if (pending != null) return pending;
    final future = _initialize();
    _initializing = future;
    return future.whenComplete(() {
      if (identical(_initializing, future)) _initializing = null;
    });
  }

  Future<void> _initialize() async {
    if (_sessionInvalid) throw _sessionExpired();
    if (_token != null) return;

    final String? invalidMarker;
    final String? savedToken;
    try {
      invalidMarker = await _storage.read(key: _invalidKey);
      savedToken = await _storage.read(key: _tokenKey);
    } on Object {
      throw const SupportStorageException();
    }
    if (invalidMarker == '1') {
      _sessionInvalid = true;
      throw _sessionExpired();
    }
    if (savedToken != null && savedToken.isNotEmpty) {
      _token = savedToken;
      return;
    }

    final data = await _sendJson(
      'POST',
      '/vpls/support/session',
      body: const {},
    );
    final token = data['supportToken'];
    if (token is! String || token.isEmpty) {
      throw const SupportApiException(
        statusCode: 502,
        message: 'The support service returned an invalid session.',
      );
    }
    try {
      // Do not use the new credential in memory unless persistence succeeded.
      await _storage.write(key: _tokenKey, value: token);
    } on Object {
      throw const SupportStorageException();
    }
    _token = token;
  }

  Future<Map<String, dynamic>> listTickets({
    String? status,
    int limit = 20,
    String? cursor,
  }) async {
    _validateLimit(limit);
    final query = <String, String>{'limit': '$limit'};
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
    return _sendJson('GET', '/vpls/support/tickets', query: query);
  }

  Future<Map<String, dynamic>> getTicket(
    String ticketId, {
    int limit = 20,
    String? cursor,
  }) async {
    _validateLimit(limit);
    final query = <String, String>{'limit': '$limit'};
    if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
    return _sendJson(
      'GET',
      '/vpls/support/tickets/${_segment(ticketId)}',
      query: query,
    );
  }

  Future<Map<String, dynamic>> createTicket({
    required String requestId,
    required String category,
    required String subject,
    required String message,
    String? merchantOrderId,
  }) {
    final body = <String, Object?>{
      'requestId': _required(requestId, 'requestId'),
      'category': _required(category, 'category'),
      'subject': _required(subject, 'subject'),
      'message': _required(message, 'message'),
      if (merchantOrderId != null && merchantOrderId.isNotEmpty)
        'merchantOrderId': merchantOrderId,
    };
    return _sendJson('POST', '/vpls/support/tickets', body: body);
  }

  Future<Map<String, dynamic>> replyTicket(
    String ticketId, {
    required String requestId,
    required String message,
  }) => _sendJson(
    'POST',
    '/vpls/support/tickets/${_segment(ticketId)}/messages',
    body: {
      'requestId': _required(requestId, 'requestId'),
      'message': _required(message, 'message'),
    },
  );

  Future<Map<String, dynamic>> markRead(
    String ticketId, {
    required int lastMessageId,
  }) => _sendJson(
    'POST',
    '/vpls/support/tickets/${_segment(ticketId)}/read',
    body: {'lastMessageId': lastMessageId},
  );

  Future<Map<String, dynamic>> ticketAction(
    String ticketId, {
    required String action,
  }) {
    if (action != 'close' && action != 'reopen') {
      throw ArgumentError.value(action, 'action', 'Must be close or reopen.');
    }
    return _sendJson(
      'POST',
      '/vpls/support/tickets/${_segment(ticketId)}/actions',
      body: {'action': action},
    );
  }

  Future<Map<String, dynamic>> assist({
    required String message,
    required String locale,
  }) => _sendJson(
    'POST',
    '/vpls/support/assist',
    body: {
      'message': _required(message, 'message'),
      'locale': _required(locale, 'locale'),
    },
  );

  Future<Map<String, dynamic>> getSupportRules() =>
      _sendJson('GET', '/vpls/support/rules');

  /// Generate an RFC 4122 version 4 UUID, optionally prefixed for diagnostics.
  static String generateRequestId({String prefix = ''}) {
    if (prefix.isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9_-]{1,32}$').hasMatch(prefix)) {
      throw ArgumentError.value(prefix, 'prefix');
    }
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final uuid =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return prefix.isEmpty ? uuid : '$prefix-$uuid';
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path, {
    Map<String, String> query = const {},
    Map<String, Object?>? body,
  }) async {
    final encodedBody = body == null ? null : utf8.encode(jsonEncode(body));
    if (encodedBody != null && encodedBody.length > 32 * 1024) {
      throw const SupportApiException(
        statusCode: 413,
        message: 'The support request is too large.',
      );
    }
    final authenticated = path != '/vpls/support/session';
    if (authenticated) await initialize();
    final uri = _baseUri
        .resolve(path)
        .replace(queryParameters: query.isEmpty ? null : query);
    final request = http.Request(method, uri)
      ..headers['Accept'] = 'application/json'
      ..headers['Content-Type'] = 'application/json; charset=utf-8';
    if (authenticated) request.headers['Authorization'] = 'Bearer $_token';
    if (encodedBody != null) request.bodyBytes = encodedBody;

    final http.Response response;
    try {
      response = this.request != null
          ? await this.request!(request).timeout(requestTimeout)
          : await http.Response.fromStream(
              await _client.send(request).timeout(requestTimeout),
            ).timeout(requestTimeout);
    } on Object {
      rethrow;
    }

    if (response.statusCode == 401 && authenticated) {
      await _markSessionInvalid();
    }
    final Object? decoded;
    try {
      decoded = response.bodyBytes.isEmpty
          ? <String, Object?>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on Object {
      throw SupportApiException(
        statusCode: response.statusCode,
        message: 'The support service returned an invalid response.',
        retryAfter: _retryAfter(response),
      );
    }
    final payload = decoded is Map<String, dynamic> ? decoded : null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SupportApiException(
        statusCode: response.statusCode,
        message: _errorMessage(payload),
        retryAfter: _retryAfter(response),
      );
    }
    if (payload == null || payload['code'] != 0 || payload['data'] is! Map) {
      throw SupportApiException(
        statusCode: response.statusCode,
        message: 'The support service returned an invalid response.',
      );
    }
    return Map<String, dynamic>.from(payload['data'] as Map);
  }

  Future<void> _markSessionInvalid() async {
    _sessionInvalid = true;
    _token = null;
    try {
      // Persist invalidation before deleting the token so a restart cannot
      // silently request a replacement credential.
      await _storage.write(key: _invalidKey, value: '1');
      await _storage.delete(key: _tokenKey);
    } on Object {
      // Fail closed in this process. If marker persistence failed, the old
      // token remains and will be rejected again rather than being renewed.
    }
  }

  SupportApiException _sessionExpired() => const SupportApiException(
    statusCode: 401,
    message: 'The support session has expired. Contact support for assistance.',
  );

  Future<void> close() async {
    if (_ownsClient) _client.close();
  }

  static Uri _normalizeBaseUri(String baseUrl) {
    final parsed = Uri.parse(baseUrl);
    final isLocalHttp =
        parsed.scheme == 'http' &&
        (parsed.host == 'localhost' || parsed.host == '127.0.0.1');
    if (parsed.scheme != 'https' && !isLocalHttp) {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'HTTPS is required.');
    }
    final path = parsed.path.endsWith('/') ? parsed.path : '${parsed.path}/';
    return parsed.replace(path: path, query: null, fragment: null);
  }

  static String _segment(String value) {
    if (value.trim().isEmpty) throw ArgumentError.value(value, 'ticketId');
    return Uri.encodeComponent(value);
  }

  static String _required(String value, String name) {
    if (value.trim().isEmpty) throw ArgumentError.value(value, name);
    return value;
  }

  static void _validateLimit(int limit) {
    if (limit < 1 || limit > 100) {
      throw RangeError.range(limit, 1, 100, 'limit');
    }
  }

  static Duration? _retryAfter(http.Response response) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return seconds == null
        ? null
        : Duration(seconds: seconds < 0 ? 0 : seconds);
  }

  static String _errorMessage(Map<String, dynamic>? payload) {
    final message = payload?['message'];
    return message is String && message.isNotEmpty
        ? message
        : 'The support request failed.';
  }
}
