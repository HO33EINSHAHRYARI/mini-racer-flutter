import 'dart:math';
import 'package:flutter/material.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import 'track_builder.dart';

class SkidSegment {
  final double x1, y1, x2, y2, alpha;
  SkidSegment(this.x1, this.y1, this.x2, this.y2, this.alpha);
}

class RaceParticle {
  double x, y, vx, vy, life, maxLife, size;
  Color color;
  RaceParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.maxLife,
    required this.size,
    required this.color,
  });
}

Color shadeColor(Color c, int amt) {
  return Color.fromARGB(
    c.alpha,
    (c.red + amt).clamp(0, 255),
    (c.green + amt).clamp(0, 255),
    (c.blue + amt).clamp(0, 255),
  );
}

void drawOpenWheelCar(
  Canvas canvas,
  double x,
  double y,
  double angle,
  CarSkin skin,
  double wheelAngle, {
  double alpha = 1.0,
  String? label,
}) {
  canvas.save();
  canvas.translate(x, y);
  canvas.rotate(angle);
  canvas.scale(1.18, 1.18);

  final baseCol = skin.color.withOpacity(alpha);
  final accentCol = skin.stripe.withOpacity(alpha);
  final darkOutline = const Color(0xFF070A12).withOpacity(alpha);

  // 1. Soft ground shadow
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(0, 1.5), width: 44, height: 29),
    Paint()..color = Colors.black.withOpacity(0.48 * alpha),
  );

  // 2. Exposed A-Arm Suspension Wishbones (F1 open-wheel only)
  if (skin.style == 'f1') {
    final suspPaint = Paint()
      ..color = const Color(0xFF64748B).withOpacity(alpha)
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(9, -4), const Offset(11.5, -12.5), suspPaint);
    canvas.drawLine(const Offset(14, -3), const Offset(11.5, -12.5), suspPaint);
    canvas.drawLine(const Offset(9, 4), const Offset(11.5, 12.5), suspPaint);
    canvas.drawLine(const Offset(14, 3), const Offset(11.5, 12.5), suspPaint);
    canvas.drawLine(const Offset(-7, -5), const Offset(-11.5, -13), suspPaint);
    canvas.drawLine(const Offset(-14, -4), const Offset(-11.5, -13), suspPaint);
    canvas.drawLine(const Offset(-7, 5), const Offset(-11.5, 13), suspPaint);
    canvas.drawLine(const Offset(-14, 4), const Offset(-11.5, 13), suspPaint);
  }

  // 3. Tires (tucked for closed-wheel, wider for open-wheel/pickup)
  final tireY = skin.style == 'f1' ? 13.2 : (skin.style == 'pickup' ? 12.4 : 11.4);
  for (final wy in [-tireY, tireY]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-16.5, wy - 2.9, 10.2, 5.8), const Radius.circular(1.8)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-15.7, wy - 2.2, 8.6, 4.4), const Radius.circular(1.2)),
      Paint()..color = const Color(0xFF273043).withOpacity(alpha),
    );
  }
  final frontTireY = skin.style == 'f1' ? 12.6 : (skin.style == 'pickup' ? 12.0 : 11.0);
  for (final wy in [-frontTireY, frontTireY]) {
    canvas.save();
    canvas.translate(11.5, wy);
    canvas.rotate(wheelAngle);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-4.8, -2.6, 9.6, 5.2), const Radius.circular(1.6)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-4.1, -1.9, 8.2, 3.8), const Radius.circular(1.1)),
      Paint()..color = const Color(0xFF273043).withOpacity(alpha),
    );
    canvas.restore();
  }

  final bodyGrad = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [shadeColor(baseCol, 28), baseCol, shadeColor(baseCol, -34)],
  ).createShader(const Rect.fromLTWH(-20, -12, 42, 24));

  if (skin.style == 'f1') {
    // F1 Front Wing + Endplates
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(15.2, -11.2, 5.4, 22.4), const Radius.circular(1.8)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(15.8, -10.4, 4.2, 20.8), const Radius.circular(1.3)),
      Paint()..color = shadeColor(baseCol, -24),
    );
    canvas.drawRect(const Rect.fromLTWH(15.8, -10.4, 4.2, 2.0), Paint()..color = accentCol);
    canvas.drawRect(const Rect.fromLTWH(15.8, 8.4, 4.2, 2.0), Paint()..color = accentCol);

    // F1 Rear Wing
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-20.5, -11.8, 5.2, 23.6), const Radius.circular(1.8)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-19.8, -11.0, 3.8, 22.0), const Radius.circular(1.2)),
      Paint()..color = shadeColor(baseCol, -30),
    );
    canvas.drawRect(const Rect.fromLTWH(-19.8, -11.0, 3.8, 2.1), Paint()..color = accentCol);
    canvas.drawRect(const Rect.fromLTWH(-19.8, 8.9, 3.8, 2.1), Paint()..color = accentCol);
    canvas.drawRect(const Rect.fromLTWH(-20.6, -1.4, 1.8, 2.8), Paint()..color = const Color(0xFFEF4444).withOpacity(alpha));

    // F1 Sidepods + Needle Nose
    final podPathOut = Path()
      ..moveTo(-14.5, -7.2)
      ..quadraticBezierTo(-4, -10.8, 5, -8.5)
      ..lineTo(8, -4.5)
      ..lineTo(8, 4.5)
      ..lineTo(5, 8.5)
      ..quadraticBezierTo(-4, 10.8, -14.5, 7.2)
      ..close();
    canvas.drawPath(podPathOut, Paint()..color = darkOutline);
    final podPathIn = Path()
      ..moveTo(-13.7, -6.4)
      ..quadraticBezierTo(-4, -9.8, 4.4, -7.6)
      ..lineTo(7.2, -3.8)
      ..lineTo(7.2, 3.8)
      ..lineTo(4.4, 7.6)
      ..quadraticBezierTo(-4, 9.8, -13.7, 6.4)
      ..close();
    canvas.drawPath(podPathIn, Paint()..shader = bodyGrad);

    final noseOut = Path()
      ..moveTo(-15.5, -5.2)
      ..lineTo(4, -5.4)
      ..lineTo(21.5, -1.6)
      ..lineTo(21.5, 1.6)
      ..lineTo(4, 5.4)
      ..lineTo(-15.5, 5.2)
      ..close();
    canvas.drawPath(noseOut, Paint()..color = darkOutline);
    final noseIn = Path()
      ..moveTo(-14.8, -4.4)
      ..lineTo(3.8, -4.6)
      ..lineTo(20.6, -1.0)
      ..lineTo(20.6, 1.0)
      ..lineTo(3.8, 4.6)
      ..lineTo(-14.8, 4.4)
      ..close();
    canvas.drawPath(noseIn, Paint()..shader = bodyGrad);
    canvas.drawRect(const Rect.fromLTWH(6, -1.0, 13.5, 2.0), Paint()..color = accentCol);
  } else if (skin.style == 'cyber') {
    // Cyber Hypercar: Angular stealth wedge + glowing center spine
    final wedgeOut = Path()
      ..moveTo(-19.5, -10.5)
      ..lineTo(6, -11.2)
      ..lineTo(21.8, -4.5)
      ..lineTo(21.8, 4.5)
      ..lineTo(6, 11.2)
      ..lineTo(-19.5, 10.5)
      ..close();
    canvas.drawPath(wedgeOut, Paint()..color = darkOutline);
    final wedgeIn = Path()
      ..moveTo(-18.5, -9.5)
      ..lineTo(5.6, -10.2)
      ..lineTo(20.6, -3.8)
      ..lineTo(20.6, 3.8)
      ..lineTo(5.6, 10.2)
      ..lineTo(-18.5, 9.5)
      ..close();
    canvas.drawPath(wedgeIn, Paint()..shader = bodyGrad);
    canvas.drawRect(const Rect.fromLTWH(-17, -1.1, 35, 2.2), Paint()..color = accentCol);
    canvas.drawRect(const Rect.fromLTWH(-19.5, -8.5, 2.2, 17.0), Paint()..color = shadeColor(baseCol, -36));
  } else if (skin.style == 'muscle') {
    // Muscle Car: Broad squared body + twin racing stripes + hood blower
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-19.5, -11.4, 40.0, 22.8), const Radius.circular(4.2)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-18.6, -10.5, 38.2, 21.0), const Radius.circular(3.4)),
      Paint()..shader = bodyGrad,
    );
    // Twin stripes
    canvas.drawRect(const Rect.fromLTWH(-18, -3.4, 37, 2.2), Paint()..color = accentCol);
    canvas.drawRect(const Rect.fromLTWH(-18, 1.2, 37, 2.2), Paint()..color = accentCol);
    // Hood supercharger intake
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(7.5, -2.8, 6.5, 5.6), const Radius.circular(1.2)),
      Paint()..color = const Color(0xFFCBD5E1).withOpacity(alpha),
    );
  } else if (skin.style == 'rally') {
    // Rally Car: Boxy widebody + hood scoop + roof spotlights + rear spoiler
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-19.0, -11.2, 38.8, 22.4), const Radius.circular(5.0)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-18.0, -10.2, 36.8, 20.4), const Radius.circular(4.2)),
      Paint()..shader = bodyGrad,
    );
    // Hood scoop + rally lights
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(8.5, -3.2, 5.5, 6.4), const Radius.circular(1.5)),
      Paint()..color = shadeColor(baseCol, -35),
    );
    canvas.drawRect(const Rect.fromLTWH(-18.5, -9.5, 3.2, 19.0), Paint()..color = accentCol);
    final lightPaint = Paint()..color = const Color(0xFFFEF08A).withOpacity(alpha);
    for (final ly in [-3.2, 0.0, 3.2]) {
      canvas.drawCircle(Offset(19.0, ly), 1.1, lightPaint);
    }
  } else if (skin.style == 'pickup') {
    // Off-Road Trophy Truck: Rugged cab + rear cargo bed with spare tire
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-20.0, -11.6, 40.5, 23.2), const Radius.circular(4.0)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-19.0, -10.6, 38.5, 21.2), const Radius.circular(3.2)),
      Paint()..shader = bodyGrad,
    );
    // Rear cargo bed
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-17.8, -8.4, 12.2, 16.8), const Radius.circular(2.0)),
      Paint()..color = const Color(0xFF0F172A).withOpacity(alpha),
    );
    // Spare tire in bed
    canvas.drawCircle(const Offset(-11.8, 0), 4.6, Paint()..color = const Color(0xFF334155).withOpacity(alpha));
    canvas.drawCircle(const Offset(-11.8, 0), 2.1, Paint()..color = accentCol);
    // Front bullbar
    canvas.drawRect(const Rect.fromLTWH(18.5, -7.5, 2.0, 15.0), Paint()..color = accentCol);
  } else {
    // GT Supercar (default): Sleek aerodynamic shell + rear GT wing + side vents
    final gtOut = Path()
      ..moveTo(-19.0, -10.6)
      ..quadraticBezierTo(0, -12.0, 15.5, -9.2)
      ..quadraticBezierTo(21.5, -5.5, 21.5, 0)
      ..quadraticBezierTo(21.5, 5.5, 15.5, 9.2)
      ..quadraticBezierTo(0, 12.0, -19.0, 10.6)
      ..close();
    canvas.drawPath(gtOut, Paint()..color = darkOutline);
    final gtIn = Path()
      ..moveTo(-18.0, -9.6)
      ..quadraticBezierTo(0, -11.0, 14.8, -8.4)
      ..quadraticBezierTo(20.4, -4.8, 20.4, 0)
      ..quadraticBezierTo(20.4, 4.8, 14.8, 8.4)
      ..quadraticBezierTo(0, 11.0, -18.0, 9.6)
      ..close();
    canvas.drawPath(gtIn, Paint()..shader = bodyGrad);
    canvas.drawRect(const Rect.fromLTWH(6, -1.1, 13.0, 2.2), Paint()..color = accentCol);
    // Rear GT wing
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-20.2, -10.8, 3.6, 21.6), const Radius.circular(1.2)),
      Paint()..color = shadeColor(baseCol, -35),
    );
  }

  // 8. Teardrop Glass Canopy
  canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 15.2, height: 8.8), Paint()..color = darkOutline);
  canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 12.8, height: 6.8), Paint()..color = const Color(0xFF334155).withOpacity(alpha));
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(0.5, -1.0), width: 7.2, height: 2.6),
    Paint()..color = Colors.white.withOpacity(0.34 * alpha),
  );

  canvas.restore();

  if (label != null && label.isNotEmpty) {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: Colors.white.withOpacity(0.9),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    tp.paint(canvas, Offset(x - tp.width / 2, y - 30));
  }
}

