import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import 'track_builder.dart';

final Map<String, ui.Image> carSpriteCache = {};
final Map<String, ui.ImageShader> _asphaltShaderCache = {};
final Set<String> _asphaltShaderLoading = {};
final Float64List _identityMatrix4 = Float64List.fromList([
  1, 0, 0, 0,
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

void _ensureAsphaltShader(String env) {
  if (_asphaltShaderCache.containsKey(env) || _asphaltShaderLoading.contains(env)) return;
  _asphaltShaderLoading.add(env);

  const size = 128;
  final pixels = Uint8List(size * size * 4);
  final rng = Random(env == 'dirt' ? 771 : (env == 'track' ? 313 : 509));

  final baseR = env == 'dirt' ? 24 : (env == 'track' ? 27 : 32);
  final baseG = env == 'dirt' ? 21 : (env == 'track' ? 33 : 38);
  final baseB = env == 'dirt' ? 42 : (env == 'track' ? 47 : 54);

  for (int i = 0; i < size * size; i++) {
    int delta = rng.nextInt(15) - 7; // subtle tarmac grain
    final roll = rng.nextInt(100);
    if (roll < 3) {
      delta += env == 'dirt' ? 20 : 14; // wet specular / mineral aggregate fleck
    } else if (roll < 7) {
      delta -= env == 'dirt' ? 12 : 11; // dark micro-pore
    }
    final o = i * 4;
    pixels[o] = (baseR + delta).clamp(0, 255);
    pixels[o + 1] = (baseG + delta).clamp(0, 255);
    pixels[o + 2] = (baseB + delta + (env == 'dirt' ? 6 : 1)).clamp(0, 255);
    pixels[o + 3] = 255;
  }

  ui.decodeImageFromPixels(pixels, size, size, ui.PixelFormat.rgba8888, (img) {
    _asphaltShaderCache[env] = ui.ImageShader(
      img,
      TileMode.repeated,
      TileMode.repeated,
      _identityMatrix4,
    );
    img.dispose();
    _asphaltShaderLoading.remove(env);
  });
}

final Map<String, TextPainter> _carLabelTpCache = {};
final Map<int, TextPainter> _avatarIconTpCache = {};

({double x, double y, double a})? sampleGhostFrame(GhostData g, double timeSec) {
  final frames = g.frames;
  if (frames.length < 2) return null;
  if (timeSec <= frames.first[0]) return (x: frames.first[1], y: frames.first[2], a: frames.first[3]);
  if (timeSec >= frames.last[0]) return (x: frames.last[1], y: frames.last[2], a: frames.last[3]);
  int lo = 0;
  int hi = frames.length - 2;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final t0 = frames[mid][0];
    final t1 = frames[mid + 1][0];
    if (timeSec < t0) {
      hi = mid - 1;
    } else if (timeSec > t1) {
      lo = mid + 1;
    } else {
      final f0 = frames[mid];
      final f1 = frames[mid + 1];
      final span = (t1 - t0) == 0 ? 1.0 : (t1 - t0);
      final t = (timeSec - t0) / span;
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

Future<void>? _spritesLoadingFuture;

Future<void> preloadCarSprites() {
  return _spritesLoadingFuture ??= () async {
    try {
      for (final sk in kCarSkins) {
        final asset = sk.topAsset;
        if (asset == null || carSpriteCache.containsKey(sk.id)) continue;
        ui.Codec? codec;
        try {
          final data = await rootBundle.load(asset);
          codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
          final frame = await codec.getNextFrame();
          carSpriteCache[sk.id] = frame.image;
        } catch (_) {
        } finally {
          codec?.dispose();
        }
      }
    } finally {
      _spritesLoadingFuture = null;
    }
  }();
}

class SkidSegment {
  final double x1, y1, x2, y2, alpha;
  final Color color;
  SkidSegment(this.x1, this.y1, this.x2, this.y2, this.alpha, {this.color = const Color(0xFF0A0C12)});
}

class RaceParticle {
  double x, y, vx, vy, life, maxLife, size, growRate;
  bool isSmoke;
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
    this.growRate = 0.0,
    this.isSmoke = false,
  });
}

Color shadeColor(Color c, int amt) {
  return Color.fromARGB(
    (c.a * 255.0).round().clamp(0, 255),
    ((c.r * 255.0).round() + amt).clamp(0, 255),
    ((c.g * 255.0).round() + amt).clamp(0, 255),
    ((c.b * 255.0).round() + amt).clamp(0, 255),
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
  double flameIntensity = 0.0,
  bool headlights = false,
  bool braking = false,
  double animPhase = 0.0,
  String? avatarId,
  ui.Image? avatarImage,
}) {
  canvas.save();
  canvas.translate(x, y);
  canvas.rotate(angle);
  canvas.scale(1.18, 1.18);

  if (headlights) {
    // Dual forward headlight cones onto dark asphalt
    for (final hy in [-8.5, 8.5]) {
      final beam = Path()
        ..moveTo(20, hy - 2.5)
        ..lineTo(138, hy - 26)
        ..lineTo(138, hy + 26)
        ..lineTo(20, hy + 2.5)
        ..close();
      canvas.drawPath(
        beam,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0x40E0F2FE), Color(0x16BAE6FD), Color(0x00BAE6FD)],
            stops: [0.0, 0.45, 1.0],
          ).createShader(Rect.fromLTWH(20, hy - 26, 118, 52)),
      );
      canvas.drawCircle(Offset(21, hy), 2.3, Paint()..color = const Color(0xFFE0F2FE));
    }
  }

  if (braking) {
    // Dual red tail/brake lights + soft red glow
    for (final by in [-7.5, 7.5]) {
      canvas.drawCircle(
        Offset(-24.5, by),
        9.0,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0x70EF4444), Color(0x00EF4444)],
          ).createShader(Rect.fromCircle(center: Offset(-24.5, by), radius: 9.0)),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(-23.5, by), width: 3.0, height: 4.5), const Radius.circular(1.2)),
        Paint()..color = const Color(0xFFFF3B30),
      );
    }
  } else {
    // Subtle always-on rear position lights so cars look live on dark asphalt
    for (final by in [-7.2, 7.2]) {
      canvas.drawCircle(
        Offset(-24.0, by),
        5.0,
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0x38EF4444).withValues(alpha: 0.25 * alpha), const Color(0x00EF4444)],
          ).createShader(Rect.fromCircle(center: Offset(-24.0, by), radius: 5.0)),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(-23.0, by), width: 2.2, height: 3.4), const Radius.circular(1.0)),
        Paint()..color = const Color(0xCCEF4444).withValues(alpha: 0.78 * alpha),
      );
    }
  }

  final sprite = carSpriteCache[skin.id];
  if (sprite != null) {
    if (skin.isPremiumOnly) {
      final p = 0.5 + 0.5 * sin(animPhase * 2 * pi);
      final baseHue = (animPhase * 360) % 360;
      final c1 = HSVColor.fromAHSV(1.0, baseHue, 0.95, 1.0).toColor();
      final c2 = HSVColor.fromAHSV(1.0, (baseHue + 90) % 360, 0.95, 1.0).toColor();
      final c3 = HSVColor.fromAHSV(1.0, (baseHue + 180) % 360, 0.95, 1.0).toColor();
      final c4 = HSVColor.fromAHSV(1.0, (baseHue + 270) % 360, 0.95, 1.0).toColor();

      // 1. Wide flowing multi-color asphalt light pool (SweepGradient + soft blur)
      final poolRect = Rect.fromCenter(center: Offset.zero, width: 88 + p * 6, height: 54 + p * 5);
      canvas.drawOval(
        poolRect,
        Paint()
          ..shader = SweepGradient(
            transform: GradientRotation(animPhase * 2 * pi),
            colors: [
              c1.withValues(alpha: (0.42 + 0.14 * p) * alpha),
              c2.withValues(alpha: (0.42 + 0.14 * p) * alpha),
              c3.withValues(alpha: (0.42 + 0.14 * p) * alpha),
              c4.withValues(alpha: (0.42 + 0.14 * p) * alpha),
              c1.withValues(alpha: (0.42 + 0.14 * p) * alpha),
            ],
          ).createShader(poolRect)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
      );

      // 2. Smooth inner oval RGB glow matching the outer halo (no boxy edges)
      final innerRect = Rect.fromCenter(center: Offset.zero, width: 60 + p * 4, height: 30 + p * 2);
      canvas.drawOval(
        innerRect,
        Paint()
          ..shader = SweepGradient(
            transform: GradientRotation(animPhase * 2 * pi),
            colors: [
              c1.withValues(alpha: (0.52 + 0.12 * p) * alpha),
              c2.withValues(alpha: (0.52 + 0.12 * p) * alpha),
              c3.withValues(alpha: (0.52 + 0.12 * p) * alpha),
              c4.withValues(alpha: (0.52 + 0.12 * p) * alpha),
              c1.withValues(alpha: (0.52 + 0.12 * p) * alpha),
            ],
          ).createShader(innerRect)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );

      // 3. Center chassis contact shadow so light clearly spills from beneath the car
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 54, height: 20),
        Paint()..color = Colors.black.withValues(alpha: 0.52 * alpha),
      );
    } else {
      // Grounding for free cars: soft matching single-color underglow + realistic asphalt contact shadow
      final accent = skin.color;
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 66, height: 34),
        Paint()
          ..color = accent.withValues(alpha: 0.20 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(-2.0, 2.5), width: 60, height: 26),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.44 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(-1.0, 1.5), width: 52, height: 20),
        Paint()..color = Colors.black.withValues(alpha: 0.56 * alpha),
      );
    }
    // Sleek dual afterburner exhaust plumes when at high speed
    if (flameIntensity > 0.12) {
      final fLen = 10.0 + flameIntensity * 16.0;
      final outerCol = const Color(0xFF38BDF8).withValues(alpha: (0.65 * flameIntensity * alpha).clamp(0.0, 1.0));
      final coreCol = Colors.white.withValues(alpha: (0.90 * flameIntensity * alpha).clamp(0.0, 1.0));
      for (final ey in [-5.0, 5.0]) {
        final outer = Path()
          ..moveTo(-25, ey - 2.6)
          ..lineTo(-25 - fLen, ey)
          ..lineTo(-25, ey + 2.6)
          ..close();
        canvas.drawPath(outer, Paint()..color = outerCol..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0));
        final inner = Path()
          ..moveTo(-25, ey - 1.3)
          ..lineTo(-25 - fLen * 0.65, ey)
          ..lineTo(-25, ey + 1.3)
          ..close();
        canvas.drawPath(inner, Paint()..color = coreCol);
      }
    }
    canvas.rotate(pi / 2);
    final sz = 86.0 * skin.topScale;
    final src = Rect.fromLTWH(0, 0, sprite.width.toDouble(), sprite.height.toDouble());
    final dst = Rect.fromCenter(center: Offset.zero, width: sz * 1.16, height: sz);
    canvas.drawImageRect(
      sprite,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
    canvas.restore();
  } else {
  canvas.scale(1.16, 1.16);

  final baseCol = skin.color.withValues(alpha: alpha);
  final accentCol = skin.stripe.withValues(alpha: alpha);
  final darkOutline = const Color(0xFF070A12).withValues(alpha: alpha);
  final isLiveF1 = skin.spriteSlug == null;
  final pulse = 0.5 + 0.5 * sin(animPhase * 2 * pi);
  final sweepT = (animPhase * 1.25) % 1.0;

  final ({Color c1, Color c2, Color c3, Color dark, Color vein, Color flameOut, Color flameIn}) livePal = switch (skin.id) {
    'f1_crimson' => (
        c1: const Color(0xFFEF4444),
        c2: const Color(0xFFF97316),
        c3: const Color(0xFFFBBF24),
        dark: const Color(0xFF2B0909),
        vein: const Color(0xFFFECACA),
        flameOut: const Color(0xCCFB923C),
        flameIn: const Color(0xFFFEF08A),
      ),
    'f1_emerald' => (
        c1: const Color(0xFF10B981),
        c2: const Color(0xFF22C55E),
        c3: const Color(0xFF34D399),
        dark: const Color(0xFF052E16),
        vein: const Color(0xFFA7F3D0),
        flameOut: const Color(0xCC10B981),
        flameIn: const Color(0xFFD1FAE5),
      ),
    'f1_amber' => (
        c1: const Color(0xFFF59E0B),
        c2: const Color(0xFFEA580C),
        c3: const Color(0xFFFDE047),
        dark: const Color(0xFF291704),
        vein: const Color(0xFFFEF3C7),
        flameOut: const Color(0xCCF59E0B),
        flameIn: const Color(0xFFFEF9C3),
      ),
    'f1_violet' => (
        c1: const Color(0xFF8B5CF6),
        c2: const Color(0xFFEC4899),
        c3: const Color(0xFFC084FC),
        dark: const Color(0xFF1E0B36),
        vein: const Color(0xFFF5D0FE),
        flameOut: const Color(0xCCA855F7),
        flameIn: const Color(0xFFFCE7F3),
      ),
    'f1_gold' => (
        c1: const Color(0xFFFBBF24),
        c2: const Color(0xFFFDE047),
        c3: const Color(0xFFD97706),
        dark: const Color(0xFF261803),
        vein: const Color(0xFFFEF9C3),
        flameOut: const Color(0xCCFBBF24),
        flameIn: const Color(0xFFFFFFFF),
      ),
    'f1_obsidian' => (
        c1: Color.lerp(const Color(0xFF1F1638), const Color(0xFF92400E), pulse)!,
        c2: const Color(0xFFFBBF24),
        c3: const Color(0xFFA855F7),
        dark: const Color(0xFF090612),
        vein: Color.lerp(const Color(0xFFFDE047), const Color(0xFFFFFFFF), pulse)!,
        flameOut: const Color(0xCCFBBF24),
        flameIn: const Color(0xFFFEF08A),
      ),
    'f1_galaxy' => (
        c1: HSVColor.fromAHSV(1.0, (265 + animPhase * 120) % 360, 0.85, 0.96).toColor(),
        c2: HSVColor.fromAHSV(1.0, (195 + animPhase * 120) % 360, 0.90, 0.98).toColor(),
        c3: const Color(0xFFE879F9),
        dark: const Color(0xFF120829),
        vein: Color.lerp(const Color(0xFF22D3EE), const Color(0xFFF0ABFC), pulse)!,
        flameOut: const Color(0xCCE879F9),
        flameIn: const Color(0xFFA5F3FC),
      ),
    _ => (
        c1: const Color(0xFF38BDF8),
        c2: const Color(0xFF2563EB),
        c3: const Color(0xFFA855F7),
        dark: const Color(0xFF1E1B4B),
        vein: const Color(0xFFE0F2FE),
        flameOut: const Color(0xCC06B6D4),
        flameIn: const Color(0xFFE0F2FE),
      ),
  };

  // 1. Soft ground shadow (+ GPU-friendly RadialGradient neon underglow for custom F1 cars)
  if (isLiveF1) {
    final glowCol = Color.lerp(livePal.c1, livePal.c3, pulse)!;
    final glowRect = Rect.fromCenter(center: const Offset(0, 1.0), width: 54 + pulse * 5, height: 36 + pulse * 4);
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowCol.withValues(alpha: (0.44 + 0.18 * pulse) * alpha),
            glowCol.withValues(alpha: 0.0),
          ],
        ).createShader(glowRect),
    );
  }
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(0, 1.5), width: 44, height: 29),
    Paint()..color = Colors.black.withValues(alpha: 0.48 * alpha),
  );

  // High-speed exhaust flame (or idle plasma glow for custom F1 cars)
  if (flameIntensity > 0.02 || isLiveF1) {
    final effFlame = isLiveF1 ? max(flameIntensity, 0.22 + 0.20 * pulse) : flameIntensity;
    final len = 6.5 + effFlame * 11.5;
    final outerFlame = Path()
      ..moveTo(-20.2, -3.0)
      ..lineTo(-20.2 - len, 0)
      ..lineTo(-20.2, 3.0)
      ..close();
    canvas.drawPath(
      outerFlame,
      Paint()..color = (isLiveF1 ? livePal.flameOut : const Color(0xCCFB923C)).withValues(alpha: 0.85 * alpha),
    );
    final innerFlame = Path()
      ..moveTo(-20.2, -1.5)
      ..lineTo(-20.2 - len * 0.62, 0)
      ..lineTo(-20.2, 1.5)
      ..close();
    canvas.drawPath(
      innerFlame,
      Paint()..color = (isLiveF1 ? livePal.flameIn : const Color(0xFF7C3AED)).withValues(alpha: 0.92 * alpha),
    );
  }

  // 2. Exposed A-Arm Suspension Wishbones
  final suspPaint = Paint()
    ..color = const Color(0xFF64748B).withValues(alpha: alpha)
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

  // 3. 4 Chunky Open-Wheel Tires
  for (final wy in [-13.2, 13.2]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-16.5, wy - 2.9, 10.2, 5.8), const Radius.circular(1.8)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-15.7, wy - 2.2, 8.6, 4.4), const Radius.circular(1.2)),
      Paint()..color = const Color(0xFF273043).withValues(alpha: alpha),
    );
    if (isLiveF1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-14.8, wy - 0.8, 6.8, 1.6), const Radius.circular(0.8)),
        Paint()..color = Color.lerp(livePal.c1, livePal.c3, pulse)!.withValues(alpha: 0.88 * alpha),
      );
    }
  }
  for (final wy in [-12.6, 12.6]) {
    canvas.save();
    canvas.translate(11.5, wy);
    canvas.rotate(wheelAngle);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-4.8, -2.6, 9.6, 5.2), const Radius.circular(1.6)),
      Paint()..color = darkOutline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-4.1, -1.9, 8.2, 3.8), const Radius.circular(1.1)),
      Paint()..color = const Color(0xFF273043).withValues(alpha: alpha),
    );
    if (isLiveF1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(-3.2, -0.7, 6.4, 1.4), const Radius.circular(0.7)),
        Paint()..color = Color.lerp(livePal.c1, livePal.c3, pulse)!.withValues(alpha: 0.88 * alpha),
      );
    }
    canvas.restore();
  }

  // 4. Front Wing + Endplates
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(15.2, -11.2, 5.4, 22.4), const Radius.circular(1.8)),
    Paint()..color = darkOutline,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(15.8, -10.4, 4.2, 20.8), const Radius.circular(1.3)),
    Paint()
      ..shader = isLiveF1
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(livePal.c1, livePal.c3, pulse)!.withValues(alpha: alpha),
                livePal.dark.withValues(alpha: alpha),
                Color.lerp(livePal.c3, livePal.c1, pulse)!.withValues(alpha: alpha),
              ],
            ).createShader(const Rect.fromLTWH(15.8, -10.4, 4.2, 20.8))
          : null
      ..color = isLiveF1 ? Colors.white : shadeColor(baseCol, -24),
  );
  canvas.drawRect(const Rect.fromLTWH(15.8, -10.4, 4.2, 2.0), Paint()..color = accentCol);
  canvas.drawRect(const Rect.fromLTWH(15.8, 8.4, 4.2, 2.0), Paint()..color = accentCol);

  // 5. Rear Wing + Endplates + Central F1 Rain Light
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(-20.5, -11.8, 5.2, 23.6), const Radius.circular(1.8)),
    Paint()..color = darkOutline,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(-19.8, -11.0, 3.8, 22.0), const Radius.circular(1.2)),
    Paint()
      ..shader = isLiveF1
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(livePal.c3, livePal.c1, pulse)!.withValues(alpha: alpha),
                livePal.dark.withValues(alpha: alpha),
                Color.lerp(livePal.c1, livePal.c3, pulse)!.withValues(alpha: alpha),
              ],
            ).createShader(const Rect.fromLTWH(-19.8, -11.0, 3.8, 22.0))
          : null
      ..color = isLiveF1 ? Colors.white : shadeColor(baseCol, -30),
  );
  canvas.drawRect(const Rect.fromLTWH(-19.8, -11.0, 3.8, 2.1), Paint()..color = accentCol);
  canvas.drawRect(const Rect.fromLTWH(-19.8, 8.9, 3.8, 2.1), Paint()..color = accentCol);
  canvas.drawRect(const Rect.fromLTWH(-20.6, -1.4, 1.8, 2.8), Paint()..color = const Color(0xFFEF4444).withValues(alpha: alpha));

  // 6. Sculpted Sidepods
  final podPathOut = Path()
    ..moveTo(-14.5, -7.2)
    ..quadraticBezierTo(-4, -10.8, 5, -8.5)
    ..lineTo(8, -4.5)
    ..lineTo(8, 4.5)
    ..lineTo(5, 8.5)
    ..quadraticBezierTo(-4, 10.8, -14.5, 7.2)
    ..close();
  canvas.drawPath(podPathOut, Paint()..color = darkOutline);

  final podGrad = isLiveF1
      ? LinearGradient(
          begin: Alignment(-1.0 + sweepT * 1.4, -1.0),
          end: Alignment(0.2 + sweepT * 1.4, 1.0),
          colors: [
            Color.lerp(livePal.c1, livePal.c3, pulse)!.withValues(alpha: alpha),
            livePal.c2.withValues(alpha: alpha),
            livePal.c1.withValues(alpha: alpha),
            livePal.dark.withValues(alpha: alpha),
          ],
          stops: const [0.0, 0.35, 0.65, 1.0],
        ).createShader(const Rect.fromLTWH(-16, -11, 38, 22))
      : LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [shadeColor(baseCol, 28), baseCol, shadeColor(baseCol, -34)],
        ).createShader(const Rect.fromLTWH(-15, -10, 24, 20));

  final podPathIn = Path()
    ..moveTo(-13.7, -6.4)
    ..quadraticBezierTo(-4, -9.8, 4.4, -7.6)
    ..lineTo(7.2, -3.8)
    ..lineTo(7.2, 3.8)
    ..lineTo(4.4, 7.6)
    ..quadraticBezierTo(-4, 9.8, -13.7, 6.4)
    ..close();
  canvas.drawPath(podPathIn, Paint()..shader = podGrad);

  // 7. Central Tapered Monocoque & Needle Nose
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
  canvas.drawPath(noseIn, Paint()..shader = podGrad);

  if (isLiveF1) {
    // Live glowing aero veins & fast RadialGradient sheen on custom F1/Rally cars
    final veinCol = Color.lerp(livePal.vein, Colors.white, pulse)!.withValues(alpha: 0.90 * alpha);
    final veinPaint = Paint()
      ..color = veinCol
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-12, -5.8), const Offset(3.5, -6.8), veinPaint);
    canvas.drawLine(const Offset(-12, 5.8), const Offset(3.5, 6.8), veinPaint);
    canvas.drawLine(const Offset(5.5, -1.2), const Offset(19.6, -0.5), veinPaint);
    canvas.drawLine(const Offset(5.5, 1.2), const Offset(19.6, 0.5), veinPaint);

    // Sweeping specular energy pulse along chassis
    final sweepX = -15.0 + sweepT * 34.0;
    final sweepRect = Rect.fromCenter(center: Offset(sweepX, 0), width: 12.0, height: 8.5);
    canvas.drawOval(
      sweepRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.42 * alpha),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(sweepRect),
    );
  } else {
    canvas.drawRect(const Rect.fromLTWH(6, -1.0, 13.5, 2.0), Paint()..color = accentCol);
  }

  if (skin.style == 'rally') {
    final lightPaint = Paint()..color = const Color(0xFFFEF08A).withValues(alpha: alpha);
    for (final ly in [-2.4, 0.0, 2.4]) {
      canvas.drawCircle(Offset(19.2, ly), 1.0, lightPaint);
    }
  }

  // 8. Cockpit + Driver Helmet + Halo Bar (for custom F1 cars) or Glass Canopy
  if (isLiveF1) {
    // Carbon center spine strip on nose
    canvas.drawPath(
      Path()
        ..moveTo(-14.0, -2.1)
        ..lineTo(18.5, -0.7)
        ..lineTo(18.5, 0.7)
        ..lineTo(-14.0, 2.1)
        ..close(),
      Paint()..color = const Color(0xFF0F172A).withValues(alpha: 0.82 * alpha),
    );
    // Open cockpit tub
    canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 13.4, height: 7.4), Paint()..color = darkOutline);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 11.2, height: 5.6), Paint()..color = const Color(0xFF090D16).withValues(alpha: alpha));
    // Driver helmet
    canvas.drawCircle(const Offset(-2.6, 0), 2.5, Paint()..color = livePal.c1.withValues(alpha: alpha));
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(-2.2, 0), radius: 2.0),
      -0.8,
      1.6,
      false,
      Paint()
        ..color = const Color(0xFF0F172A).withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    // Y-shaped F1 Halo safety bar
    final haloPaint = Paint()
      ..color = const Color(0xFF1E293B).withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(4.8, 0), const Offset(-0.5, 0), haloPaint);
    canvas.drawArc(Rect.fromCenter(center: const Offset(-1.6, 0), width: 10.6, height: 6.4), -1.4, 2.8, false, haloPaint);
    // Subtle neon trim on halo
    canvas.drawLine(
      const Offset(4.4, 0),
      const Offset(0.5, 0),
      Paint()
        ..color = livePal.vein.withValues(alpha: 0.75 * alpha)
        ..strokeWidth = 0.7
        ..strokeCap = StrokeCap.round,
    );
  } else {
    canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 15.2, height: 8.8), Paint()..color = darkOutline);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-1.5, 0), width: 12.8, height: 6.8), Paint()..color = const Color(0xFF334155).withValues(alpha: alpha));
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0.5, -1.0), width: 7.2, height: 2.6),
      Paint()..color = Colors.white.withValues(alpha: 0.34 * alpha),
    );
  }

  canvas.restore();
  }

  if (label != null && label.isNotEmpty) {
    final av = (avatarId != null && avatarId.isNotEmpty)
        ? kDriverAvatars.firstWhere(
            (a) => a.id == avatarId,
            orElse: () => kDriverAvatars[hashString(label) % kDriverAvatars.length],
          )
        : kDriverAvatars[hashString(label) % kDriverAvatars.length];
    final tp = _carLabelTpCache.putIfAbsent(label, () {
      if (_carLabelTpCache.length > 24) _carLabelTpCache.clear();
      return TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'Peyda',
            color: Colors.white.withValues(alpha: 0.96),
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
    });

    final pillW = tp.width + 32;
    const pillH = 22.0;
    const cy = -34.0;
    final rect = Rect.fromCenter(center: Offset(x, y + cy), width: pillW, height: pillH);
    final pillRRect = RRect.fromRectAndRadius(rect, const Radius.circular(99));

    // Drop shadow + gradient pill
    canvas.drawRRect(pillRRect.shift(const Offset(0, 2)), Paint()..color = const Color(0x66000000));
    canvas.drawRRect(
      pillRRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xEE1E1E28), Color(0xEE101016)],
        ).createShader(rect),
    );
    canvas.drawRRect(
      pillRRect,
      Paint()
        ..color = av.c1.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Pointer triangle toward the opponent car
    final tri = Path()
      ..moveTo(x - 3.5, y + cy + pillH / 2 - 0.5)
      ..lineTo(x + 3.5, y + cy + pillH / 2 - 0.5)
      ..lineTo(x, y + cy + pillH / 2 + 4.0)
      ..close();
    canvas.drawPath(tri, Paint()..color = av.c1.withValues(alpha: 0.9));

    // Avatar circle with white ring (gallery photo when available, else icon)
    final avCenter = Offset(x - pillW / 2 + 12, y + cy);
    canvas.drawCircle(avCenter, 8.2, Paint()..color = av.c1);
    if (avatarImage != null) {
      final dstRect = Rect.fromCircle(center: avCenter, radius: 8.2);
      final srcRect = Rect.fromLTWH(0, 0, avatarImage.width.toDouble(), avatarImage.height.toDouble());
      canvas.save();
      canvas.clipPath(Path()..addOval(dstRect));
      canvas.drawImageRect(
        avatarImage,
        srcRect,
        dstRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    } else {
      final iconTp = _avatarIconTpCache.putIfAbsent(av.icon.codePoint, () {
        return TextPainter(
          text: TextSpan(
            text: String.fromCharCode(av.icon.codePoint),
            style: TextStyle(
              fontSize: 10.0,
              fontFamily: av.icon.fontFamily,
              package: av.icon.fontPackage,
              color: Colors.white,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
      });
      iconTp.paint(canvas, Offset(avCenter.dx - iconTp.width / 2, avCenter.dy - iconTp.height / 2));
    }
    canvas.drawCircle(
      avCenter,
      8.2,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    tp.paint(canvas, Offset(avCenter.dx + 12, y + cy - tp.height / 2));
  }
}

class RacePainter extends CustomPainter {
  static final Expando<Path> _redCurbCache = Expando<Path>('redCurbPath');
  static final Expando<({ui.Picture picture, bool hasShader})> _staticTrackCache =
      Expando<({ui.Picture picture, bool hasShader})>('staticTrackPicture');

  static void disposeStaticCache(BuiltTrack track) {
    final prev = _staticTrackCache[track];
    if (prev != null) {
      prev.picture.dispose();
      _staticTrackCache[track] = null;
    }
  }

  static Path _getRedCurbPath(BuiltTrack track, Path centerline) {
    final cached = _redCurbCache[track];
    if (cached != null) return cached;
    final out = Path();
    const dashLen = 22.0;
    const gapLen = 22.0;
    for (final metric in centerline.computeMetrics()) {
      double d = 0.0;
      while (d < metric.length) {
        final end = (d + dashLen).clamp(0.0, metric.length);
        out.addPath(metric.extractPath(d, end), Offset.zero);
        d += dashLen + gapLen;
      }
    }
    _redCurbCache[track] = out;
    return out;
  }

  final BuiltTrack track;
  final double carX, carY, carAngle, carSpeed, wheelAngle;
  final double camX, camY, camShake;
  final CarSkin skin;
  final List<SkidSegment> skidSegments;
  final List<RaceParticle> particles;
  final GhostData? activeGhost;
  final ui.Image? ghostAvatarImage;
  final double raceElapsedSec;
  final bool isRacing;
  final double entryZoom;
  final bool isBraking;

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
    this.ghostAvatarImage,
    required this.raceElapsedSec,
    required this.isRacing,
    this.entryZoom = 1.0,
    this.isBraking = false,
  });

  static final Random _shakeRng = Random();

  @override
  void paint(Canvas canvas, Size size) {
    final env = track.config.env;
    final bgCol = env == 'dirt' ? const Color(0xFF0A0614) : (env == 'track' ? const Color(0xFF0B0914) : const Color(0xFF100E18));
    canvas.drawRect(Offset.zero & size, Paint()..color = bgCol);

    final sx = camShake > 0 ? (_shakeRng.nextDouble() - 0.5) * camShake : 0.0;
    final sy = camShake > 0 ? (_shakeRng.nextDouble() - 0.5) * camShake : 0.0;

    final baseScale = (min(size.width, size.height) / 600).clamp(0.70, 1.0);
    final speedZoom = 1 - ((carSpeed / 620) * 0.07).clamp(0.0, 0.07);
    final camScale = baseScale * speedZoom * entryZoom;

    canvas.save();
    canvas.translate(size.width / 2 + sx, size.height / 2 + sy);
    canvas.scale(camScale, camScale);
    canvas.translate(-camX, -camY);

    _ensureAsphaltShader(env);
    final hasShader = _asphaltShaderCache[env] != null;
    var staticEntry = _staticTrackCache[track];
    if (staticEntry == null || (!staticEntry.hasShader && hasShader)) {
      staticEntry?.picture.dispose();
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(recorder);
      _drawStaticTrack(recCanvas, env);
      final pic = recorder.endRecording();
      staticEntry = (picture: pic, hasShader: hasShader);
      _staticTrackCache[track] = staticEntry;
    }
    canvas.drawPicture(staticEntry.picture);

    // Ribbon Skid / Neon Drift Trails
    final skidPaint = Paint()
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round;
    for (final sm in skidSegments) {
      skidPaint.color = sm.color.withValues(alpha: sm.alpha);
      canvas.drawLine(Offset(sm.x1, sm.y1), Offset(sm.x2, sm.y2), skidPaint);
    }

    // Particles (Ultra-soft shapeless misty smoke over black skid marks + crisp sparks)
    for (final p in particles) {
      final t = (p.life / p.maxLife).clamp(0.0, 1.0);
      if (p.isSmoke) {
        final fadeIn = ((1.0 - t) / 0.14).clamp(0.0, 1.0);
        final op = (t * 0.37 * fadeIn).clamp(0.0, 0.37);
        final rect = Rect.fromCircle(center: Offset(p.x, p.y), radius: p.size);
        canvas.drawCircle(
          Offset(p.x, p.y),
          p.size,
          Paint()
            ..shader = RadialGradient(
              colors: [
                p.color.withValues(alpha: op),
                p.color.withValues(alpha: op * 0.52),
                p.color.withValues(alpha: op * 0.13),
                Colors.transparent,
              ],
              stops: const [0.0, 0.27, 0.62, 1.0],
            ).createShader(rect),
        );
      } else {
        canvas.drawCircle(Offset(p.x, p.y), p.size, Paint()..color = p.color.withValues(alpha: t * 0.88));
      }
    }

    // Ghost Car (#1 Server Record) — visible on starting grid during countdown too
    if (activeGhost != null && activeGhost!.frames.length >= 2) {
      final gp = sampleGhostFrame(activeGhost!, raceElapsedSec);
      if (gp != null) {
        final gSkin = kCarSkins.firstWhere((s) => s.id == activeGhost!.car, orElse: () => kCarSkins.first);
        drawOpenWheelCar(
          canvas,
          gp.x,
          gp.y,
          gp.a,
          gSkin,
          0,
          alpha: 0.44,
          label: activeGhost!.player,
          animPhase: (raceElapsedSec * 0.45) % 1.0,
          avatarId: activeGhost!.avatarId,
          avatarImage: ghostAvatarImage,
        );
      }
    }

    // Player Car
    final flame = (isRacing && carSpeed > 440)
        ? ((carSpeed - 440) / 160).clamp(0.0, 1.0) * (0.72 + 0.28 * sin(raceElapsedSec * 36))
        : 0.0;
    drawOpenWheelCar(
      canvas,
      carX,
      carY,
      carAngle,
      skin,
      wheelAngle,
      flameIntensity: flame,
      headlights: false,
      braking: isBraking,
      animPhase: (raceElapsedSec * 0.45) % 1.0,
    );

    canvas.restore();
  }

  /// Renders static track geometry, curbs, start line, lamps, and tire stacks
  /// once into a [ui.Picture] so per-frame painting only replays the cache.
  void _drawStaticTrack(Canvas canvas, String env) {
    final pts = track.pts;
    final path = Path()..moveTo(pts[0].x, pts[0].y);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].x, pts[i].y);
    }
    path.close();

    final shoulderCol = env == 'dirt' ? const Color(0xFF160E2B) : const Color(0xFF141824);
    final barrierRimCol = env == 'dirt' ? const Color(0xFF321E5A) : const Color(0xFF283044);
    final roadCol = env == 'dirt'
        ? const Color(0xFF18152A)
        : (env == 'track' ? const Color(0xFF1A202E) : const Color(0xFF1F2535));
    final edgeLineCol = env == 'dirt'
        ? const Color(0x5CC084FC)
        : (env == 'track' ? const Color(0x52F8FAFC) : const Color(0x44E2E8F0));

    // Outer ambient drop shadow + barrier rail + runoff apron
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.62)
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth + 44
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = barrierRimCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth + 30
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = shoulderCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth + 24
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Smooth Racing Curbs (Purple & White for rainy neon drift, Red & White otherwise)
    final curbW = track.config.roadWidth + 15;
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFF8FAFC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = curbW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final redCurbPath = _getRedCurbPath(track, path);
    canvas.drawPath(
      redCurbPath,
      Paint()
        ..color = env == 'dirt' ? const Color(0xFF9333EA) : const Color(0xFFDC2626)
        ..style = PaintingStyle.stroke
        ..strokeWidth = curbW
        ..strokeCap = StrokeCap.butt
        ..strokeJoin = StrokeJoin.round,
    );

    // Asphalt / Dirt Road Surface with procedural aggregate grain shader
    final roadShader = _asphaltShaderCache[env];
    final roadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = track.config.roadWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (roadShader != null) {
      roadPaint.shader = roadShader;
    } else {
      roadPaint.color = roadCol;
    }
    canvas.drawPath(path, roadPaint);

    // Crisp Track Edge Boundary Lines (left & right stripes)
    canvas.drawPath(
      path,
      Paint()
        ..color = edgeLineCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = track.config.roadWidth - 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final innerRoadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = track.config.roadWidth - 7.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (roadShader != null) {
      innerRoadPaint.shader = roadShader;
    } else {
      innerRoadPaint.color = roadCol;
    }
    canvas.drawPath(path, innerRoadPaint);

    // Dashed Center Line
    final dashPaint = Paint()
      ..color = env == 'dirt'
          ? const Color(0x44C084FC)
          : Colors.white.withValues(alpha: env == 'track' ? 0.13 : 0.20)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < pts.length; i += 4) {
      final p0 = pts[i];
      final p1 = pts[(i + 2) % pts.length];
      canvas.drawLine(Offset(p0.x, p0.y), Offset(p1.x, p1.y), dashPaint);
    }

    // Crisp Flush Checkered Start/Finish Line
    final sp = pts[0];
    canvas.save();
    canvas.translate(sp.x, sp.y);
    canvas.rotate(atan2(sp.ty, sp.tx));
    final usableW = track.config.roadWidth - 7.5;
    const rows = 16;
    final sqH = usableW / rows;
    const sqW = 7.5;
    final startY = -usableW / 2;
    final whiteSq = Paint()..color = const Color(0xE6F8FAFC);
    final darkSq = Paint()..color = const Color(0xC8090B12);
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < 2; c++) {
        canvas.drawRect(
          Rect.fromLTWH((c - 1) * sqW, startY + r * sqH, sqW, sqH),
          (r + c) % 2 == 0 ? whiteSq : darkSq,
        );
      }
    }
    final trimPaint = Paint()..color = const Color(0xCCF8FAFC);
    canvas.drawRect(Rect.fromLTWH(-sqW - 2.0, startY, 1.5, usableW), trimPaint);
    canvas.drawRect(Rect.fromLTWH(sqW + 0.5, startY, 1.5, usableW), trimPaint);
    canvas.restore();

    // Trackside Lamp Glows & Tire Stacks
    final tireOffset = track.config.roadWidth / 2 + 24;
    final minRoadClearSq = pow(track.config.roadWidth * 0.5 + 18.0, 2);
    bool isClearOfTrack(double x, double y) {
      for (int j = 0; j < pts.length; j += 3) {
        final dx = x - pts[j].x;
        final dy = y - pts[j].y;
        if (dx * dx + dy * dy < minRoadClearSq) return false;
      }
      return true;
    }

    for (int i = 0; i < pts.length; i += 24) {
      final p = pts[i];
      final side = (i ~/ 24) % 2 == 0 ? 1.0 : -1.0;
      final lx = p.x + p.nx * (tireOffset + 14) * side;
      final ly = p.y + p.ny * (tireOffset + 14) * side;
      if (isClearOfTrack(lx, ly)) {
        final lampGlow = env == 'dirt' ? const Color(0x48A855F7) : const Color(0x44FBBF24);
        final lampGlowEnd = env == 'dirt' ? const Color(0x00A855F7) : const Color(0x00FBBF24);
        final lampBulb = env == 'dirt' ? const Color(0xFFE9D5FF) : const Color(0xFFFDE047);
        canvas.drawCircle(
          Offset(lx, ly),
          62,
          Paint()
            ..shader = RadialGradient(
              colors: [lampGlow, lampGlowEnd],
            ).createShader(Rect.fromCircle(center: Offset(lx, ly), radius: 62)),
        );
        canvas.drawCircle(Offset(lx, ly), 4.5, Paint()..color = lampBulb);
      }

      for (int t = -1; t <= 1; t++) {
        final tx = p.x + p.nx * tireOffset * (-side) + p.tx * t * 11;
        final ty = p.y + p.ny * tireOffset * (-side) + p.ty * t * 11;
        if (!isClearOfTrack(tx, ty)) continue;
        canvas.drawCircle(Offset(tx + 2, ty + 2), 6.5, Paint()..color = Colors.black.withValues(alpha: 0.4));
        canvas.drawCircle(Offset(tx, ty), 6.2, Paint()..color = const Color(0xFF1E293B));
        canvas.drawCircle(Offset(tx, ty), 2.8, Paint()..color = const Color(0xFF090D16));
      }
    }
  }

  @override
  bool shouldRepaint(covariant RacePainter oldDelegate) =>
      track != oldDelegate.track ||
      carX != oldDelegate.carX ||
      carY != oldDelegate.carY ||
      carAngle != oldDelegate.carAngle ||
      carSpeed != oldDelegate.carSpeed ||
      wheelAngle != oldDelegate.wheelAngle ||
      camX != oldDelegate.camX ||
      camY != oldDelegate.camY ||
      camShake != oldDelegate.camShake ||
      skin != oldDelegate.skin ||
      skidSegments.isNotEmpty ||
      particles.isNotEmpty ||
      skidSegments.length != oldDelegate.skidSegments.length ||
      particles.length != oldDelegate.particles.length ||
      activeGhost != oldDelegate.activeGhost ||
      ghostAvatarImage != oldDelegate.ghostAvatarImage ||
      raceElapsedSec != oldDelegate.raceElapsedSec ||
      isRacing != oldDelegate.isRacing ||
      entryZoom != oldDelegate.entryZoom ||
      isBraking != oldDelegate.isBraking;
}

