import 'dart:math' show pi;
import 'package:flutter/material.dart';

/// Paints a smooth multi-stop gradient border around rounded rectangles (optionally animated via [phase]).
class NeonGradientBorderPainter extends CustomPainter {
  final double radius;
  final BorderRadius? borderRadius;
  final double strokeWidth;
  final List<Color> colors;
  final double? phase;

  const NeonGradientBorderPainter({
    required this.radius,
    this.borderRadius,
    required this.strokeWidth,
    required this.colors,
    this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final deflated = rect.deflate(strokeWidth / 2);
    final rrect = borderRadius != null
        ? borderRadius!.toRRect(deflated)
        : RRect.fromRectAndRadius(deflated, Radius.circular(radius));
    final shader = phase != null
        ? SweepGradient(
            transform: GradientRotation(phase! * 2 * pi),
            colors: [...colors, colors.first],
          ).createShader(rect)
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
            stops: colors.length == 4 ? const [0.0, 0.36, 0.68, 1.0] : null,
          ).createShader(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = shader;
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant NeonGradientBorderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.colors != colors ||
      oldDelegate.phase != phase;
}

/// Reusable neon gradient confirmation/info modal with centered icon orb and equal-width buttons.
Future<bool?> showNeonConfirmDialog(
  BuildContext dlgCtx, {
  required IconData icon,
  required Color iconColor,
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel = 'انصراف',
  Color confirmBg = const Color(0xFFDC2626),
  Color confirmBorder = const Color(0xCCFB7185),
  List<Color> borderColors = const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
}) {
  return showDialog<bool>(
    context: dlgCtx,
    builder: (dCtx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF28114D), Color(0xFF130926), Color(0xFF0A0516)],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [iconColor.withValues(alpha: 0.30), iconColor.withValues(alpha: 0.08)],
                        ),
                        border: Border.all(color: iconColor.withValues(alpha: 0.7), width: 1.5),
                        boxShadow: [BoxShadow(color: iconColor.withValues(alpha: 0.32), blurRadius: 16)],
                      ),
                      child: Icon(icon, color: iconColor, size: 27),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        if (cancelLabel != null) ...[
                          Expanded(
                            child: SizedBox(
                              height: 44,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFE2E8F0),
                                  side: const BorderSide(color: Color(0x77C084FC), width: 1.25),
                                  backgroundColor: const Color(0x1EA855F7),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () => Navigator.pop(dCtx, false),
                                child: Center(
                                  child: Text(cancelLabel, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(color: confirmBorder, width: 1.25),
                                backgroundColor: confirmBg,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => Navigator.pop(dCtx, true),
                              child: Center(
                                child: Text(confirmLabel, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: NeonGradientBorderPainter(
                      radius: 24,
                      strokeWidth: 1.8,
                      colors: borderColors,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