class RacePainter extends CustomPainter {
  final BuiltTrack track;
  final double carX, carY, carAngle, carSpeed, wheelAngle;
  final double camX, camY, camShake;
  final CarSkin skin;
  final List<SkidSegment> skidSegments;
  final List<RaceParticle> particles;
  final GhostData? activeGhost;
  final double raceElapsedSec;
  final bool isRacing;

  RacePainter({
    required this.track,
    required this.carX,
    required this.carY,
    required this.carAngle,
    required this.carSpeed,
    required this.wheelAngle,
    required this.camX,
    required this.camY,
    required this.camShake,
    required this.skin,
    required this.skidSegments,
    required this.particles,
    required this.activeGhost,
    required this.raceElapsedSec,
    required this.isRacing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final env = track.config.env;
    final bgCol = env == 'dirt' ? const Color(0xFF3B2B1D) : (env == 'track' ? const Color(0xFF0F2017) : const Color(0xFF111622));
    canvas.drawRect(Offset.zero & size, Paint()..color = bgCol);

    final rng = Random();
    final sx = (rng.nextDouble() - 0.5) * camShake;
    final sy = (rng.nextDouble() - 0.5) * camShake;

    final baseScale = (min(size.width, size.height) / 600).clamp(0.70, 1.0);
    final speedZoom = 1 - ((carSpeed / 620) * 0.07).clamp(0.0, 0.07);
    final camScale = baseScale * speedZoom;

    canvas.save();
    canvas.translate(size.width / 2 + sx, size.height / 2 + sy);
    canvas.scale(camScale, camScale);
    canvas.translate(-camX, -camY);

    final pts = track.pts;
    final path = Path()..moveTo(pts[0].x, pts[0].y);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].x, pts[i].y);
    }
    path.close();

    final shoulderCol = env == 'dirt' ? const Color(0xFF8C5E35) : (env == 'track' ? const Color(0xFFE11D48) : const Color(0xFF334155));
    final roadCol = env == 'dirt' ? const Color(0xFF634227) : (env == 'track' ? const Color(0xFF1E2432) : const Color(0xFF252B3B));

    // Barrier shadow + curbs
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withOpacity(0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth + 70
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = shoulderCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth + 52
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = roadCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Checkered Start/Finish Line
    final sp = pts[0];
    canvas.save();
    canvas.translate(sp.x, sp.y);
    canvas.rotate(atan2(sp.ty, sp.tx));
    const sq = 10.0;
    final rows = (track.config.roadWidth / sq).floor();
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < 2; c++) {
        canvas.drawRect(
          Rect.fromLTWH(c * sq - sq, -track.config.roadWidth / 2 + r * sq, sq, sq),
          Paint()..color = (r + c) % 2 == 0 ? Colors.white : const Color(0xFF0F172A),
        );
      }
    }
    canvas.restore();

    // Ribbon Skid Marks
    final skidPaint = Paint()
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    for (final sm in skidSegments) {
      skidPaint.color = const Color(0xFF0A0C12).withOpacity(sm.alpha);
      canvas.drawLine(Offset(sm.x1, sm.y1), Offset(sm.x2, sm.y2), skidPaint);
    }

    // 3D Extruded Scenery Props
    for (final pr in track.props) {
      if (pr.kind == 'tree') {
        canvas.drawCircle(Offset(pr.x + 4, pr.y + 5), pr.w * 0.42, Paint()..color = Colors.black.withOpacity(0.34));
        canvas.drawCircle(
          Offset(pr.x, pr.y),
          pr.w * 0.42,
          Paint()..color = env == 'dirt' ? const Color(0xFF78716C) : const Color(0xFF166534),
        );
      } else {
        final dxCam = (pr.x - camX) * 0.04;
        final dyCam = (pr.y - camY) * 0.04;
        canvas.drawRect(
          Rect.fromLTWH(pr.x - pr.w / 2 + 5, pr.y - pr.h / 2 + 6, pr.w, pr.h),
          Paint()..color = Colors.black.withOpacity(0.40),
        );
        canvas.drawRect(
          Rect.fromLTWH(pr.x - pr.w / 2, pr.y - pr.h / 2, pr.w, pr.h),
          Paint()..color = env == 'street' ? const Color(0xFF0F172A) : (env == 'dirt' ? const Color(0xFF44403C) : const Color(0xFF1E293B)),
        );
        canvas.drawRect(
          Rect.fromLTWH(pr.x + dxCam - pr.w / 2, pr.y + dyCam - pr.h / 2, pr.w, pr.h),
          Paint()..color = env == 'street' ? (pr.shade == 0 ? const Color(0xFF1E293B) : const Color(0xFF263248)) : (env == 'dirt' ? const Color(0xFF57534E) : const Color(0xFF334155)),
        );
        if (env == 'street' && pr.litSeed % 2 == 0) {
          canvas.drawRect(
            Rect.fromLTWH(pr.x + dxCam - pr.w / 2 + 6, pr.y + dyCam - pr.h / 2 + 6, 6, 4),
            Paint()..color = pr.litSeed % 4 == 0 ? const Color(0x8C38BDF8) : const Color(0x8CFBBF24),
          );
        }
      }
    }

    // Particles
    for (final p in particles) {
      final op = (p.life / p.maxLife).clamp(0.0, 1.0);
      canvas.drawCircle(Offset(p.x, p.y), p.size, Paint()..color = p.color.withOpacity(op * 0.65));
    }

    // Ghost Car (#1 Server Record) — visible on starting grid during countdown too
    if (activeGhost != null && activeGhost!.frames.length >= 2) {
      final gp = _sampleGhost(activeGhost!, raceElapsedSec);
      if (gp != null) {
        final gSkin = kCarSkins.firstWhere((s) => s.id == activeGhost!.car, orElse: () => kCarSkins[1]);
        drawOpenWheelCar(canvas, gp.x, gp.y, gp.a, gSkin, 0, alpha: 0.44, label: activeGhost!.player);
      }
    }

    // Player Car
    drawOpenWheelCar(canvas, carX, carY, carAngle, skin, wheelAngle);

    canvas.restore();
  }

  ({double x, double y, double a})? _sampleGhost(GhostData g, double timeSec) {
    final frames = g.frames;
    if (timeSec <= frames.first[0]) return (x: frames.first[1], y: frames.first[2], a: frames.first[3]);
    if (timeSec >= frames.last[0]) return (x: frames.last[1], y: frames.last[2], a: frames.last[3]);
    for (int i = 0; i < frames.length - 1; i++) {
      final f0 = frames[i];
      final f1 = frames[i + 1];
      if (timeSec >= f0[0] && timeSec <= f1[0]) {
        final span = (f1[0] - f0[0]) == 0 ? 1.0 : (f1[0] - f0[0]);
        final t = (timeSec - f0[0]) / span;
        final da = atan2(sin(f1[3] - f0[3]), cos(f1[3] - f0[3]));
        return (
          x: f0[1] + (f1[1] - f0[1]) * t,
          y: f0[2] + (f1[2] - f0[2]) * t,
          a: f0[3] + da * t,
        );
      }
    }
    return null;
  }

  @override
  bool shouldRepaint(covariant RacePainter oldDelegate) => true;
}