class TrackPreviewPainter extends CustomPainter {
  final BuiltTrack track;
  final Color strokeColor;
  final double? tracePhase;
  TrackPreviewPainter(this.track, {this.strokeColor = const Color(0xFFFF4500), this.tracePhase});

  @override
  void paint(Canvas canvas, Size size) {
    final b = track.bounds;
    final pad = min(size.width, size.height) * 0.13;
    final scale = min((size.width - pad * 2) / (b.width == 0 ? 1 : b.width), (size.height - pad * 2) / (b.height == 0 ? 1 : b.height));
    final ox = (size.width - b.width * scale) / 2 - b.left * scale;
    final oy = (size.height - b.height * scale) / 2 - b.top * scale;

    final path = Path();
    for (int i = 0; i < track.pts.length; i += 2) {
      final mx = track.pts[i].x * scale + ox;
      final my = track.pts[i].y * scale + oy;
      if (i == 0) {
        path.moveTo(mx, my);
      } else {
        path.lineTo(mx, my);
      }
    }
    path.close();

    if (tracePhase == null) {
      // Static soft glow + thin track line
      canvas.drawPath(
        path,
        Paint()
          ..color = strokeColor.withValues(alpha: 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(strokeColor, Colors.white, 0.25)!.withValues(alpha: 0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
      return;
    }

    // 1. Keep the full purple circuit line + soft glow visible at all times
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Color.lerp(strokeColor, Colors.white, 0.25)!.withValues(alpha: 0.80)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );

    // 2. Soft traveling light illuminating the purple line itself (no worm segment)
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final total = metric.length;
    if (total <= 0) return;

    final lightPos = metric.getTangentForOffset((tracePhase! % 1.0) * total)?.position;
    if (lightPos == null) return;

    final lightRect = Rect.fromCircle(center: lightPos, radius: 13);
    final lightShader = RadialGradient(
      colors: [
        Colors.white.withValues(alpha: 0.90),
        Color.lerp(strokeColor, Colors.white, 0.6)!.withValues(alpha: 0.45),
        Colors.transparent,
      ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(lightRect);

    canvas.drawPath(
      path,
      Paint()
        ..shader = lightShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = lightShader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant TrackPreviewPainter oldDelegate) =>
      oldDelegate.track.config.id != track.config.id ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.tracePhase != tracePhase;
}

class MinimapPainter extends CustomPainter {
  final BuiltTrack track;
  final double carX, carY, carAngle;
  final GhostData? activeGhost;
  final double raceElapsedSec;
  MinimapPainter({
    required this.track,
    required this.carX,
    required this.carY,
    required this.carAngle,
    this.activeGhost,
    this.raceElapsedSec = 0,
  });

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
      if (i == 0) {
        path.moveTo(mx, my);
      } else {
        path.lineTo(mx, my);
      }
    }
    path.close();

    // Outer dark road shadow + crisp inner track ribbon
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xAA000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Checkered Start/Finish Line on minimap using exact track tangent
    if (track.pts.isNotEmpty) {
      final sp = track.pts[0];
      canvas.save();
      canvas.translate(sp.x * scale + ox, sp.y * scale + oy);
      canvas.rotate(atan2(sp.ty, sp.tx));
      const sq = 1.6;
      for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 2; c++) {
          canvas.drawRect(
            Rect.fromLTWH(c * sq - sq, -3.2 + r * sq, sq, sq),
            Paint()..color = (r + c) % 2 == 0 ? Colors.white : const Color(0xFF0F172A),
          );
        }
      }
      canvas.restore();
    }

    // Opponent (ghost) dot on minimap
    if (activeGhost != null && activeGhost!.frames.length >= 2) {
      final sampled = sampleGhostFrame(activeGhost!, raceElapsedSec);
      if (sampled != null) {
        final gp = Offset(sampled.x * scale + ox, sampled.y * scale + oy);
      canvas.drawCircle(gp, 6.5, Paint()..color = const Color(0x4406B6D4));
      canvas.drawCircle(gp, 3.8, Paint()..color = const Color(0xFF06B6D4));
        canvas.drawCircle(
          gp,
          3.8,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1,
        );
      }
    }

    canvas.save();
    canvas.translate(carX * scale + ox, carY * scale + oy);
    canvas.rotate(carAngle);
    canvas.drawCircle(Offset.zero, 7.5, Paint()..color = const Color(0x447C3AED));
    final arrow = Path()
      ..moveTo(6.0, 0)
      ..lineTo(-4.2, -4.0)
      ..lineTo(-2.2, 0)
      ..lineTo(-4.2, 4.0)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF7C3AED));
    canvas.drawPath(
      arrow,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MinimapPainter oldDelegate) =>
      track != oldDelegate.track ||
      carX != oldDelegate.carX ||
      carY != oldDelegate.carY ||
      carAngle != oldDelegate.carAngle ||
      activeGhost != oldDelegate.activeGhost ||
      raceElapsedSec != oldDelegate.raceElapsedSec;
}
