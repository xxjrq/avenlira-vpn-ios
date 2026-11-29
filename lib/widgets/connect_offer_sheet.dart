import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// The choice made in the pre-connect offer.
enum ReferenceConnectOfferChoice { free, premium }

/// Shows the offer shown before starting a VPN connection.
///
/// A `null` result means the user dismissed the sheet and should not connect.
Future<ReferenceConnectOfferChoice?> showReferenceConnectOffer(
  BuildContext context,
) {
  return showModalBottomSheet<ReferenceConnectOfferChoice>(
    context: context,
    isScrollControlled: true,
    // Let the sheet extend under the system navigation bar; the sheet itself
    // paints that inset white so its total height matches the reference.
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x52000000),
    builder: (context) => const _ReferenceConnectOfferSheet(),
  );
}

class _ReferenceConnectOfferSheet extends StatelessWidget {
  const _ReferenceConnectOfferSheet();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final russian = Localizations.localeOf(context).languageCode == 'ru';
    final bottomInset = media.viewPadding.bottom;
    final bodyHeight = math.max(
      0.0,
      math.min(415.0, media.size.height - bottomInset),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: colors.surface,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: SizedBox(
        height: bodyHeight + bottomInset,
        child: Material(
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            children: [
              SizedBox(
                height: bodyHeight,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 32,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Align(
                              alignment: Alignment.topCenter,
                              child: Container(
                                width: 42,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: colors.border,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: Semantics(
                                button: true,
                                label: russian ? 'Закрыть' : 'Close',
                                child: IconButton(
                                  tooltip: russian ? 'Закрыть' : 'Close',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 32,
                                    height: 32,
                                  ),
                                  onPressed: () => Navigator.of(context).pop(),
                                  style: IconButton.styleFrom(
                                    backgroundColor: colors.surfaceVariant,
                                    foregroundColor: colors.muted,
                                    fixedSize: const Size(32, 32),
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: colors.surfaceVariant,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.key_rounded,
                          size: 42,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        russian ? 'Подключиться к VPN' : 'Connect to VPN',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.ink,
                          fontSize: 24,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        russian
                            ? 'Посмотрите короткую рекламу для бесплатного подключения.\nОформите Pro для доступа без рекламы и ограничений.'
                            : 'Watch a short ad to connect for free.\n'
                                  'Go Premium for unlimited, ad-free access.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _ChoiceButton(
                        label: russian ? 'Подключить Pro' : 'Get Premium',
                        background: colors.accent,
                        foreground: isDark ? colors.page : Colors.white,
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(ReferenceConnectOfferChoice.premium),
                      ),
                      const SizedBox(height: 10),
                      _ChoiceButton(
                        label: russian
                            ? 'Продолжить бесплатно'
                            : 'Continue for free',
                        background: colors.surfaceVariant,
                        foreground: colors.accent,
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(ReferenceConnectOfferChoice.free),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        russian
                            ? 'Перед подключением будет показана короткая реклама'
                            : 'A short ad plays before you connect',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: bottomInset),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 56,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    ),
  );
}
