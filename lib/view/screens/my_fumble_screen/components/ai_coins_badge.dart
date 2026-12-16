import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/utils/style.dart';

/// Base44 AI credits badge — tilted gold ellipses + Great Vibes numerals.
class AiCoinsBadge extends StatelessWidget {
  const AiCoinsBadge({
    super.key,
    required this.count,
    this.onTap,
    this.padding = const EdgeInsets.only(right: 8),
  });

  final int count;
  final VoidCallback? onTap;

  /// Space around the coin. Detail screens that place the menu beside it
  /// pass [EdgeInsets.zero] so the two sit closer.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final label = count > 999 ? '999+' : '$count';

    return Padding(
      padding: padding,
      child: Tooltip(
        message: '$count AI credits',
        child: Material(
          color: AppColors.clear,
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: SizedBox(
              width: 64,
              height: 48,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const CustomPaint(
                    size: Size(64, 48),
                    painter: _CoinEllipsesPainter(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppStyle.fontFamilyScript,
                        fontFamilyFallback: const [
                          'Brush Script MT',
                          'cursive',
                          ...AppStyle.fontFamilyFallback,
                        ],
                        color: AppColors.textOnCoin,
                        fontSize: label.length >= 4 ? 22 : 28,
                        height: 1,
                        fontWeight: AppStyle.w400,
                        shadows: const [
                          Shadow(
                            color: Color(0xFF090909),
                            blurRadius: 10,
                          ),
                          Shadow(
                            color: Color(0xF2090909),
                            offset: Offset(0, 1),
                            blurRadius: 3,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoinEllipsesPainter extends CustomPainter {
  const _CoinEllipsesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 2);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-20 * math.pi / 180);
    canvas.translate(-center.dx, -center.dy);

    final rx = size.width * 0.34;
    final ry = size.height * 0.18;

    void ellipse(Offset c, Color color, double opacity, {bool stroke = false}) {
      final paint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..style = stroke ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = stroke ? 1.2 : 0;
      canvas.drawOval(
        Rect.fromCenter(center: c, width: rx * 2, height: ry * 2),
        paint,
      );
    }

    ellipse(center.translate(0, 3), const Color(0xFF7A5A1E), 0.6);
    ellipse(center.translate(0, 2), AppColors.primary, 0.45);
    ellipse(center, AppColors.primary, 0.5);
    ellipse(
      center,
      const Color(0xFF090908),
      0.35,
      stroke: true,
    );

    // Inner hole ring (slightly smaller).
    final hole = Paint()
      ..color = const Color(0xFF090908).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: rx * 2 * 0.73,
        height: ry * 2 * 0.66,
      ),
      hole,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
