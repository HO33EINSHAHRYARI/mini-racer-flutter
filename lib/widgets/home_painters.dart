import 'dart:math';
import 'package:flutter/material.dart';
import '../engine/race_painter.dart';
import '../models/game_data.dart';

class SingleCarPainter extends CustomPainter {
  final CarSkin skin;
  final double animPhase;
  SingleCarPainter(this.skin, {this.animPhase = 0.0});

  @override
  void paint(Canvas canvas, Size size) {
    drawOpenWheelCar(canvas, size.width / 2, size.height / 2, 0, skin, 0.12, animPhase: animPhase);
  }

  @override
  bool shouldRepaint(covariant SingleCarPainter oldDelegate) =>
      oldDelegate.skin.id != skin.id || oldDelegate.animPhase != animPhase;
}

class RacingBgPainter extends CustomPainter {
  final double phase;
  RacingBgPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final linePaint = Paint()
      ..color = const Color(0x0F7C3AED)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 12; i++) {
      final t = (phase + i / 12.0) % 1.0;
      final y = t * (size.height + 120) - 60;
      final x = (i * 47.0) % size.width;
      canvas.drawLine(Offset(x, y), Offset(x - 28, y + 64), linePaint);
    }

    final cyanPaint = Paint()
      ..color = const Color(0x0B06B6D4)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 8; i++) {
      final t = (phase * 1.4 + i / 8.0) % 1.0;
      final y = t * (size.height + 100) - 50;
      final x = ((i * 73.0) + 30) % size.width;
      canvas.drawLine(Offset(x, y), Offset(x - 20, y + 48), cyanPaint);
    }
  }

  @override
  bool shouldRepaint(covariant RacingBgPainter oldDelegate) => oldDelegate.phase != phase;
}

class ShowroomBgPainter extends CustomPainter {
  final Color accent;
  const ShowroomBgPainter(this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < 3; i++) {
      final x0 = 18.0 + i * 44.0;
      final shaft = Path()
        ..moveTo(x0, 0)
        ..lineTo(x0 + 26, 0)
        ..lineTo(x0 + 90, size.height)
        ..lineTo(x0 + 46, size.height)
        ..close();
      canvas.drawPath(
        shaft,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: i == 1 ? 0.06 : 0.035),
              accent.withValues(alpha: 0.02),
              Colors.transparent,
            ],
          ).createShader(Offset.zero & size),
      );
    }
    final floorY = size.height * 0.72;
    canvas.drawLine(
      Offset(0, floorY),
      Offset(size.width, floorY),
      Paint()..color = const Color(0x1EA78BFA)..strokeWidth = 1.0,
    );
    final linePaint = Paint()..color = const Color(0x12C084FC)..strokeWidth = 0.8;
    for (int i = -3; i <= 5; i++) {
      final topX = size.width * 0.28 + i * 38.0;
      final botX = size.width * 0.28 + i * 64.0;
      canvas.drawLine(Offset(topX, floorY), Offset(botX, size.height), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant ShowroomBgPainter oldDelegate) => oldDelegate.accent != accent;
}

class TimerRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  const TimerRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (min(size.width, size.height) - 3) / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0x550B0618),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      2 * pi * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant TimerRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
