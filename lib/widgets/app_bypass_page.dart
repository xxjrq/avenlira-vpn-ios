import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_bypass.dart';
import '../theme/app_theme.dart';

/// Settings destination for choosing apps that should use their normal
/// network connection while the VPN is active.
class AppBypassPage extends StatefulWidget {
  const AppBypassPage({
    super.key,
    required this.onBack,
    required this.accent,
    this.text,
  });

  final VoidCallback onBack;
  final Color accent;
  final String Function(String text)? text;

  @override
  State<AppBypassPage> createState() => _AppBypassPageState();
}

class _AppBypassPageState extends State<AppBypassPage> {
  String _text(String value) => widget.text?.call(value) ?? value;
  List<AppBypassEntry> _apps = const [];
  Set<String> _selected = {};
  Set<String> _persistedSelection = {};
  int _selectionRevision = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (AppBypassService.isSupported) _load();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final apps = await AppBypassService.load();
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _selected = apps
            .where((app) => app.selected)
            .map((app) => app.packageName)
            .toSet();
        _persistedSelection = {..._selected};
        _loading = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message ?? 'Could not load apps';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load apps';
        _loading = false;
      });
    }
  }

  Future<void> _toggle(AppBypassEntry app, bool value) async {
    final next = {..._selected};
    if (value) {
      next.add(app.packageName);
    } else {
      next.remove(app.packageName);
    }
    final revision = ++_selectionRevision;
    final snapshot = {...next};
    setState(() => _selected = next);
    try {
      await AppBypassService.save(snapshot);
      _persistedSelection = snapshot;
      if (mounted) {
        if (revision == _selectionRevision) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _text('Saved. This takes effect the next time you connect.'),
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    } catch (error) {
      if (!mounted || revision != _selectionRevision) return;
      setState(() => _selected = {..._persistedSelection});
      final message = error is PlatformException
          ? error.message ?? 'Could not save app selection'
          : 'Could not save app selection';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppBypassService.isSupported) return _unsupported(context);
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: colors.page,
        systemNavigationBarDividerColor: colors.page,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: colors.page,
        appBar: AppBar(
          backgroundColor: widget.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          toolbarHeight: 48,
          centerTitle: true,
          leading: IconButton(
            onPressed: widget.onBack,
            icon: const Icon(Icons.chevron_left),
          ),
          title: Text(
            _text('App bypass'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w400),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : _apps.isEmpty
            ? Center(child: Text(_text('No apps found')))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                itemCount: _apps.length,
                itemBuilder: (context, index) {
                  final app = _apps[index];
                  return Card(
                    color: colors.surface,
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: ListTile(
                      minTileHeight: 64,
                      minVerticalPadding: 0,
                      contentPadding: const EdgeInsets.only(left: 12, right: 8),
                      onTap: () =>
                          _toggle(app, !_selected.contains(app.packageName)),
                      title: Text(
                        app.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: colors.ink),
                      ),
                      subtitle: Text(
                        app.packageName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                      leading: SizedBox(
                        width: 40,
                        height: 40,
                        child: app.icon == null
                            ? Icon(Icons.apps, color: widget.accent)
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  app.icon!,
                                  fit: BoxFit.cover,
                                ),
                              ),
                      ),
                      trailing: Transform.scale(
                        scale: 4 / 3,
                        child: Checkbox(
                          value: _selected.contains(app.packageName),
                          activeColor: widget.accent,
                          checkColor: Colors.white,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(7),
                          ),
                          side: BorderSide(color: colors.border, width: 1.5),
                          onChanged: (value) => _toggle(app, value ?? false),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _unsupported(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: colors.page,
        systemNavigationBarDividerColor: colors.page,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: colors.page,
        appBar: AppBar(
          backgroundColor: widget.accent,
          foregroundColor: Colors.white,
          centerTitle: true,
          title: Text(
            _text('App bypass'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          leading: IconButton(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(_text('Per-app VPN bypass is not available on iOS.')),
          ),
        ),
      ),
    );
  }
}