class TrackPreviewPainter extends CustomPainter {
  final BuiltTrack track;
  final Color strokeColor;
  TrackPreviewPainter(this.track, {this.strokeColor = const Color(0xFFFF4500)});

  @override
  void paint(Canvas canvas, Size size) {
    final b = track.bounds;
    const pad = 8.0;
    final scale = min((size.width - pad * 2) / (b.width == 0 ? 1 : b.width), (size.height - pad * 2) / (b.height == 0 ? 1 : b.height));
    final ox = (size.width - b.width * scale) / 2 - b.left * scale;
    final oy = (size.height - b.height * scale) / 2 - b.top * scale;

    final path = Path();
    for (int i = 0; i < track.pts.length; i += 2) {
      final mx = track.pts[i].x * scale + ox;
      final my = track.pts[i].y * scale + oy;
      if (i == 0) path.moveTo(mx, my);
      else path.lineTo(mx, my);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant TrackPreviewPainter oldDelegate) => oldDelegate.track.config.id != track.config.id;
}

class MinimapPainter extends CustomPainter {
  final BuiltTrack track;
  final double carX, carY, carAngle;
  MinimapPainter({required this.track, required this.carX, required this.carY, required this.carAngle});

  @override
  void paint(Canvas canvas, Size size) {
    final b = track.bounds;
    const pad = 10.0;
    final scale = min((size.width - pad * 2) / (b.width == 0 ? 1 : b.width), (size.height - pad * 2) / (b.height == 0 ? 1 : b.height));
    final ox = (size.width - b.width * scale) / 2 - b.left * scale;
    final oy = (size.height - b.height * scale) / 2 - b.top * scale;

    final path = Path();
    for (int i = 0; i < track.pts.length; i += 2) {
      final mx = track.pts[i].x * scale + ox;
      final my = track.pts[i].y * scale + oy;
      if (i == 0) path.moveTo(mx, my);
      else path.lineTo(mx, my);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withOpacity(0.36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );

    canvas.save();
    canvas.translate(carX * scale + ox, carY * scale + oy);
    canvas.rotate(carAngle);
    final arrow = Path()
      ..moveTo(5.2, 0)
      ..lineTo(-3.8, -3.5)
      ..lineTo(-2, 0)
      ..lineTo(-3.8, 3.5)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF7C3AED));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MinimapPainter oldDelegate) => true;
}
