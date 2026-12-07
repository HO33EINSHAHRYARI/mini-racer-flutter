import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../engine/race_painter.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import '../services/sound_service.dart';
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
  bool _animDone = false;
  bool _preloadDone = false;
  bool _syncedPending = false;
  BootstrapBundle? _bootstrapBundle;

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
    unawaited(_preloadInitialData());
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _animDone = true;
        if (mounted && !_preloadDone) {
          setState(() {});
        }
        _tryNavigate();
      }
    });
  }

  void _tryNavigate() {
    if (_navigated || !_animDone || !_preloadDone || !mounted) return;
    _navigated = true;
    unawaited(
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 380),
          pageBuilder: (_, _, _) => HomeScreen(
            initialBootstrap: _bootstrapBundle,
            initialSyncedPending: _syncedPending,
          ),
          transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
        ),
      ),
    );
  }

  Future<void> _preloadInitialData() async {
    try {
      await _runPreload().timeout(const Duration(seconds: 10));
    } catch (_) {}
    _preloadDone = true;
    _tryNavigate();
  }

  Future<void> _runPreload() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('mr_token');
    final name = prefs.getString('mr_name');
    final aliases = prefs.getStringList('mr_aliases') ?? const [];

    // Sync any offline pending scores first (returns immediately if none).
    await ApiService.syncPendingScores(token: token, playerName: name);
    _syncedPending = true;

    final todayId = getDailyConfig(0).id;
    final trackIds = <String>[
      todayId,
      getWeeklyConfig().id,
      for (int i = 1; i <= 6; i++) getDailyConfig(i).id,
      ...kAlwaysOnModes.map((m) => m.id),
      ...kCampaignStages.map((c) => c.id),
    ];
    final names = <String>{
      if (name != null && name.isNotEmpty) name,
      ...aliases,
    }.toList();

    final results = await Future.wait<Object?>([
      ApiService.getBootstrap(trackIds, myNames: names, token: token),
      preloadCarSprites(),
      SoundService.warmup(),
    ]);
    final bundle = results.first;
    if (bundle is BootstrapBundle) {
      _bootstrapBundle = bundle;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _statusLabel(double p) {
    if (_animDone && !_preloadDone) return 'در حال دریافت رکوردها...';
    if (p < 0.35) return 'در حال استارت موتور...';
    if (p < 0.72) return 'آماده‌سازی پیست‌ها...';
    return 'در حال ورود به گاراژ...';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF090412),
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.20),
              radius: 1.08,
              colors: [
                Color(0xFF34125E),
                Color(0xFF190933),
                Color(0xFF090412),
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
                              width: 182,
                              height: 182,
                              padding: const EdgeInsets.all(2.2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(40),
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xCCFBBF24), Color(0x99EC4899), Color(0xAA7C3AED)],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFF59E0B).withValues(alpha: 0.28 + 0.18 * p),
                                    blurRadius: 34,
                                    spreadRadius: 1,
                                  ),
                                  const BoxShadow(
                                    color: Color(0x66A855F7),
                                    blurRadius: 28,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(38),
                                child: Image.asset(
                                  'assets/images/app_logo.jpg',
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.high,
                                ),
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
                                      fontSize: 29,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                      letterSpacing: 1.4,
                                      shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'RUSH',
                                    style: TextStyle(
                                      color: Color(0xFFFBBF24),
                                      fontSize: 29,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                      letterSpacing: 1.4,
                                      shadows: [Shadow(color: Color(0x99F59E0B), blurRadius: 16)],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'مسابقه بده • رکورد بزن • پیشرفت کن',
                              style: TextStyle(
                                color: Color(0xFFE9D5FF),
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
                      padding: const EdgeInsets.fromLTRB(34, 0, 34, 34),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _statusLabel(p),
                                style: const TextStyle(
                                  color: Color(0xFFE2E8F0),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  '$pct%',
                                  style: const TextStyle(
                                    color: Color(0xFFFBBF24),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 10,
                            width: double.infinity,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF140B29),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: const Color(0x55A855F7)),
                              boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 8, offset: Offset(0, 2))],
                            ),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FractionallySizedBox(
                                widthFactor: p.clamp(0.05, 1.0),
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [Color(0xFFFBBF24), Color(0xFFF97316), Color(0xFFEC4899), Color(0xFFA855F7)],
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x88F59E0B), blurRadius: 10),
                                      BoxShadow(color: Color(0x66A855F7), blurRadius: 10),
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
