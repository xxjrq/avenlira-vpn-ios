import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../services/aegis_api.dart';

class IosVpnHome extends StatefulWidget {
  const IosVpnHome({
    super.key,
    required this.preferences,
    required this.privacyPolicy,
    required this.termsOfUse,
  });

  final SharedPreferences preferences;
  final Uri privacyPolicy;
  final Uri termsOfUse;

  @override
  State<IosVpnHome> createState() => _IosVpnHomeState();
}

class _IosVpnHomeState extends State<IosVpnHome> {
  static const _disclosureKey = 'ios_vpn_disclosure_v1';
  late final AppController _controller = AppController(api: AegisApi());
  late bool _accepted = widget.preferences.getBool(_disclosureKey) ?? false;
  bool _saving = false;
  String? _startupError;

  @override
  void initState() {
    super.initState();
    if (_accepted) unawaited(_start());
  }

  Future<void> _accept() async {
    setState(() => _saving = true);
    try {
      if (!await widget.preferences.setBool(_disclosureKey, true)) {
        throw StateError('Could not save the privacy notice preference.');
      }
    } on Object {
      if (mounted) {
        setState(() => _saving = false);
        _showMessage('Could not save your choice. Try again.');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _accepted = true);
    await _start();
  }

  Future<void> _start() async {
    try {
      await _controller.initialize();
    } on Object {
      if (mounted) {
        setState(() => _startupError = 'Could not start the VPN service.');
      }
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object {
      // Show the same error for a rejected or unavailable external launch.
    }
    if (mounted) _showMessage('Could not open the link.');
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avenlira VPN')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _accepted ? _dashboard() : _disclosure(),
          ),
        ),
      ),
    );
  }

  Widget _disclosure() {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
      children: [
        Icon(
          Icons.privacy_tip_outlined,
          size: 52,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: 24),
        Text('Before you connect', style: theme.textTheme.headlineMedium),
        const SizedBox(height: 16),
        const Text(
          'Avenlira sends a randomly generated installation ID, app and iOS '
          'versions, language and region, and request timing and VPN status to '
          'its service to load server settings and establish a connection. The '
          'service also receives the IP address used to make those requests.',
        ),
        const SizedBox(height: 12),
        const Text(
          'When connected, the selected VPN server processes network traffic '
          'to route it. The app uses time spent connected to count down your '
          'daily allowance. No account or purchase is required.',
        ),
        const SizedBox(height: 12),
        const Text(
          'Service logs are kept for one month. We do not sell your data.',
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _saving ? null : _accept,
          child: const Text('Continue'),
        ),
        TextButton(
          onPressed: () => _open(widget.privacyPolicy),
          child: const Text('Privacy policy'),
        ),
      ],
    );
  }

  Widget _dashboard() {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final connected = _controller.isConnected;
        final busy = _controller.isConnecting;
        final loading = _controller.loading;
        final ready = _controller.configReady;
        final allowance = _controller.dailyFreeTimeRemaining;
        final freeNodes = _controller.nodes
            .where(
              (node) => !node.isPro && !node.isPreview && node.host.isNotEmpty,
            )
            .toList();
        final status = switch (_controller.stage) {
          'disconnecting' => 'Disconnecting',
          _ when connected => 'Connected',
          _ when busy => 'Connecting',
          _ when loading => 'Loading servers',
          _ => 'Disconnected',
        };
        final selected = freeNodes.indexWhere(
          (node) => node.host == _controller.selectedNodeHost,
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      connected ? Icons.shield : Icons.shield_outlined,
                      color: colors.primary,
                      size: 42,
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        status,
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      connected && selected >= 0
                          ? 'Using server ${selected + 1}'
                          : 'Free VPN access',
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed:
                            busy ||
                                (!connected &&
                                    (!ready || allowance == Duration.zero))
                            ? null
                            : connected
                            ? _controller.disconnect
                            : _controller.connect,
                        icon: const Icon(Icons.power_settings_new),
                        label: Text(connected ? 'Disconnect' : 'Connect VPN'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            if ((_startupError ?? _controller.message)
                case final String message)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(message),
              ),
            const SizedBox(height: 24),
            Text('Daily allowance', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${allowance.inHours} hr ${allowance.inMinutes.remainder(60)} min remaining',
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Free servers',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh servers',
                  onPressed: busy || loading
                      ? null
                      : _controller.refreshDirectory,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (!loading && freeNodes.isEmpty)
              const Text('No servers are available. Refresh to try again.'),
            for (final (index, node) in freeNodes.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                selected: selected == index,
                enabled: !busy && !connected,
                leading: const Icon(Icons.dns_outlined),
                title: Text('Server ${index + 1}'),
                trailing: selected == index
                    ? const Icon(Icons.check_circle)
                    : null,
                onTap: () => _controller.selectNode(node.host),
              ),
            const SizedBox(height: 16),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => _open(widget.privacyPolicy),
                  child: const Text('Privacy policy'),
                ),
                TextButton(
                  onPressed: () => _open(widget.termsOfUse),
                  child: const Text('Terms of use'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
