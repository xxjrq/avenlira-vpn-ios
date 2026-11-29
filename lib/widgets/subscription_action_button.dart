import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class SubscriptionActionButton extends StatefulWidget {
  const SubscriptionActionButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.lightStyle,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final ButtonStyle? lightStyle;

  @override
  State<SubscriptionActionButton> createState() =>
      _SubscriptionActionButtonState();
}

class _SubscriptionActionButtonState extends State<SubscriptionActionButton> {
  final WidgetStatesController _statesController = WidgetStatesController();

  @override
  void initState() {
    super.initState();
    _statesController.addListener(_handleStateChange);
  }

  void _handleStateChange() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _statesController.removeListener(_handleStateChange);
    _statesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final isPressed = _statesController.value.contains(WidgetState.pressed);
    const darkEnabledInk = Color(0xff082437);
    const disabledFill = Color(0xff56616b);
    const lightEnabledColors = [Color(0xff117fa6), Color(0xff18739f)];
    const darkEnabledColors = [Color(0xff70e4ff), Color(0xff35bdeb)];
    final colors = !enabled
        ? const [disabledFill, disabledFill]
        : isDark
        ? darkEnabledColors
        : lightEnabledColors;
    final lightStyle = widget.lightStyle ?? const ButtonStyle();
    final lightShape = lightStyle.shape?.resolve(_statesController.value);
    final lightBorderRadius = lightShape is RoundedRectangleBorder
        ? lightShape.borderRadius
        : BorderRadius.circular(12);
    final style = isDark
        ? FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: enabled ? darkEnabledInk : const Color(0xffe0e5e9),
            disabledForegroundColor: const Color(0xffe0e5e9),
            shadowColor: Colors.transparent,
            elevation: 0,
            overlayColor: const Color(0xff082437).withValues(alpha: .12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          )
        : lightStyle.copyWith(
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            foregroundColor: const WidgetStatePropertyAll(Colors.white),
            shadowColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(0),
            shape:
                lightStyle.shape ??
                const WidgetStatePropertyAll<OutlinedBorder>(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                ),
          );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: isDark ? BorderRadius.circular(12) : lightBorderRadius,
        gradient: LinearGradient(colors: colors),
        border: isDark || !enabled
            ? null
            : Border.all(color: Colors.white.withValues(alpha: .28)),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color:
                      (isDark
                              ? const Color(0xff35bdeb)
                              : const Color(0xff117fa6))
                          .withValues(
                            alpha: isPressed
                                ? (isDark ? .10 : .08)
                                : (isDark ? .24 : .12),
                          ),
                  blurRadius: isPressed ? (isDark ? 9 : 4) : (isDark ? 18 : 9),
                  spreadRadius: 0,
                  offset: Offset(0, isPressed ? 1 : (isDark ? 3 : 2)),
                ),
              ]
            : null,
      ),
      child: FilledButton(
        statesController: _statesController,
        onPressed: widget.onPressed,
        style: style,
        child: widget.child,
      ),
    );
  }
}
