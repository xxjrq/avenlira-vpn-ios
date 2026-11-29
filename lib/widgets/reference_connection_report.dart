import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import 'reference_native_ad_slot.dart';

/// A connection report page modeled on the reference app's report screen.
///
/// This widget owns the status-bar treatment and applies the top safe inset
/// inside its blue header. The containing route remains responsible for the
/// system navigation bar style.
class ReferenceConnectionReport extends StatelessWidget {
  const ReferenceConnectionReport({
    super.key,
    required this.accent,
    required this.nodeName,
    required this.elapsed,
    required this.onBack,
    required this.onShare,
  });

  final Color accent;
  final String nodeName;
  final Duration elapsed;
  final VoidCallback onBack;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final russian = Localizations.localeOf(context).languageCode == 'ru';
    final media = MediaQuery.of(context);
    final safeTop = media.padding.top;
    final textScale = media.textScaler.scale(1);
    final headerHeight = math.max(
      285.0,
      safeTop + 247.0 + (textScale - 1) * 24,
    );
    final pageGray = colors.page;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: accent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: colors.page,
        systemNavigationBarIconBrightness:
            Theme.of(context).brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarDividerColor: colors.page,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: pageGray,
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: headerHeight,
                      width: double.infinity,
                      color: accent,
                    ),
                    Positioned(
                      top: safeTop + 1,
                      left: 4,
                      child: IconButton(
                        onPressed: onBack,
                        icon: const Icon(Icons.close, color: Colors.white),
                        iconSize: 40,
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        tooltip: russian ? 'Закрыть отчёт' : 'Close report',
                      ),
                    ),
                    Positioned(
                      top: safeTop + 40,
                      left: 0,
                      right: 0,
                      child: const Center(
                        child: SizedBox(
                          width: 100,
                          height: 69,
                          child: CustomPaint(painter: _ReportSuccessMark()),
                        ),
                      ),
                    ),
                    Positioned(
                      top: safeTop + 123,
                      left: 12,
                      right: 12,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            russian ? 'Подключение установлено' : 'Connection Successful',
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w400,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: headerHeight - 75,
                        // The reference report keeps the native slot above
                        // its lower navigation/inset area, about 72 logical
                        // pixels from the screen edge on the captured device.
                        bottom: 72,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.max,
                        children: [
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: _ConnectionDetails(
                                nodeName: nodeName,
                                elapsed: elapsed,
                                russian: russian,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 326),
                              child: _ShareCard(onTap: onShare, russian: russian),
                            ),
                          ),
                          const Spacer(),
                          const ReferenceNativeAdSlot(
                            placement: ReferenceNativeAdPlacement.report,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionDetails extends StatelessWidget {
  const _ConnectionDetails({required this.nodeName, required this.elapsed, required this.russian});

  final String nodeName;
  final Duration elapsed;
  final bool russian;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style = TextStyle(color: colors.ink, fontSize: 18, height: 1.35);
    return Container(
      width: 280,
      padding: const EdgeInsets.fromLTRB(36, 21, 36, 21),
      decoration: BoxDecoration(
        color: colors.surface,
        boxShadow: [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 12,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(russian ? 'Отчёт о подключении' : 'Connection Report:', textAlign: TextAlign.center, style: style),
          const SizedBox(height: 10),
          // The backend's `alisaname` is the server display value and may be
          // an IP address. Do not present it as geolocation without a country
          // value from the API.
          _ReportRow(label: russian ? 'Сервер:' : 'Country:', value: nodeName, style: style),
          const SizedBox(height: 8),
          _ReportRow(
            label: russian ? 'Длительность:' : 'Duration:',
            value: _formatDuration(elapsed),
            style: style,
          ),
        ],
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.label,
    required this.value,
    required this.style,
  });

  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(label, maxLines: 1, softWrap: false, style: style),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.right,
            style: style,
          ),
        ),
      ),
    ],
  );
}

class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.onTap, required this.russian});

  final VoidCallback onTap;
  final bool russian;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          constraints: const BoxConstraints(minHeight: 90),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            border: Border.all(color: colors.border, width: 1),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colors.surfaceVariant,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.share_outlined,
                  color: AppPalette.success,
                  size: 40,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Transform.translate(
                  offset: Offset(0, -4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          russian ? 'Поделиться Avenlira VPN' : 'Share Avenlira VPN',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        russian ? 'Пригласите друзей попробовать Avenlira VPN' : 'Invite friends to try Avenlira VPN',
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 16,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.arrow_forward, color: colors.accent, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatDuration(Duration elapsed) {
  final totalSeconds = elapsed.inSeconds < 0 ? 0 : elapsed.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

class _ReportSuccessMark extends CustomPainter {
  const _ReportSuccessMark();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 100;
    final whiteStroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.2 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(50 * scale, 38 * scale),
        radius: 20 * scale,
      ),
      -1.1,
      5.38,
      false,
      whiteStroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(39 * scale, 38 * scale)
        ..lineTo(47 * scale, 46 * scale)
        ..lineTo(63 * scale, 30 * scale),
      whiteStroke,
    );

    final sparkles = <(Offset center, double radius)>[
      (Offset(14, 38), 3.0),
      (Offset(27, 17), 2.5),
      (Offset(44, 8), 2.0),
      (Offset(77, 12), 3.1),
      (Offset(91, 33), 2.9),
      (Offset(82, 57), 2.7),
      (Offset(23, 57), 2.5),
      (Offset(64, 62), 2.1),
      (Offset(17, 51), 1.9),
    ];
    for (final (center, radius) in sparkles) {
      final sparklePath = Path()
        ..moveTo((center.dx) * scale, (center.dy - radius * 3.2) * scale)
        ..lineTo(
          (center.dx + radius * .3) * scale,
          (center.dy - radius * .42) * scale,
        )
        ..lineTo((center.dx + radius * 3.2) * scale, center.dy * scale)
        ..lineTo(
          (center.dx + radius * .3) * scale,
          (center.dy + radius * .42) * scale,
        )
        ..lineTo(center.dx * scale, (center.dy + radius * 3.2) * scale)
        ..lineTo(
          (center.dx - radius * .3) * scale,
          (center.dy + radius * .42) * scale,
        )
        ..lineTo((center.dx - radius * 3.2) * scale, center.dy * scale)
        ..lineTo(
          (center.dx - radius * .3) * scale,
          (center.dy - radius * .42) * scale,
        )
        ..close();
      canvas.drawPath(
        sparklePath,
        Paint()..color = Colors.white.withValues(alpha: .86),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ReportSuccessMark oldDelegate) => false;
}
