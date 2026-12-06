import 'dart:async';
import 'package:flutter/material.dart';
import 'home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _progressAnim;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
    _fadeAnim = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, 0.35, curve: Curves.easeOut),
    );
    _scaleAnim = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.45, curve: Curves.easeOutBack)),
    );
    _progressAnim = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.12, 1.0, curve: Curves.easeInOutCubic),
    );
    _ctrl.forward();
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_navigated && mounted) {
        _navigated = true;
        unawaited(
          Navigator.of(context).pushReplacement(
            PageRouteBuilder(
              transitionDuration: const Duration(milliseconds: 380),
              pageBuilder: (_, _, _) => const HomeScreen(),
              transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
            ),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _statusLabel(double p) {
    if (p < 0.35) return 'در حال استارت موتور...';
    if (p < 0.72) return 'آماده‌سازی پیست‌ها...';
    return 'در حال ورود به گاراژ...';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF080512),
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.18),
              radius: 1.05,
              colors: [
                Color(0xFF211044),
                Color(0xFF100822),
                Color(0xFF07040F),
              ],
            ),
          ),
          child: SafeArea(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                final p = _progressAnim.value;
                final pct = (p * 100).round();
                return Column(
                  children: [
                    const Spacer(flex: 3),
                    FadeTransition(
                      opacity: _fadeAnim,
                      child: ScaleTransition(
                        scale: _scaleAnim,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 172,
                              height: 172,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(38),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.35 + 0.20 * p),
                                    blurRadius: 36,
                                    spreadRadius: 2,
                                  ),
                                  const BoxShadow(
                                    color: Color(0x5538BDF8),
                                    blurRadius: 24,
                                    offset: Offset(-6, -4),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(38),
                                child: Image.asset('assets/images/app_logo.jpg', fit: BoxFit.cover, filterQuality: FilterQuality.high),
                              ),
                            ),
                            const SizedBox(height: 22),
                            RichText(
                              text: const TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'APEX ',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'RUSH',
                                    style: TextStyle(
                                      color: Color(0xFFC084FC),
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                      letterSpacing: 1.4,
                                      shadows: [Shadow(color: Color(0x99A855F7), blurRadius: 14)],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'مسابقه بده • رکورد بزن • پیشرفت کن',
                              style: TextStyle(
                                color: Color(0xFFA5B4FC),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(flex: 3),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(34, 0, 34, 32),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _statusLabel(p),
                                style: const TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  '$pct%',
                                  style: const TextStyle(
                                    color: Color(0xFFC084FC),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 8,
                            width: double.infinity,
                            padding: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF160E2B),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: const Color(0x44A855F7)),
                            ),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FractionallySizedBox(
                                widthFactor: p.clamp(0.04, 1.0),
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [Color(0xFF38BDF8), Color(0xFFA855F7), Color(0xFFE879F9)],
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x99A855F7), blurRadius: 10),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
