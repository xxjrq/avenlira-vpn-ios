import 'dart:io';

class OperatingConfigResolver {
  static const defaultAutoStrategy = <dynamic>[
    {
      'type': 0,
      'profile': [
        {'port': null, 'protocol': 0, 'timeout': 15},
        {'port': null, 'protocol': 1, 'timeout': 15},
      ],
    },
  ];

  static List<dynamic>? resolveConnectProfile({
    required bool fieldPresent,
    required Object? rawValue,
    required List<dynamic> current,
    required bool currentIsResolved,
  }) {
    if (!fieldPresent || rawValue == null) {
      return currentIsResolved
          ? List<dynamic>.of(current)
          : List<dynamic>.of(defaultAutoStrategy);
    }
    if (rawValue is! List) return null;
    return List<dynamic>.of(rawValue);
  }
}

class VpnNode {
  const VpnNode({
    required this.name,
    required this.host,
    required this.isPro,
    this.isPreview = false,
    this.country = '',
    this.udpPorts = '',
    this.tcpPorts = '',
    this.id,
    this.locked,
  });

  final String name;
  final String host;
  final bool isPro;
  final bool isPreview;
  final String country;
  final String udpPorts;
  final String tcpPorts;
  final int? id;
  final bool? locked;

  factory VpnNode.fromJson(
    Map<String, dynamic> json, {
    required bool isPro,
    bool isPreview = false,
  }) => VpnNode(
    name: _nodeName(json, isPreview: isPreview),
    host: (json['host'] ?? '').toString().trim(),
    isPro: isPro,
    isPreview: isPreview,
    country: (json['country'] ?? '').toString().trim(),
    udpPorts: (json['oudpports'] ?? '').toString(),
    tcpPorts: (json['otcpports'] ?? '').toString(),
    id: int.tryParse('${json['id']}'),
    locked: json['locked'] is bool ? json['locked'] as bool : null,
  );
}

String _nodeName(Map<String, dynamic> json, {required bool isPreview}) {
  final country = (json['country'] ?? '').toString().trim();
  final city = (json['city'] ?? '').toString().trim();
  if (isPreview && city.isNotEmpty) {
    return country.isEmpty ? city : '$country · $city';
  }
  for (final key in ['alisaname', 'country', 'name']) {
    final value = json[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString().trim();
    }
  }
  return 'VPN server';
}

class VpnCandidate {
  const VpnCandidate({
    required this.port,
    required this.udp,
    required this.timeout,
  });
  final int port;
  final bool udp;
  final int timeout;
}

List<VpnCandidate> buildCandidates(VpnNode node, List<dynamic> strategies) {
  final udpCandidates = <VpnCandidate>[];
  VpnCandidate? firstTcp;
  for (final strategy in strategies) {
    if (strategy is! Map) continue;
    final profiles = strategy['profile'];
    if (profiles is! List) continue;
    for (final profile in profiles) {
      if (profile is! Map) continue;
      final protocol = int.tryParse('${profile['protocol']}');
      final udp = protocol == 0 || protocol == 2;
      if (!udp && protocol != 1) continue;
      final rawPorts = udp ? node.udpPorts : node.tcpPorts;
      final int? port;
      if (rawPorts.trim().isEmpty) {
        port = int.tryParse('${profile['port']}');
      } else {
        port = parsePorts(rawPorts).firstOrNull;
      }
      if (port == null || port < 1 || port > 65535) continue;
      final timeout = int.tryParse('${profile['timeout']}') ?? 15;
      final candidate = VpnCandidate(
        port: port,
        udp: udp,
        timeout: timeout < 15 ? 15 : timeout,
      );
      if (udp) {
        udpCandidates.add(candidate);
      } else {
        firstTcp ??= candidate;
      }
    }
  }
  return [...udpCandidates, ?firstTcp];
}

List<int> parsePorts(String raw) => raw
    .split(',')
    .map((part) => int.tryParse(part.trim()))
    .whereType<int>()
    .where((port) => port >= 1 && port <= 65535)
    .toList();

String createNodeProfile(String source, VpnNode node, VpnCandidate candidate) {
  if (!_isValidHost(node.host)) {
    throw const FormatException('Server host is invalid.');
  }
  final lines = source.split(RegExp(r'\r?\n'));
  var replaced = false;
  final result = <String>[];
  for (final line in lines) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.isNotEmpty && parts.first.toLowerCase() == 'remote') {
      if (!replaced) {
        result.add('remote ${node.host} ${candidate.port}');
        replaced = true;
      }
      continue;
    }
    if (parts.isNotEmpty && parts.first.toLowerCase() == 'proto') {
      result.add('proto ${candidate.udp ? 'udp' : 'tcp-client'}');
      continue;
    }
    result.add(line);
  }
  if (!replaced) result.insert(0, 'remote ${node.host} ${candidate.port}');
  if (!result.any((line) => line.trim().toLowerCase().startsWith('proto '))) {
    result.insert(0, 'proto ${candidate.udp ? 'udp' : 'tcp-client'}');
  }
  return result.join('\n');
}

bool _isValidHost(String host) {
  if (host.isEmpty || host != host.trim() || host.contains(RegExp(r'\s'))) {
    return false;
  }
  if (InternetAddress.tryParse(host) != null) return true;
  if (host.length > 253 || host.startsWith('.') || host.endsWith('.')) {
    return false;
  }
  final labels = host.split('.');
  return labels.every(
    (label) =>
        label.isNotEmpty &&
        label.length <= 63 &&
        RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$').hasMatch(label),
  );
}
