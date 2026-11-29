import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../channel_config.dart';

const _baseUri = 'https://api.pnsaer.cc/vpls/';
const _logConfigDiagnostics = bool.fromEnvironment(
  'VPN_CONFIG_DIAGNOSTICS',
  defaultValue: false,
);

class AegisApiException implements Exception {
  const AegisApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AegisApi {
  static const defaultDailyFreeSeconds = 8 * 60 * 60;
  static const maxDailyFreeSeconds = 9223372036854;
  AegisApi({
    Future<({int status, List<int> body})> Function(Uri, List<int>)? send,
    Future<({String adId, String status})> Function()? loadAdvertisingId,
    this.vpnActive = false,
  }) : _send = send ?? _sendHttp,
       _loadAdvertisingId = loadAdvertisingId ?? _platformAdvertisingId;

  final Future<({int status, List<int> body})> Function(Uri, List<int>) _send;
  final Future<({String adId, String status})> Function() _loadAdvertisingId;
  bool vpnActive;
  static String get contextKey {
    final locale = PlatformDispatcher.instance.locale;
    final language = isRussiaChannel ? 'ru' : locale.languageCode.toLowerCase();
    return '${locale.countryCode?.trim().toUpperCase() ?? ''}|$language';
  }

  Future<String>? _identity;
  Future<Map<String, dynamic>>? _deviceInfo;
  Future<({String adId, String status})>? _advertisingId;
  DateTime? _advertisingIdLoadedAt;
  int _lastTime = 0;

  Future<Map<String, dynamic>> fetchConfig() =>
      _post('conf', const {'includeDailyFreeTime': true});
  Future<Map<String, dynamic>> fetchServers() => _post('list');
  Future<Map<String, dynamic>> fetchCertificate(int version) =>
      _post('cert', {'certVer': version});

  Future<String> getAndId() async {
    final prefs = await SharedPreferences.getInstance();
    return (_identity ??= _loadIdentity(prefs));
  }

  static int dailyFreeSecondsFromConfig(Map<String, dynamic> config) {
    if (config.containsKey('dailyFreeTime')) {
      final dailyFreeTime = config['dailyFreeTime'];
      if (dailyFreeTime is! Map || dailyFreeTime['enabled'] != true) {
        return defaultDailyFreeSeconds;
      }
      final seconds = dailyFreeTime['limitSeconds'];
      if (seconds is int && seconds > 0 && seconds <= maxDailyFreeSeconds) {
        return seconds;
      }
      return defaultDailyFreeSeconds;
    }

    final nested = config['configData'];
    final source = nested is Map && nested.containsKey('daily_free_seconds')
        ? nested['daily_free_seconds']
        : config['daily_free_seconds'];
    if (source is int && source > 0 && source <= maxDailyFreeSeconds) {
      return source;
    }
    if (source is String) {
      final text = source.trim();
      if (!RegExp(r'^\d+$').hasMatch(text)) return defaultDailyFreeSeconds;
      final parsed = int.tryParse(text);
      return parsed != null && parsed > 0 && parsed <= maxDailyFreeSeconds
          ? parsed
          : defaultDailyFreeSeconds;
    }
    if (source is num &&
        source.isFinite &&
        source > 0 &&
        source <= maxDailyFreeSeconds &&
        source == source.roundToDouble()) {
      return source.toInt();
    }
    return defaultDailyFreeSeconds;
  }

  Future<Map<String, dynamic>> _post(
    String route, [
    Map<String, Object?> extra = const {},
  ]) async {
    final prefs = await SharedPreferences.getInstance();
    final identity = await (_identity ??= _loadIdentity(prefs));
    final deviceInfo = await (_deviceInfo ??= _loadDeviceInfo());
    final advertisingId = await _getAdvertisingId();
    final locale = PlatformDispatcher.instance.locale;
    final country = locale.countryCode?.trim() ?? '';
    final language = _appLanguage(prefs, locale.languageCode);
    final params = <String, Object?>{
      'andId': identity,
      'useVpn': vpnActive.toString(),
      'countryCode': country,
      'language': language,
      'pkgName': 'com.avenlira.network.vpn',
      'simOperator': deviceInfo['simOperator'] ?? '',
      'systemVer': deviceInfo['systemVer'] ?? Platform.operatingSystemVersion,
      'simCountryIso': deviceInfo['simCountryIso'] ?? '',
      'appVer': '1.0.0',
      'adId': advertisingId.adId,
      'time': _nextTime().toString(),
      ...extra,
    };
    final encrypted = AegisCipher.encryptRemote(
      utf8.encode(jsonEncode(params)),
    );
    final uri = Uri.parse('$_baseUri$route');
    final requestTime = params['time'];
    final localeContext = '$country|$language';
    if (route == 'conf' && _logConfigDiagnostics) {
      debugPrint(
        '[VPN conf wire] time=$requestTime stage=request method=POST '
        'url=$uri explicitHeaders={"Content-Type":"application/json; charset=UTF-8",'
        '"User-Agent":"okhttp/4.12.0"}',
      );
    }
    if (route == 'conf' || route == 'list') {
      debugPrint(
        '[VPN api diagnostic] stage=request time=$requestTime '
        'route=$route localeContext=$localeContext countryCode=$country '
        'language=$language',
      );
    }
    if (route == 'list' && kDebugMode) {
      final safeParams = Map<String, Object?>.from(params)
        ..['andId'] = _redacted
        ..['adId'] = _redacted;
      debugPrint(
        '[VPN list request] time=$requestTime route=$route url=$uri '
        'adId=${advertisingId.adId.isEmpty ? "empty" : "present"} '
        'adIdStatus=${advertisingId.status} params=${jsonEncode(safeParams)}',
      );
    }
    late final ({int status, List<int> body}) response;
    try {
      response = await _send(uri, encrypted);
    } catch (error) {
      if (route == 'conf' || route == 'list') {
        final osError = error is SocketException
            ? error.osError
            : error is HandshakeException
            ? error.osError
            : null;
        final detail = osError?.message.toLowerCase() ?? '';
        final category = error is HandshakeException
            ? 'tls'
            : error is TimeoutException || detail.contains('timed out')
            ? 'timeout'
            : detail.contains('failed host lookup') ||
                  detail.contains('getaddrinfo') ||
                  detail.contains('name or service not known')
            ? 'dns'
            : detail.contains('connection refused')
            ? 'connection_refused'
            : detail.contains('network is unreachable')
            ? 'network_unreachable'
            : error.runtimeType;
        debugPrint(
          '[VPN api diagnostic] time=$requestTime route=$route '
          'stage=transport category=$category '
          'osCode=${osError?.errorCode ?? 'missing'}',
        );
      }
      rethrow;
    }
    if (route == 'conf' || route == 'list') {
      debugPrint(
        '[VPN api diagnostic] time=$requestTime route=$route stage=http '
        'status=${response.status}',
      );
    }
    if (route == 'list' && kDebugMode) {
      debugPrint(
        '[VPN list response] time=$requestTime httpStatus=${response.status}',
      );
    }
    if (response.status < 200 || response.status >= 300) {
      throw AegisApiException(
        'Service request failed (${response.status}).',
        statusCode: response.status,
      );
    }
    try {
      final decoded = AegisCipher.decryptRemote(response.body);
      final payload = jsonDecode(utf8.decode(decoded));
      if (payload is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object.');
      }
      if (route == 'list' && kDebugMode) {
        _logListPayload(requestTime, payload);
      }
      final code = payload['stateCode'] ?? payload['code'];
      if (route == 'conf' && _logConfigDiagnostics) {
        debugPrint(
          '[VPN conf wire] time=$requestTime stage=decrypted_response '
          'topKeys=${_safeKeys(payload)}',
        );
      }
      if (route == 'conf' || route == 'list') {
        final data = payload['data'];
        final dataMap = payload['dataMap'];
        final decodedData = _decodeConfigData(data);
        final envelope = data is Map
            ? data
            : dataMap is Map
            ? dataMap
            : decodedData ?? payload;
        final configData = envelope['configData'];
        debugPrint(
          '[VPN api diagnostic] time=$requestTime route=$route '
          'stage=business stateCode=${_safeCode(payload['stateCode'])} '
          'code=${_safeCode(payload['code'])} '
          'businessCode=${_safeCode(payload['businessCode'])} '
          'topKeys=${_safeKeys(payload)} '
          'dataType=${_safeType(data)} '
          'dataJsonLength=${data is String ? data.length : 'missing'} '
          'decodedDataKeys=${_safeKeys(decodedData)} '
          'dataKeys=${_safeKeys(data)} dataMapKeys=${_safeKeys(dataMap)} '
          'configDataKeys=${_safeKeys(configData)} '
          'fastServerCount=${_safeLength(envelope['fastServerList'])} '
          'proServerCount=${_safeLength(envelope['proServerList'])} '
          'proPreviewCount=${_safeLength(envelope['proPreviewList'])}',
        );
      }
      if (code == null || code.toString() != '200') {
        final data = payload['data'];
        final decodedConf =
            route == 'conf' && code?.toString() == '0' && data is String
            ? _decodeConfigData(data)
            : null;
        if (!_hasConfigSchema(decodedConf)) {
          throw AegisApiException('Service rejected $route request ($code).');
        }
        final returnedConf = _normalizeConf(decodedConf!, payload);
        if (_logConfigDiagnostics) {
          _logDailyFreeTime(requestTime, returnedConf);
          debugPrint(
            '[VPN api diagnostic] time=$requestTime route=conf '
            'stage=envelope accepted=code0_json_data '
            'decodedDataKeys=${_safeKeys(decodedConf)}',
          );
        }
        return returnedConf;
      }
      final data = payload['data'];
      final returnData = data is Map<String, dynamic> ? data : payload;
      if (data is Map<String, dynamic>) {
        final returned = route == 'conf' ? _normalizeConf(data, payload) : data;
        if (route == 'conf' && _logConfigDiagnostics) {
          _logDailyFreeTime(requestTime, returned);
        }
        return returned;
      }
      final returned = route == 'conf'
          ? _normalizeConf(returnData, payload)
          : payload;
      if (route == 'conf' && _logConfigDiagnostics) {
        _logDailyFreeTime(requestTime, returned);
      }
      return returned;
    } on AegisApiException {
      rethrow;
    } catch (error) {
      if (_logConfigDiagnostics) {
        debugPrint(
          '[VPN api diagnostic] time=$requestTime route=$route stage=decode '
          'errorType=${error.runtimeType}',
        );
      }
      throw const AegisApiException('Could not decode the service response.');
    }
  }

  static String _appLanguage(SharedPreferences prefs, String systemLanguage) {
    if (isRussiaChannel) return 'ru';
    return switch (prefs.getString('ui_language')) {
      'English (US)' => 'en',
      'Français' => 'fr',
      'Deutsch' => 'de',
      'Italiano' => 'it',
      'Русский' => 'ru',
      'မြန်မာ' => 'my',
      'فارسی' => 'fa',
      'العربية' => 'ar',
      'Português' => 'pt',
      'Español' => 'es',
      '繁體中文' => 'zh',
      _ => systemLanguage,
    };
  }

  static Map<String, dynamic> _normalizeConf(
    Map<String, dynamic> config,
    Map<String, dynamic> payload,
  ) {
    final normalized = Map<String, dynamic>.from(config)
      ..remove('dailyFreeTime');
    if (payload.containsKey('dailyFreeTime')) {
      normalized['dailyFreeTime'] = payload['dailyFreeTime'];
    }
    if (payload['connectProfile'] != null) {
      normalized['connectProfile'] = payload['connectProfile'];
    }
    return normalized;
  }

  static void _logDailyFreeTime(Object? time, Map<String, dynamic> config) {
    if (config.containsKey('dailyFreeTime')) {
      final dailyFreeTime = config['dailyFreeTime'];
      final enabled = dailyFreeTime is Map ? dailyFreeTime['enabled'] : null;
      final rawLimit = dailyFreeTime is Map
          ? dailyFreeTime['limitSeconds']
          : null;
      final effective = dailyFreeSecondsFromConfig(config);
      final fallbackApplied =
          enabled != true ||
          rawLimit is! int ||
          rawLimit <= 0 ||
          rawLimit > maxDailyFreeSeconds;
      debugPrint(
        '[VPN conf diagnostic] time=$time stage=daily_free_time '
        'source=top_level enabled=${jsonEncode(enabled)} '
        'limitSeconds=${jsonEncode(rawLimit)} effective=$effective '
        'fallbackApplied=$fallbackApplied '
        'fallbackValue=$defaultDailyFreeSeconds',
      );
      return;
    }

    final nested = config['configData'];
    final useNested = nested is Map && nested.containsKey('daily_free_seconds');
    final fields = useNested ? nested : config;
    final location = fields.containsKey('daily_free_seconds')
        ? (useNested
              ? r'$.configData.daily_free_seconds'
              : r'$.daily_free_seconds')
        : 'missing';
    final raw = fields['daily_free_seconds'];
    final effective = dailyFreeSecondsFromConfig(config);
    final parsedRaw = raw is String && RegExp(r'^\d+$').hasMatch(raw.trim())
        ? int.tryParse(raw.trim())
        : raw is int
        ? raw
        : raw is num && raw.isFinite && raw == raw.roundToDouble()
        ? raw.toInt()
        : null;
    final fallbackApplied =
        parsedRaw == null || parsedRaw <= 0 || parsedRaw > maxDailyFreeSeconds;
    debugPrint(
      '[VPN conf diagnostic] time=$time stage=daily_free_seconds '
      'location=$location raw=${jsonEncode(raw)} '
      'effective=$effective fallbackApplied=$fallbackApplied '
      'fallbackValue=$defaultDailyFreeSeconds',
    );
  }

  static String _safeType(Object? value) =>
      value == null ? 'null' : value.runtimeType.toString();

  static String _safeCode(Object? value) {
    if (value is int) return value.toString();
    if (value is String && RegExp(r'^-?\d{1,8}$').hasMatch(value)) {
      return value;
    }
    return value == null ? 'missing' : 'non_numeric';
  }

  static Map<String, dynamic>? _decodeConfigData(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is! String || value.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static bool _hasConfigSchema(Map<String, dynamic>? data) {
    if (data == null) return false;
    return data['adConfig'] is List &&
        data['adPlatform'] is String &&
        data['afterConnect'] is int &&
        data['configInterval'] is int &&
        data['nativeClickLimit'] is int &&
        data['region'] is String &&
        data['showExtra'] is bool &&
        data['startLimit'] is int &&
        data['vpnDailyFlow'] is int &&
        data['vpnLimitTime'] is int;
  }

  static String _safeKeys(Object? value) {
    if (value is! Map) return 'missing';
    final keys =
        value.keys
            .whereType<String>()
            .where((key) => RegExp(r'^[A-Za-z0-9_]{1,48}$').hasMatch(key))
            .take(32)
            .toList()
          ..sort();
    return keys.isEmpty ? 'empty' : keys.join(',');
  }

  static String _safeLength(Object? value) =>
      value is List ? value.length.toString() : 'missing';

  static const _redacted = '<redacted>';
  static const _listResponseFields = ['stateCode', 'code', 'message', 'cerVer'];
  static const _listNodeFields = [
    'id',
    'name',
    'alisaname',
    'country',
    'groupname',
    'host',
    'isfee',
    'status',
    'otcpports',
    'oudpports',
  ];

  static void _logListPayload(
    Object? requestTime,
    Map<String, dynamic> payload,
  ) {
    final safePayload = <String, Object?>{
      for (final key in _listResponseFields)
        if (payload.containsKey(key)) key: payload[key],
    };
    debugPrint(
      '[VPN list response] time=$requestTime payload=${jsonEncode(safePayload)}',
    );

    final data = payload['data'];
    final nodeData = data is Map<String, dynamic> ? data : payload;
    for (final listName in [
      'fastServerList',
      'proServerList',
      'proPreviewList',
    ]) {
      final nodes = nodeData[listName];
      final rows = nodes is List ? nodes : const <Object?>[];
      debugPrint(
        '[VPN list response] time=$requestTime $listName count=${rows.length}',
      );
      for (var index = 0; index < rows.length; index++) {
        final node = rows[index];
        final safeNode = <String, Object?>{
          if (node is Map)
            for (final key in _listNodeFields)
              if (node.containsKey(key)) key: node[key],
        };
        debugPrint(
          '[VPN list node] time=$requestTime list=$listName index=$index '
          'data=${jsonEncode(safeNode)}',
        );
      }
    }
  }

  int _nextTime() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastTime = now > _lastTime ? now : _lastTime + 1;
    return _lastTime;
  }

  static Future<Map<String, dynamic>> _loadDeviceInfo() async {
    if (!Platform.isAndroid) return const {};
    try {
      return await const MethodChannel(
            'vpn/tunnelkit',
          ).invokeMapMethod<String, dynamic>('deviceInfo') ??
          const {};
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  static Future<({String adId, String status})> _platformAdvertisingId() async {
    if (!Platform.isAndroid) return (adId: '', status: 'unsupported');
    try {
      final response = await const MethodChannel('vpn/advertising_id')
          .invokeMapMethod<String, dynamic>('getAdvertisingId')
          .timeout(const Duration(seconds: 4));
      return (
        adId: response?['adId'] as String? ?? '',
        status: response?['status'] as String? ?? 'unavailable',
      );
    } on MissingPluginException {
      return (adId: '', status: 'unavailable');
    } on PlatformException {
      return (adId: '', status: 'unavailable');
    } on TimeoutException {
      return (adId: '', status: 'timeout');
    }
  }

  Future<({String adId, String status})> _getAdvertisingId() async {
    if (_advertisingId != null && _advertisingIdLoadedAt == null) {
      return _advertisingId!;
    }
    final loadedAt = _advertisingIdLoadedAt;
    if (_advertisingId != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) < const Duration(seconds: 30)) {
      return _advertisingId!;
    }
    final pending = _loadAdvertisingId()
        .timeout(const Duration(seconds: 4))
        .then<({String adId, String status})>(
          (value) {
            _advertisingIdLoadedAt = DateTime.now();
            return value;
          },
          onError: (Object _) {
            _advertisingIdLoadedAt = DateTime.now();
            return (adId: '', status: 'unavailable');
          },
        );
    _advertisingIdLoadedAt = null;
    _advertisingId = pending;
    return pending;
  }

  static Future<({int status, List<int> body})> _sendHttp(
    Uri uri,
    List<int> body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 25));
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=UTF-8')
        ..set(HttpHeaders.userAgentHeader, 'okhttp/4.12.0');
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      final responseBody = await response
          .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk))
          .timeout(const Duration(seconds: 25));
      return (status: response.statusCode, body: responseBody);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> _loadIdentity(SharedPreferences prefs) async {
    const key = 'aegis_install_identity';
    final saved = prefs.getString(key);
    if (saved != null && saved.isNotEmpty) return saved;
    final created = _randomIdentity();
    await prefs.setString(key, created);
    return created;
  }

  static String _randomIdentity() {
    final random = Random.secure();
    return List<int>.generate(
      8,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }
}

class AegisCipher {
  static List<int> encryptRemote(List<int> input) =>
      base64.encode(input.map((byte) => byte ^ 204).toList()).codeUnits;

  static List<int> decryptRemote(List<int> input) {
    var payload = input;
    if (payload.length >= 2 && payload[0] == 0x1f && payload[1] == 0x8b) {
      payload = gzip.decode(payload);
    }
    return base64
        .decode(latin1.decode(payload))
        .map((byte) => byte ^ 170)
        .toList();
  }
}
