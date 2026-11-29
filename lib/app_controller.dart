import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/aegis_api.dart';
import 'services/android_openvpn_bridge.dart';
import 'services/vpn_strategy.dart';

@immutable
class VerifiedMembershipContext {
  const VerifiedMembershipContext({
    required this.revision,
    required this.expiresAt,
    required this.isVerified,
  });

  const VerifiedMembershipContext.none()
    : revision = 'none',
      expiresAt = null,
      isVerified = false;

  final String revision;
  final DateTime? expiresAt;
  final bool isVerified;

  bool isActiveAt(DateTime now) =>
      isVerified && expiresAt != null && now.isBefore(expiresAt!);
}

enum ProSelectionResult { selected, requiresMembership, unavailable, failed }

class _ProDirectorySnapshot {
  const _ProDirectorySnapshot({
    required this.fetchedAt,
    required this.region,
    required this.membershipRevision,
    required this.membershipExpiresAt,
    required this.directoryRevision,
    required this.previewRows,
    required this.configRows,
    required this.certificateVersion,
  });

  final DateTime fetchedAt;
  final String region;
  final String membershipRevision;
  final DateTime? membershipExpiresAt;
  final int directoryRevision;
  final List<VpnNode> previewRows;
  final List<VpnNode> configRows;
  final int certificateVersion;
}

class AppController extends ChangeNotifier with WidgetsBindingObserver {
  AppController({
    AegisApi? api,
    FlutterSecureStorage? storage,
    this._stageEvents,
    DateTime Function()? now,
    int Function()? monotonicNowMs,
    this.membership,
  }) : _api = api ?? AegisApi(),
       _storage = storage ?? const FlutterSecureStorage(),
       _now = now ?? DateTime.now,
       _monotonicNowMs = monotonicNowMs ?? _createMonotonicClock() {
    membership?.addListener(_onMembershipChanged);
  }

