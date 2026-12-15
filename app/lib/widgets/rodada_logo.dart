import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Orange rounded square with the MotoVerse motorbike mark.
class RodadaLogo extends StatelessWidget {
  const RodadaLogo({
    super.key,
    required this.size,
    required this.radius,
    required this.iconSize,
    this.glow = false,
  });

  final double size;
  final double radius;
  final double iconSize;

  /// Adds the soft orange shadow used on the intro.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: glow
            ? const [
                BoxShadow(
                  color: Color(0x73FF7A2F),
                  blurRadius: 40,
                  offset: Offset(0, 10),
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: CustomPaint(
        size: Size.square(iconSize),
        painter: const _MotorbikePainter(),
      ),
    );
  }
}

/// Draws the 24x24 motorbike icon from the design (two wheels and a frame).
class _MotorbikePainter extends CustomPainter {
  const _MotorbikePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.scale(scale);
    final paint = Paint()
      ..color = AppColors.background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(const Offset(6, 16), 3.5, paint);
    canvas.drawCircle(const Offset(18, 16), 3.5, paint);
    final frame = Path()
      ..moveTo(6, 16)
      ..lineTo(11, 9)
      ..lineTo(15, 9)
      ..lineTo(18, 16)
      ..moveTo(9, 9)
      ..lineTo(12, 9);
    canvas.drawPath(frame, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