  static int Function() _createMonotonicClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsedMilliseconds;
  }

  static const _method = MethodChannel('vpn/tunnelkit');
  static const _events = EventChannel('vpn/tunnelkit/events');
  static const _profileKey = 'aegis_openvpn_profile';
  static const _connectedSinceKey = 'vpn_connected_since_epoch_ms';
  static const _freeUsageDayKey = 'free_vpn_usage_day';
  static const _freeUsedMsKey = 'free_vpn_used_ms';
  static const _freeCheckpointMsKey = 'free_vpn_checkpoint_epoch_ms';
  static const _freeLimitMsKey = 'free_vpn_daily_limit_ms';
  static const dailyFreeTime = Duration(hours: 8);
  static const _nativeStartResponseTimeout = Duration(minutes: 2);
  int _freeLimitMs = dailyFreeTime.inMilliseconds;
  bool _syncingDailyLimit = false;
  int _dailyLimitRevision = 0;
  Future<void> _quotaConfigUpdates = Future<void>.value();

  final AegisApi _api;
  final FlutterSecureStorage _storage;
  final Stream<dynamic>? _stageEvents;
  final DateTime Function() _now;
  final int Function() _monotonicNowMs;
  final ValueListenable<VerifiedMembershipContext>? membership;
  static const proSnapshotFreshness = Duration(minutes: 30);
  StreamSubscription<dynamic>? _stageSubscription;
  Timer? _timer;
  bool _iosQuotaStatusProbeBusy = false;
  Timer? _quotaRefreshTimer;
  Completer<String>? _attemptCompletion;
  int _stageEventRevision = 0;
  int _connectGeneration = 0;
  int _connectOperationToken = 0;
  bool _connectOperationBusy = false;
  List<VpnNode> _nodes = const [];
  List<dynamic> _strategies = List<dynamic>.of(
    OperatingConfigResolver.defaultAutoStrategy,
  );
  bool _strategyResponseResolved = false;
  String? _profile;
  String? _message;
  String? _telegramUrl;
  String _selectedNode = 'Auto select';
  String _stage = 'disconnected';
  Duration _elapsed = Duration.zero;
  bool _loading = false;
  bool _darkMode = false;
  DateTime? _connectedSince;
  String? _freeUsageDay;
  int _freeUsedMs = 0;
  String? _acceptedNativeQuotaDay;
  int? _downloadBytesPerSecond;
  int? _uploadBytesPerSecond;
  DateTime? _freeCheckpoint;
  int? _freeCheckpointElapsedMs;
  bool _observingLifecycle = false;
  bool _quotaDisconnectStarted = false;
  Future<void> _persistConnectionState = Future<void>.value();
  Future<bool>? _disconnectFlight;
  _ProDirectorySnapshot? _proSnapshot;
  Future<ProSelectionResult>? _proSelectionFlight;
  int _directoryRevision = 0;
  int? _selectedProId;
  int? _certificateVersion;
  String? _activeNodeHost;

  List<VpnNode> get nodes => _nodes;
  String get selectedNode =>
      _nodes
          .where((node) => node.host == _selectedNode)
          .map((node) => node.name)
          .firstOrNull ??
      _nodes
          .where((node) => node.id == _selectedProId)
          .map((node) => node.name)
          .firstOrNull ??
      _selectedNode;
  String get selectedNodeHost => _selectedNode;
  String? get activeNodeHost => _activeNodeHost;
  String? get selectingProId =>
      _proSelectionFlight == null ? null : _selectingProId;
  String? _selectingProId;
  String get proRefreshStatus =>
      _proSelectionFlight == null ? '' : 'Refreshing server…';
  VerifiedMembershipContext get _membershipContext =>
      membership?.value ?? const VerifiedMembershipContext.none();
  bool get _hasMembership => _membershipContext.isActiveAt(_now());
  bool get hasMembership => _hasMembership;

  Future<Map<Object?, Object?>?> syncMembershipExpiry(int? expiresAtMs) =>
      _method.invokeMapMethod<Object?, Object?>('syncMembershipExpiry', {
        'expiresAtMs': expiresAtMs,
      });

  void _onMembershipChanged() {
    if (_proSnapshot?.membershipRevision != _membershipContext.revision) {
      _proSnapshot = null;
    }
    if (_selectedProId != null && !_snapshotFresh(_proSnapshot)) {
      _selectedProId = null;
      _selectedNode = 'Auto select';
      unawaited(
        SharedPreferences.getInstance().then(
          (prefs) => prefs.remove('selected_vpn_node'),
        ),
      );
      unawaited(_clearNativeQuickControl());
      _message = 'Pro membership is unavailable. View membership plans.';
    }
    notifyListeners();
  }

  String get stage => _stage;
  bool get configReady =>
      _profile != null &&
      _nodes.any((node) => !node.isPreview && node.host.isNotEmpty) &&
      _strategies.isNotEmpty;
  bool get isConnected => _stage == 'connected';
  int? get downloadBytesPerSecond => _downloadBytesPerSecond;
  int? get uploadBytesPerSecond => _uploadBytesPerSecond;
  bool get connecting =>
      _stage == 'connecting' ||
      (_connectOperationBusy && !isConnected && _stage != 'disconnecting');
  bool get isConnecting =>
      connecting ||
      _stage == 'disconnecting' ||
      (_connectOperationBusy && !isConnected);
  Duration get connectionElapsed {
    _updateElapsed();
    return _elapsed;
  }

  Duration get dailyFreeTimeRemaining {
    _advanceFreeUsage(_now());
    final remaining = _freeLimitMs - _freeUsedMs;
    return Duration(milliseconds: remaining < 0 ? 0 : remaining);
  }

  bool get loading => _loading;
  bool get darkMode => _darkMode;
  String? get message => _message;
  String? get telegramUrl => _telegramUrl;

  static String? validateTelegramUrl(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 && uri.hasPort ||
        !{'t.me', 'telegram.me'}.contains(uri.host.toLowerCase()) ||
        uri.path == '/' ||
        uri.pathSegments.isEmpty ||
        uri.pathSegments.any((segment) => segment.isEmpty)) {
      return null;
    }
    return uri.toString();
  }

  /// Client integration contract: decoded `conf.configData.telegramUrl`,
  /// pending backend confirmation. Current responses omit the field.
  static String? telegramUrlFromConfig(Map<String, dynamic> config) {
    final configData = config['configData'];
    if (configData is! Map) return null;
    return validateTelegramUrl(configData['telegramUrl']);
  }

  Future<void> initialize() async {
    if (!_observingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
    }
    await _loadSavedProfile();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final migrated = await _method.invokeMapMethod<String, dynamic>(
          'importQuotaSnapshot',
          {
            'quotaDay': prefs.getString(_freeUsageDayKey),
            'quotaUsedMs': prefs.getInt(_freeUsedMsKey) ?? 0,
          },
        );
        if (migrated != null) _applyStage(migrated);
      } on MissingPluginException {
        // Older native builds continue using the local fallback.
      } on PlatformException catch (error) {
        debugPrint('[VPN quota] legacy allowance import failed: ${error.code}');
      }
    }
    _stageSubscription ??= (_stageEvents ?? _events.receiveBroadcastStream())
        .listen(
          (dynamic value) {
            _stageEventRevision++;
            _applyStage(value);
          },
          onError: (Object error) {
            _message = 'VPN status stream is unavailable.';
            notifyListeners();
          },
        );
    _advanceFreeUsage(_now());
    _scheduleQuotaRefresh();
    try {
      _applyStage(await _method.invokeMapMethod<String, dynamic>('status'));
    } on MissingPluginException {
      _message = 'OpenVPN engine is not installed for this platform build.';
    } on PlatformException catch (error) {
      _message = error.message ?? 'Could not read VPN status.';
    }
    await refreshDirectory();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _advanceFreeUsage(_now());
      notifyListeners();
      unawaited(_syncTunnelStatus(resumed: true));
    }
  }

  void _scheduleQuotaRefresh() {
    _quotaRefreshTimer?.cancel();
    final now = _now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _quotaRefreshTimer = Timer(nextMidnight.difference(now), () {
      _advanceFreeUsage(_now());
      notifyListeners();
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        unawaited(_syncTunnelStatus());
      }
      _scheduleQuotaRefresh();
    });
  }

  Future<void> _syncTunnelStatus({bool resumed = false}) async {
    final limitRevision = _dailyLimitRevision;
    final stageEventRevision = _stageEventRevision;
    try {
      final snapshot = await _method.invokeMapMethod<String, dynamic>('status');
      _applyStage(
        snapshot,
        acceptDailyLimit: limitRevision == _dailyLimitRevision,
        preserveDisconnectedSnapshot:
            resumed &&
            (_stageEventRevision != stageEventRevision ||
                (_stage == 'connecting' &&
                    !(_attemptCompletion?.isCompleted ?? true))),
      );
    } on MissingPluginException {
      // Platform availability is reported by initialize(); a resume probe is
      // best effort and must not replace the current tunnel state on failure.
    } on PlatformException catch (error) {
      _message = error.message ?? 'Could not read VPN status.';
      notifyListeners();
    }
  }

  Future<void> refreshDirectory() async {
    _directoryRevision++;
    final requestRevision = _directoryRevision;
    final requestRegion = AegisApi.contextKey;
    final requestMembership = _membershipContext;
    _proSnapshot = null;
    _loading = true;
    _api.vpnActive = isConnected;
    _message = null;
    notifyListeners();
    var failurePhase = 'response';
    var directoryParsed = false;
    Future<Map<String, dynamic>> fetchTracked(
      String phase,
      Future<Map<String, dynamic>> request,
    ) async {
      try {
        return await request;
      } catch (error, stackTrace) {
        if (phase == 'configuration') {
          if (_freeLimitMs <= 0 &&
              _directoryContextMatches(
                requestRevision,
                requestRegion,
                requestMembership,
              )) {
            try {
              _quotaConfigUpdates = _quotaConfigUpdates.then((_) async {
                if (_freeLimitMs <= 0 &&
                    _directoryContextMatches(
                      requestRevision,
                      requestRegion,
                      requestMembership,
                    )) {
                  await _setDailyFreeLimit(
                    AegisApi.defaultDailyFreeSeconds * 1000,
                  );
                }
              });
              await _quotaConfigUpdates;
            } catch (_) {
              debugPrint('[VPN quota] invalid allowance repair failed');
            }
          }
        }
        debugPrint(
          '[VPN directory] phase=$phase failed errorType=${error.runtimeType}',
        );
        Error.throwWithStackTrace(error, stackTrace);
      }
    }

    try {
      final configFuture = fetchTracked('configuration', _api.fetchConfig())
          .then((config) async {
            // Keep a successfully fetched support URL even when the independent
            // server list or certificate request fails below.
            if (_directoryContextMatches(
              requestRevision,
              requestRegion,
              requestMembership,
            )) {
              _telegramUrl = telegramUrlFromConfig(config);
              final seconds = AegisApi.dailyFreeSecondsFromConfig(config);
              _quotaConfigUpdates = _quotaConfigUpdates.then((_) async {
                if (!_directoryContextMatches(
                  requestRevision,
                  requestRegion,
                  requestMembership,
                )) {
                  return;
                }
                await _setDailyFreeLimit(seconds * 1000);
              });
              await _quotaConfigUpdates;
            }
            return config;
          });
      final results = await Future.wait<Map<String, dynamic>>([
        configFuture,
        fetchTracked('server_directory', _api.fetchServers()),
      ]);
      final config = results[0];
      final serverData = results[1];
      if (!_directoryContextMatches(
        requestRevision,
        requestRegion,
        requestMembership,
      )) {
        throw const FormatException('VPN directory context changed.');
      }
      final rawStrategies = config['connectProfile'];
      final free = serverData['fastServerList'];
      final pro = serverData['proServerList'];
      final preview = serverData['proPreviewList'];
      if (free is! List ||
          pro is! List ||
          (preview != null && preview is! List)) {
        throw const FormatException('VPN service response is incomplete.');
      }
      final resolvedStrategies = OperatingConfigResolver.resolveConnectProfile(
        fieldPresent: config.containsKey('connectProfile'),
        rawValue: rawStrategies,
        current: _strategies,
        currentIsResolved: _strategyResponseResolved,
      );
      _strategies = resolvedStrategies ?? const [];
      _strategyResponseResolved = true;
      final freeRows = free.whereType<Map>().toList(growable: false);
      final proRows = pro.whereType<Map>().toList(growable: false);
      final previewRows = preview is List
          ? preview.whereType<Map>().toList(growable: false)
          : const <Map>[];
      final parsedNodes = <VpnNode>[
        ...freeRows.map(
          (item) =>
              VpnNode.fromJson(Map<String, dynamic>.from(item), isPro: false),
        ),
        ...proRows.map(
          (item) =>
              VpnNode.fromJson(Map<String, dynamic>.from(item), isPro: true),
        ),
      ];
      final realPro = parsedNodes.where((node) => node.isPro).toList();
      final previews = previewRows
          .map(
            (item) => VpnNode.fromJson(
              Map<String, dynamic>.from(item),
              isPro: true,
              isPreview: true,
            ),
          )
          .toList(growable: false);
      final missingHostCount = parsedNodes
          .where((node) => node.host.isEmpty)
          .length;
      final displayPro = <VpnNode>[];
      final consumedPreviewIds = <int>{};
      for (final configRow in realPro.where((node) => node.host.isNotEmpty)) {
        final matching = previews
            .where((node) => node.id == configRow.id)
            .toList();
        final previewRow = matching.length == 1 ? matching.single : null;
        if (previewRow != null && configRow.id != null) {
          consumedPreviewIds.add(configRow.id!);
        }
        displayPro.add(
          VpnNode(
            name: previewRow == null || previewRow.name == 'VPN server'
                ? configRow.name
                : previewRow.name,
            host: configRow.host,
            isPro: true,
            isPreview: previewRow != null,
            country: previewRow?.country ?? configRow.country,
            udpPorts: configRow.udpPorts,
            tcpPorts: configRow.tcpPorts,
            id: configRow.id,
            locked: previewRow?.locked ?? configRow.locked,
          ),
        );
      }
      displayPro.addAll(
        previews.where(
          (node) =>
              node.name != 'VPN server' &&
              (node.id == null || !consumedPreviewIds.contains(node.id)),
        ),
      );
      _nodes = [...parsedNodes.where((node) => !node.isPro), ...displayPro]
          .where((node) => node.isPreview || node.host.isNotEmpty)
          .toList(growable: false);
      directoryParsed = true;
      debugPrint(
        '[VPN directory] phase=parsed received_free=${free.length} '
        'received_pro=${pro.length} received_pro_preview=${preview is List ? preview.length : 0} '
        'invalid_rows=${free.length - freeRows.length + pro.length - proRows.length + (preview is List ? preview.length - previewRows.length : 0)} '
        'filtered_missing_host=$missingHostCount final=${_nodes.length}',
      );
      if (_strategies.isEmpty) {
        final safeConfigKeys =
            config.keys
                .whereType<String>()
                .where((key) => RegExp(r'^[A-Za-z0-9_]{1,48}$').hasMatch(key))
                .toList()
              ..sort();
        debugPrint(
          '[VPN directory] phase=connection_strategies missing=true '
          'configKeys=$safeConfigKeys',
        );
        _profile = null;
        _certificateVersion = null;
        _proSnapshot = null;
        await _storage.delete(key: _profileKey);
        await _clearNativeQuickControl();
        _message =
            'The service response is missing VPN connection strategies. Please try again later.';
        return;
      }
      final certVersion = int.tryParse('${serverData['cerVer']}') ?? 0;
      failurePhase = 'certificate';
      final cert = await fetchTracked(
        'certificate',
        _api.fetchCertificate(certVersion),
      );
      if (!_directoryContextMatches(
        requestRevision,
        requestRegion,
        requestMembership,
      )) {
        throw const FormatException('VPN directory context changed.');
      }
      final profile = cert['oStore'];
      if (profile is! String || !profile.contains('<key>')) {
        throw const FormatException('VPN certificate profile is unavailable.');
      }
      _profile = profile;
      _certificateVersion = certVersion;
      _proSnapshot = _ProDirectorySnapshot(
        fetchedAt: _now(),
        region: AegisApi.contextKey,
        membershipRevision: _membershipContext.revision,
        membershipExpiresAt: _membershipContext.expiresAt,
        directoryRevision: _directoryRevision,
        previewRows: List<VpnNode>.unmodifiable(previews),
        configRows: List<VpnNode>.unmodifiable(realPro),
        certificateVersion: certVersion,
      );
      await _storage.write(key: _profileKey, value: profile);
      if (!_directoryContextMatches(
        requestRevision,
        requestRegion,
        requestMembership,
      )) {
        return;
      }
      if (_selectedProId != null &&
          !_hasPreviewAuthorization(_selectedProId!, _proSnapshot!) &&
          !isConnected &&
          !isConnecting) {
        _selectedProId = null;
        _selectedNode = 'Auto select';
      }
      await _reconcileFreeNodeSelection(
        requestRevision,
        requestRegion,
        requestMembership,
      );
      if (!_directoryContextMatches(
        requestRevision,
        requestRegion,
        requestMembership,
      )) {
        return;
      }
      _advanceFreeUsage(_now());
      await _syncNativeQuickControl(profile);
    } catch (error) {
      if (requestRevision != _directoryRevision) return;
      final keepDirectory =
          directoryParsed &&
          _directoryContextMatches(
            requestRevision,
            requestRegion,
            requestMembership,
          );
      debugPrint(
        '[VPN directory] phase=$failurePhase failed errorType=${error.runtimeType}',
      );
      // A failed refresh never falls back to stale server data or a cached profile.
      if (!keepDirectory) _nodes = const [];
      _profile = null;
      _certificateVersion = null;
      _proSnapshot = null;
      await _storage.delete(key: _profileKey);
      await _clearNativeQuickControl();
      _message = error is AegisApiException
          ? error.message
          : failurePhase == 'certificate'
          ? 'Could not load the VPN certificate profile.'
          : 'Could not load VPN service configuration.';
    } finally {
      if (requestRevision == _directoryRevision) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _reconcileFreeNodeSelection(
    int requestRevision,
    String requestRegion,
    VerifiedMembershipContext requestMembership,
  ) async {
    if (_selectedProId != null || isConnected || isConnecting) return;
    final selectable = _nodes
        .where(
          (node) =>
              !node.isPro &&
              !node.isPreview &&
              node.host.trim().isNotEmpty &&
              buildCandidates(node, _strategies).isNotEmpty,
        )
        .toList(growable: false);
    if (selectable.any((node) => node.host == _selectedNode)) return;

    final selectionBeforeRead = _selectedNode;
    final selection = selectable.isEmpty
        ? 'Auto select'
        : selectable[Random().nextInt(selectable.length)].host;
    final prefs = await SharedPreferences.getInstance();
    if (!_directoryContextMatches(
          requestRevision,
          requestRegion,
          requestMembership,
        ) ||
        _selectedProId != null ||
        isConnected ||
        isConnecting ||
        _selectedNode != selectionBeforeRead) {
      return;
    }

    _selectedNode = selection;
    notifyListeners();
    await prefs.setString('selected_vpn_node', selection);
    if (_selectedNode != selection) {
      await prefs.setString('selected_vpn_node', _selectedNode);
    }
  }

  bool _directoryContextMatches(
    int revision,
    String region,
    VerifiedMembershipContext context,
  ) =>
      revision == _directoryRevision &&
      region == AegisApi.contextKey &&
      context.revision == _membershipContext.revision &&
      context.expiresAt == _membershipContext.expiresAt &&
      context.isVerified == _membershipContext.isVerified;

  Future<void> _syncNativeQuickControl(String sourceProfile) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_selectedProId != null) {
      await _clearNativeQuickControl();
      return;
    }
    final freeNodes = _nodes.where((item) => !item.isPro);
    final node =
        freeNodes.where((item) => item.host == _selectedNode).firstOrNull ??
        freeNodes.firstOrNull;
    if (node == null) {
      await _clearNativeQuickControl();
      return;
    }
    final candidate = buildCandidates(node, _strategies).firstOrNull;
    if (candidate == null) {
      await _clearNativeQuickControl();
      return;
    }
    final profile = createNodeProfile(sourceProfile, node, candidate);
    await _storeNativeQuickProfile(profile);
  }

  Future<void> _storeNativeQuickProfile(String profile) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await AndroidOpenVpnBridge.syncQuickControl(config: profile);
  }

  Future<void> _clearNativeQuickControl() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await AndroidOpenVpnBridge.syncQuickControl(config: '');
    } on PlatformException {
      // A missing quick-control profile remains unavailable on Android.
    } on MissingPluginException {
      // Widget tests and non-Android hosts do not register the native bridge.
    }
  }

  Future<bool> requestQuickSettingsTile() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await AndroidOpenVpnBridge.requestQuickSettingsTile();
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  bool _snapshotFresh(_ProDirectorySnapshot? snapshot) {
    if (snapshot == null || !_hasMembership) return false;
    final age = _now().difference(snapshot.fetchedAt);
    return age >= Duration.zero &&
        age <= proSnapshotFreshness &&
        snapshot.region == AegisApi.contextKey &&
        snapshot.membershipRevision == _membershipContext.revision &&
        snapshot.directoryRevision == _directoryRevision;
  }

  bool _hasPreviewAuthorization(int id, _ProDirectorySnapshot snapshot) {
    final previews = snapshot.previewRows.where((row) => row.id == id).toList();
    final configs = snapshot.configRows.where((row) => row.id == id).toList();
    return previews.length == 1 &&
        previews.single.locked == false &&
        configs.length == 1 &&
        configs.single.host.isNotEmpty &&
        buildCandidates(configs.single, _strategies).isNotEmpty;
  }

  bool _canStartSelectedPro(int id) =>
      _selectedProId == id &&
      _snapshotFresh(_proSnapshot) &&
      _proSnapshot != null &&
      _hasPreviewAuthorization(id, _proSnapshot!);

  Future<ProSelectionResult> selectPro(VpnNode preview) {
    final flight = _proSelectionFlight;
    if (flight != null) {
      return preview.id?.toString() == _selectingProId
          ? flight
          : Future.value(ProSelectionResult.unavailable);
    }
    final result = _selectPro(preview);
    _selectingProId = preview.id?.toString();
    _proSelectionFlight = result;
    notifyListeners();
    return result.whenComplete(() {
      if (identical(_proSelectionFlight, result)) {
        _proSelectionFlight = null;
        _selectingProId = null;
        notifyListeners();
      }
    });
  }

  Future<ProSelectionResult> _selectPro(VpnNode preview) async {
    if (_connectOperationBusy || isConnected || isConnecting) {
      return ProSelectionResult.unavailable;
    }
    if (!_hasMembership) {
      _message = 'Pro membership is required to select this server.';
      notifyListeners();
      return ProSelectionResult.requiresMembership;
    }
    final id = preview.id;
    if (preview.locked != false) {
      _message = 'Pro membership is required to select this server.';
      notifyListeners();
      return ProSelectionResult.requiresMembership;
    }
    if (id == null) {
      _message = 'This Pro server is unavailable.';
      notifyListeners();
      return ProSelectionResult.unavailable;
    }
    try {
      var snapshot = _proSnapshot;
      if (!_snapshotFresh(snapshot)) {
        if (_loading || !await _refreshProSnapshot()) {
          _message = 'Could not refresh this server. Try again.';
          notifyListeners();
          return ProSelectionResult.failed;
        }
        snapshot = _proSnapshot;
      }
      if (!_hasMembership ||
          _connectOperationBusy ||
          isConnected ||
          isConnecting ||
          !_snapshotFresh(snapshot) ||
          !_hasPreviewAuthorization(id, snapshot!)) {
        if (!_hasMembership) {
          _message = 'Pro membership is required to select this server.';
          notifyListeners();
          return ProSelectionResult.requiresMembership;
        }
        final currentPreviews = snapshot?.previewRows
            .where((row) => row.id == id)
            .toList();
        if (currentPreviews?.length == 1 &&
            currentPreviews!.single.locked != false) {
          _message = 'Pro membership is required to select this server.';
          notifyListeners();
          return ProSelectionResult.requiresMembership;
        }
        _message = 'This Pro server is unavailable.';
        notifyListeners();
        return ProSelectionResult.unavailable;
      }
      final config = snapshot.configRows.singleWhere((row) => row.id == id);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('selected_vpn_node');
      if (!_hasMembership ||
          _connectOperationBusy ||
          isConnected ||
          isConnecting ||
          !identical(snapshot, _proSnapshot) ||
          !_snapshotFresh(snapshot) ||
          !_hasPreviewAuthorization(id, snapshot)) {
        _message = 'Pro authorization changed. Select the server again.';
        notifyListeners();
        return ProSelectionResult.unavailable;
      }
      _selectedProId = id;
      _selectedNode = config.host;
      _message = null;
      await _clearNativeQuickControl();
      if (!_hasMembership ||
          _connectOperationBusy ||
          isConnected ||
          isConnecting ||
          _selectedProId != id ||
          !identical(snapshot, _proSnapshot) ||
          !_snapshotFresh(snapshot) ||
          !_hasPreviewAuthorization(id, snapshot)) {
        _message = 'Pro authorization changed. Select the server again.';
        notifyListeners();
        return ProSelectionResult.unavailable;
      }
      notifyListeners();
      return ProSelectionResult.selected;
    } catch (_) {
      _message = 'Could not select this server. Try again.';
      notifyListeners();
      return ProSelectionResult.failed;
    }
  }

  Future<bool> _refreshProSnapshot() async {
    final revision = _directoryRevision;
    final entitlement = _membershipContext;
    final region = AegisApi.contextKey;
    if (!_hasMembership || _loading) return false;
    _proSnapshot = null;
    Map<String, dynamic> serverData;
    try {
      serverData = await _api.fetchServers();
    } catch (_) {
      _proSnapshot = null;
      return false;
    }
    if (revision != _directoryRevision ||
        _loading ||
        region != AegisApi.contextKey ||
        entitlement.revision != _membershipContext.revision ||
        entitlement.expiresAt != _membershipContext.expiresAt ||
        entitlement.isVerified != _membershipContext.isVerified ||
        !_hasMembership) {
      return false;
    }
    final rawPro = serverData['proServerList'];
    final rawPreview = serverData['proPreviewList'];
    if (rawPro is! List || rawPreview is! List) return false;
    final configs = rawPro
        .whereType<Map>()
        .map(
          (item) =>
              VpnNode.fromJson(Map<String, dynamic>.from(item), isPro: true),
        )
        .toList(growable: false);
    final previews = rawPreview
        .whereType<Map>()
        .map(
          (item) => VpnNode.fromJson(
            Map<String, dynamic>.from(item),
            isPro: true,
            isPreview: true,
          ),
        )
        .toList(growable: false);
    final certVersion = int.tryParse('${serverData['cerVer']}') ?? 0;
    if (certVersion != _certificateVersion) {
      Map<String, dynamic> cert;
      try {
        cert = await _api.fetchCertificate(certVersion);
      } catch (_) {
        _proSnapshot = null;
        return false;
      }
      final profile = cert['oStore'];
      if (profile is! String || !profile.contains('<key>')) return false;
      if (revision != _directoryRevision ||
          _loading ||
          region != AegisApi.contextKey ||
          entitlement.revision != _membershipContext.revision ||
          entitlement.expiresAt != _membershipContext.expiresAt ||
          entitlement.isVerified != _membershipContext.isVerified ||
          !_hasMembership) {
        return false;
      }
      _profile = profile;
      _certificateVersion = certVersion;
      await _storage.write(key: _profileKey, value: profile);
    }
    if (revision != _directoryRevision ||
        _loading ||
        region != AegisApi.contextKey ||
        entitlement.revision != _membershipContext.revision ||
        entitlement.expiresAt != _membershipContext.expiresAt ||
        entitlement.isVerified != _membershipContext.isVerified ||
        !_hasMembership) {
      return false;
    }
    _proSnapshot = _ProDirectorySnapshot(
      fetchedAt: _now(),
      region: region,
      membershipRevision: entitlement.revision,
      membershipExpiresAt: entitlement.expiresAt,
      directoryRevision: revision,
      previewRows: List<VpnNode>.unmodifiable(previews),
      configRows: List<VpnNode>.unmodifiable(configs),
      certificateVersion: certVersion,
    );
    return true;
  }

  Future<void> selectNode(String host) async {
    if (_connectOperationBusy || isConnected || isConnecting) return;
    if (_nodes.any(
      (node) => node.host == host && !node.isPro && !node.isPreview,
    )) {
      _selectedProId = null;
      _selectedNode = host;
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selected_vpn_node', host);
      if (_profile case final profile?) await _syncNativeQuickControl(profile);
    }
  }

  Future<void> connect() async {
    if (_connectOperationBusy ||
        _proSelectionFlight != null ||
        _stage == 'connecting' ||
        _stage == 'disconnecting' ||
        isConnected) {
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      await _syncTunnelStatus();
      if (_connectOperationBusy || isConnected || isConnecting) return;
    }
    _advanceFreeUsage(_now());
    if (!_hasMembership && dailyFreeTimeRemaining <= Duration.zero) {
      _message = 'Daily free time is used up. Try again tomorrow.';
      notifyListeners();
      return;
    }
    if (!configReady) {
      _message ??=
          'VPN connection configuration is unavailable. Refresh the directory and try again.';
      notifyListeners();
      return;
    }
    final profileSnapshot = _profile;
    final strategiesSnapshot = List<dynamic>.of(_strategies);
    if (profileSnapshot == null) {
      _message = 'VPN profile is unavailable. Refresh the server directory.';
      notifyListeners();
      return;
    }
    final proId = _selectedProId;
    final proConnect = proId != null;
    final snapshot = _proSnapshot;
    if (proConnect &&
        (!_hasMembership ||
            !_snapshotFresh(snapshot) ||
            !_hasPreviewAuthorization(proId, snapshot!))) {
      _message =
          'Pro authorization is no longer valid. Select the server again.';
      unawaited(_clearNativeQuickControl());
      notifyListeners();
      return;
    }
    final eligible = proConnect
        ? <VpnNode>[
            snapshot!.configRows.singleWhere((node) => node.id == proId),
          ]
        : List<VpnNode>.of(
            _nodes
                .where(
                  (node) =>
                      _selectedNode == 'Auto select' ||
                      node.host == _selectedNode,
                )
                .where((node) => !node.isPro)
                .toList(),
          );
    if (eligible.isEmpty) {
      _message = proConnect
          ? 'Pro server configuration is unavailable.'
          : 'No available free server matches this selection.';
      notifyListeners();
      return;
    }
    final operationToken = ++_connectOperationToken;
    _connectOperationBusy = true;
    try {
      final generation = ++_connectGeneration;
      _stage = 'connecting';
      _message = null;
      notifyListeners();
      Object? lastError;
      var authorizationDenied = false;
      for (final node in eligible) {
        for (final candidate in buildCandidates(node, strategiesSnapshot)) {
          if (authorizationDenied) break;
          if (generation != _connectGeneration) {
            return;
          }
          if (proConnect && !_canStartSelectedPro(proId)) {
            authorizationDenied = true;
            lastError = 'Pro authorization is no longer valid.';
            break;
          }
          _advanceFreeUsage(_now());
          if (!_hasMembership && dailyFreeTimeRemaining <= Duration.zero) {
            authorizationDenied = true;
            lastError = 'Daily free time is used up. Try again tomorrow.';
            break;
          }
          try {
            _stage = 'connecting';
            _activeNodeHost = node.host;
            notifyListeners();
            final config = createNodeProfile(profileSnapshot, node, candidate);
            final completion = Completer<String>();
            _attemptCompletion = completion;
            final result = await _method
                .invokeMapMethod<String, dynamic>('start', {'config': config})
                .timeout(_nativeStartResponseTimeout);
            if (result != null &&
                (result['stage'] == 'error' || result['stage'] == 'invalid')) {
              _applyStage(result);
            }
            final resultStage = await completion.future.timeout(
              Duration(seconds: candidate.timeout),
              onTimeout: () => 'timeout',
            );
            if (identical(_attemptCompletion, completion)) {
              _attemptCompletion = null;
            }
            if (generation != _connectGeneration) {
              return;
            }
            if (resultStage == 'connected') {
              _selectedNode = node.host;
              if (proConnect) {
                await _clearNativeQuickControl();
              } else {
                await _storeNativeQuickProfile(
                  createNodeProfile(profileSnapshot, node, candidate),
                );
              }
              return;
            }
            lastError = resultStage;
            if (!await _stopAndWaitTerminal(expectedGeneration: generation)) {
              lastError = 'VPN service did not stop before retry.';
              authorizationDenied = true;
            }
          } on TimeoutException catch (error) {
            lastError = error;
            _attemptCompletion = null;
            if (generation == _connectGeneration) {
              if (!await _stopAndWaitTerminal(expectedGeneration: generation)) {
                lastError = 'VPN service did not stop before retry.';
                authorizationDenied = true;
              }
            }
          } on PlatformException catch (error) {
            lastError = error;
            _attemptCompletion = null;
            if (error.code == 'vpn_permission_denied' ||
                error.code == 'start_cancelled' ||
                error.code == 'quota_exhausted' ||
                error.code == 'permission_denied' ||
                error.code == 'user_rejected' ||
                error.code == 'VPN_PERMISSION_DENIED') {
              authorizationDenied = true;
              break;
            }
            if (generation == _connectGeneration) {
              if (!await _stopAndWaitTerminal(expectedGeneration: generation)) {
                lastError = 'VPN service did not stop before retry.';
                authorizationDenied = true;
              }
            }
          } on MissingPluginException catch (error) {
            lastError = error;
            _attemptCompletion = null;
            break;
          }
        }
      }
      if (generation != _connectGeneration) return;
      _stage = 'error';
      _activeNodeHost = null;
      _message = lastError is PlatformException
          ? (lastError.message ?? 'VPN connection failed.')
          : 'No valid connection strategy is available.';
      notifyListeners();
    } finally {
      if (_connectOperationToken == operationToken) {
        _connectOperationBusy = false;
        if (!isConnected && _stage != 'disconnecting') {
          _activeNodeHost = null;
        }
        notifyListeners();
      }
    }
  }

  Future<void> disconnect() async {
    await disconnectAndReport();
  }

  Future<bool> disconnectAndReport() {
    final current = _disconnectFlight;
    if (current != null) return current;
    late final Future<bool> flight;
    flight = _disconnectWithResult().whenComplete(() {
      if (identical(_disconnectFlight, flight)) _disconnectFlight = null;
    });
    _disconnectFlight = flight;
    return flight;
  }

  Future<bool> _disconnectWithResult() async {
    final operationToken = ++_connectOperationToken;
    _connectOperationBusy = true;
    _connectGeneration++;
    if (!(_attemptCompletion?.isCompleted ?? true)) {
      _attemptCompletion!.complete('disconnected');
    }
    _attemptCompletion = null;
    // Close the active accounting interval before entering a transitional
    // stage; subsequent wall time is no longer connected usage.
    _advanceFreeUsage(_now());
    _stage = 'disconnecting';
    notifyListeners();
    try {
      final stopped = await _stopAndWaitTerminal(
        expectedOperationToken: operationToken,
      );
      if (!stopped) {
        _message = 'VPN service is still disconnecting. Try again shortly.';
        notifyListeners();
      }
      return stopped && _stage == 'disconnected';
    } on PlatformException catch (error) {
      _message = error.message ?? 'Could not disconnect VPN.';
      notifyListeners();
      return false;
    } on MissingPluginException {
      _message = 'OpenVPN engine is not installed for this platform build.';
      notifyListeners();
      return false;
    } finally {
      if (_connectOperationToken == operationToken) {
        _connectOperationBusy = false;
        if (_stage == 'disconnected' ||
            _stage == 'error' ||
            _stage == 'invalid') {
          _activeNodeHost = null;
        }
        notifyListeners();
      }
    }
  }

  Future<bool> _stopAndWaitTerminal({
    int? expectedGeneration,
    int? expectedOperationToken,
  }) async {
    try {
      await _method.invokeMapMethod<String, dynamic>('stop');
      if (expectedOperationToken != null &&
          expectedOperationToken != _connectOperationToken) {
        return false;
      }
      if (expectedGeneration != null &&
          expectedGeneration != _connectGeneration) {
        return true;
      }
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (DateTime.now().isBefore(deadline)) {
        final status = await _method
            .invokeMapMethod<String, dynamic>('status')
            .timeout(const Duration(seconds: 2));
        if (expectedOperationToken != null &&
            expectedOperationToken != _connectOperationToken) {
          return false;
        }
        if (expectedGeneration != null &&
            expectedGeneration != _connectGeneration) {
          return true;
        }
        final stage = status?['stage']?.toString();
        if (stage != null) _applyStage(status);
        if (stage == 'disconnected') return true;
        if (stage == 'error' || stage == 'invalid') return false;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  Future<void> setDarkMode(bool value) async {
    _darkMode = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark_mode', value);
    notifyListeners();
  }

  Future<void> restorePurchases() async {
    _message = 'No store products are configured for this build.';
    notifyListeners();
  }

  Future<void> _setDailyFreeLimit(int limitMs) async {
    _dailyLimitRevision++;
    _syncingDailyLimit = true;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final snapshot = await AndroidOpenVpnBridge.setDailyLimit(limitMs);
        _freeLimitMs = limitMs;
        if (snapshot.isNotEmpty) _applyStage(snapshot);
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final snapshot = await _method.invokeMapMethod<String, dynamic>(
          'setDailyLimit',
          {'limitMs': limitMs},
        );
        _freeLimitMs = limitMs;
        if (snapshot != null) _applyStage(snapshot);
      } else {
        _advanceFreeUsage(_now());
        _freeLimitMs = limitMs;
      }
      _queueFreeUsagePersistence();
      notifyListeners();
    } catch (_) {
      // Keep the last enforced allowance if the native service cannot update it.
      debugPrint('[VPN quota] daily limit synchronization failed');
    } finally {
      _syncingDailyLimit = false;
      _dailyLimitRevision++;
    }
  }

  Future<void> _loadSavedProfile() async {
    try {
      _profile = await _storage.read(key: _profileKey);
    } catch (_) {
      _profile = null;
    }
    final prefs = await SharedPreferences.getInstance();
    _selectedNode = prefs.getString('selected_vpn_node') ?? 'Auto select';
    final cachedLimit = prefs.getInt(_freeLimitMsKey);
    if (cachedLimit != null &&
        cachedLimit >= 0 &&
        cachedLimit <= 9223372036854000) {
      _freeLimitMs = cachedLimit;
    }
    _darkMode = prefs.getBool('dark_mode') ?? false;
    final connectedSinceMs = prefs.getInt(_connectedSinceKey);
    _connectedSince = connectedSinceMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(connectedSinceMs);
    _freeUsageDay = prefs.getString(_freeUsageDayKey);
    _freeUsedMs = (prefs.getInt(_freeUsedMsKey) ?? 0).clamp(0, 1 << 62).toInt();
    final checkpointMs = prefs.getInt(_freeCheckpointMsKey);
    _freeCheckpoint = checkpointMs == null
        ? _connectedSince
        : DateTime.fromMillisecondsSinceEpoch(checkpointMs);
    _freeCheckpointElapsedMs = _monotonicNowMs();
  }

  void _applyStage(
    dynamic value, {
    bool acceptDailyLimit = true,
    bool preserveDisconnectedSnapshot = false,
  }) {
    final stage = value is Map ? value['stage']?.toString() : value?.toString();
    if (stage == null) return;
    final preserveDisconnected =
        preserveDisconnectedSnapshot && stage == 'disconnected';
    if (value is Map) {
      final nativeDownload = value['downloadBytesPerSecond'];
      final nativeUpload = value['uploadBytesPerSecond'];
      if (!preserveDisconnected && nativeDownload is num) {
        _downloadBytesPerSecond = nativeDownload.toInt().clamp(0, 1 << 62);
      }
      if (!preserveDisconnected && nativeUpload is num) {
        _uploadBytesPerSecond = nativeUpload.toInt().clamp(0, 1 << 62);
      }
      final nativeDay = value['quotaDay']?.toString();
      final nativeUsed = value['quotaUsedMs'];
      final nativeLimit = value['quotaLimitMs'];
      if (const bool.fromEnvironment('VPN_CONFIG_DIAGNOSTICS') &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          (nativeLimit is int || nativeUsed is num || nativeDay != null)) {
        debugPrint(
          '[VPN quota diagnostic] source=native stage=$stage '
          'limitMs=${nativeLimit is int ? nativeLimit : 'missing'} '
          'usedMs=${nativeUsed is num ? nativeUsed : 'missing'} '
          'day=${nativeDay ?? 'missing'}',
        );
      }
      if ((defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          acceptDailyLimit &&
          !_syncingDailyLimit &&
          nativeLimit is int &&
          nativeLimit >= 0 &&
          nativeLimit <= 9223372036854000 &&
          nativeLimit != _freeLimitMs) {
        _freeLimitMs = nativeLimit;
        _queueFreeUsagePersistence();
      }
      final today = _dateKey(_now());
      if ((defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          nativeDay == today &&
          nativeUsed is num &&
          nativeUsed.isFinite) {
        final reported = nativeUsed.toInt().clamp(0, 1 << 62);
        final sameDay = _acceptedNativeQuotaDay == today;
        _freeUsageDay = today;
        _freeUsedMs = sameDay
            ? (_freeUsedMs > reported ? _freeUsedMs : reported)
            : reported;
        _acceptedNativeQuotaDay = today;
        _freeCheckpoint = _now();
        _freeCheckpointElapsedMs = _monotonicNowMs();
        _queueFreeUsagePersistence();
      }
      final nativeConnectedSince = value['connectedSince'];
      if (!preserveDisconnected &&
          nativeConnectedSince is num &&
          nativeConnectedSince > 0) {
        _connectedSince = DateTime.fromMillisecondsSinceEpoch(
          nativeConnectedSince.toInt(),
        );
      }
    }
    if (preserveDisconnected) {
      notifyListeners();
      return;
    }
    final wasConnected = isConnected;
    if (wasConnected && stage != 'connected') {
      _advanceFreeUsage(_now());
    }
    _stage = stage;
    if (stage == 'disconnected' || stage == 'error' || stage == 'invalid') {
      _activeNodeHost = null;
    }
    if (stage != 'connected') {
      _downloadBytesPerSecond = 0;
      _uploadBytesPerSecond = 0;
    }
    if (value is Map &&
        value['message'] is String &&
        (stage == 'error' || stage == 'invalid')) {
      _message = value['message'] as String;
    }
    if (stage == 'connected' ||
        stage == 'error' ||
        stage == 'invalid' ||
        stage == 'disconnected') {
      if (!(_attemptCompletion?.isCompleted ?? true)) {
        _attemptCompletion!.complete(stage);
      }
    }
    if (_stage == 'connected' && !wasConnected) {
      _quotaDisconnectStarted = false;
      final restoredSession = _connectedSince != null;
      _connectedSince ??= _now();
      if (!restoredSession) _freeCheckpoint = _now();
      if (!restoredSession) {
        _freeCheckpointElapsedMs = _monotonicNowMs();
      }
      _freeCheckpoint ??= _connectedSince;
      _advanceFreeUsage(_now());
      _updateElapsed();
      _queueConnectionStatePersistence(_connectedSince!.millisecondsSinceEpoch);
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        _updateElapsed();
        _advanceFreeUsage(_now());
        if (defaultTargetPlatform == TargetPlatform.iOS &&
            !_iosQuotaStatusProbeBusy) {
          _iosQuotaStatusProbeBusy = true;
          unawaited(
            _syncTunnelStatus().whenComplete(() {
              _iosQuotaStatusProbeBusy = false;
            }),
          );
        }
        notifyListeners();
        if (!_hasMembership &&
            defaultTargetPlatform != TargetPlatform.android &&
            dailyFreeTimeRemaining <= Duration.zero &&
            !_quotaDisconnectStarted) {
          _quotaDisconnectStarted = true;
          unawaited(disconnect());
        }
      });
    } else if (_stage != 'connected') {
      _timer?.cancel();
      _elapsed = Duration.zero;
      _connectedSince = null;
      _freeCheckpoint = _now();
      _freeCheckpointElapsedMs = _monotonicNowMs();
      _queueConnectionStatePersistence(null);
      if (stage == 'disconnected' || stage == 'error' || stage == 'invalid') {
        _quotaDisconnectStarted = false;
      }
    }
    notifyListeners();
  }

  void _advanceFreeUsage(DateTime now) {
    final today = _dateKey(now);
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        _acceptedNativeQuotaDay != null) {
      _freeCheckpoint = now;
      _freeCheckpointElapsedMs = _monotonicNowMs();
      return;
    }
    if (_hasMembership) {
      if (_freeUsageDay != today) {
        _freeUsageDay = today;
        _freeUsedMs = 0;
        _queueFreeUsagePersistence();
      }
      _freeCheckpoint = now;
      _freeCheckpointElapsedMs = _monotonicNowMs();
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      if (_freeUsageDay != today) {
        _freeUsageDay = today;
        _freeUsedMs = 0;
        _freeCheckpoint = now;
        _freeCheckpointElapsedMs = _monotonicNowMs();
        _queueFreeUsagePersistence();
      }
      return;
    }
    final checkpoint = _freeCheckpoint;
    if (_stage == 'connected' &&
        checkpoint != null &&
        now.isAfter(checkpoint)) {
      final elapsedNow = _monotonicNowMs();
      final elapsedCheckpoint = _freeCheckpointElapsedMs;
      final monotonicDelta =
          elapsedCheckpoint == null || elapsedNow < elapsedCheckpoint
          ? 0
          : elapsedNow - elapsedCheckpoint;
      final sameDay = _dateKey(checkpoint) == today;
      if (!sameDay) {
        _freeUsageDay = today;
        _freeUsedMs = 0;
      }
      final wallDuration = sameDay
          ? now.difference(checkpoint).inMilliseconds
          : now
                .difference(DateTime(now.year, now.month, now.day))
                .inMilliseconds;
      _freeUsedMs += wallDuration.clamp(0, monotonicDelta).toInt();
      _freeCheckpoint = now;
      _freeCheckpointElapsedMs = elapsedNow;
      _queueFreeUsagePersistence();
    } else if (_freeUsageDay != today) {
      _freeUsageDay = today;
      _freeUsedMs = 0;
      _freeCheckpoint = now;
      _freeCheckpointElapsedMs = _monotonicNowMs();
      _queueFreeUsagePersistence();
    } else if (checkpoint != null && now.isBefore(checkpoint)) {
      _freeCheckpoint = now;
      _freeCheckpointElapsedMs = _monotonicNowMs();
      _queueFreeUsagePersistence();
    }
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void _queueFreeUsagePersistence() {
    final limitMs = _freeLimitMs;
    final day = _freeUsageDay ?? _dateKey(_now());
    final usedMs = _freeUsedMs;
    final checkpointMs =
        _freeCheckpoint?.millisecondsSinceEpoch ??
        _now().millisecondsSinceEpoch;
    _persistConnectionState = _persistConnectionState.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_freeLimitMsKey, limitMs);
        await prefs.setString(_freeUsageDayKey, day);
        await prefs.setInt(_freeUsedMsKey, usedMs);
        await prefs.setInt(_freeCheckpointMsKey, checkpointMs);
      } catch (_) {
        // Tunnel state remains authoritative if local persistence fails.
      }
    });
  }

  void _updateElapsed() {
    final connectedSince = _connectedSince;
    if (_stage != 'connected' || connectedSince == null) {
      _elapsed = Duration.zero;
      return;
    }
    final elapsed = _now().difference(connectedSince);
    _elapsed = elapsed.isNegative ? Duration.zero : elapsed;
  }

  void _queueConnectionStatePersistence(int? epochMs) {
    _persistConnectionState = _persistConnectionState.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (epochMs == null) {
          await prefs.remove(_connectedSinceKey);
        } else {
          await prefs.setInt(_connectedSinceKey, epochMs);
        }
      } catch (_) {
        // The native tunnel remains authoritative if local persistence fails.
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _quotaRefreshTimer?.cancel();
    _stageSubscription?.cancel();
    membership?.removeListener(_onMembershipChanged);
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    super.dispose();
  }
}
