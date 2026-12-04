import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import '../services/sound_service.dart';
import '../engine/track_builder.dart';
import '../engine/race_painter.dart';

class RaceScreen extends StatefulWidget {
  final TrackConfig config;
  final String playerName;
  final String? avatarId;
  final String? authToken;
  final List<String>? aliases;
  final CarSkin carSkin;
  final TrailSkin trailSkin;
  final int? personalBestMs;
  final void Function(int timeMs, int medals) onFinish;
  final void Function(int rank)? onRank;

  const RaceScreen({
    super.key,
    required this.config,
    required this.playerName,
    this.avatarId,
    this.authToken,
    this.aliases,
    required this.carSkin,
    required this.trailSkin,
    this.personalBestMs,
    required this.onFinish,
    this.onRank,
  });

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen> with SingleTickerProviderStateMixin {
  late BuiltTrack track;
  late Ticker _ticker;
  final SoundService _sound = SoundService();
  Duration _lastTick = Duration.zero;

  double carX = 0, carY = 0, carVx = 0, carVy = 0, carAngle = 0, carSpeed = 0;
  double steerInput = 0, wheelAngle = 0;
  bool drifting = false, onRoad = true;
  int nearestIdx = 0;
  Offset? prevRearL, prevRearR;
  double camX = 0, camY = 0, camShake = 0;

  bool leftHeld = false, rightHeld = false;
  String racePhase = 'countdown'; // countdown | racing | finished
  double countdownTimer = 2.4;
  int lastBeepSec = 4;
  double raceElapsedMs = 0;
  final Set<int> checkpoints = {};
  final List<SkidSegment> skidSegments = [];
  final List<RaceParticle> particles = [];
  final List<List<double>> recordedGhost = [];
  double lastGhostSampleMs = -100;
  GhostData? activeGhost;
  double wallHitCooldown = 0;
  bool wasTouchingWall = false;
  String? finishRankMsg;
  bool isNewRecord = false;
  int? _sessionBestMs;
  int? _finishDeltaMs;
  final List<_ConfettiPiece> _confetti = [];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _sessionBestMs = widget.personalBestMs;
    _sound.init().then((_) => _sound.startMusic());
    preloadCarSprites();
    track = buildTrack(widget.config);
    _resetRace();
    _loadGhost();
    _ticker = createTicker(_onTick)..start();
  }

  Future<void> _loadGhost() async {
    final res = await ApiService.getLeaderboard(widget.config.id);
    if (mounted && res.topGhost != null) {
      setState(() => activeGhost = res.topGhost);
    }
  }

  void _resetRace() {
    _sound.stopEngine();
    final sp = track.pts[0];
    carX = sp.x;
    carY = sp.y;
    carAngle = atan2(sp.ty, sp.tx);
    carSpeed = 0;
    carVx = 0;
    carVy = 0;
    steerInput = 0;
    wheelAngle = 0;
    drifting = false;
    onRoad = true;
    nearestIdx = 0;
    prevRearL = null;
    prevRearR = null;
    camX = carX;
    camY = carY;
    camShake = 0;
    leftHeld = false;
    rightHeld = false;
    skidSegments.clear();
    particles.clear();
    recordedGhost.clear();
    lastGhostSampleMs = -100;
    checkpoints.clear();
    raceElapsedMs = 0;
    racePhase = 'countdown';
    countdownTimer = 2.4;
    lastBeepSec = 4;
    wallHitCooldown = 0;
    wasTouchingWall = false;
    finishRankMsg = null;
    isNewRecord = false;
    _finishDeltaMs = null;
    _confetti.clear();
    _loadGhost();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (racePhase == 'countdown') {
      countdownTimer -= dt;
      final sec = (countdownTimer / 0.8).ceil();
      if (sec != lastBeepSec && sec >= 1 && sec <= 3) {
        lastBeepSec = sec;
        HapticFeedback.lightImpact();
        _sound.playBeep();
      }
      if (countdownTimer <= 0) {
        racePhase = 'racing';
        HapticFeedback.mediumImpact();
        _sound.playGo();
        _sound.startEngine();
      }
      setState(() {});
      return;
    }

    if (racePhase == 'finished') {
      if (_confetti.isNotEmpty) {
        for (final c in _confetti) {
          c.x += c.vx * dt;
          c.y += c.vy * dt;
          c.vy += 0.35 * dt;
          c.rot += c.vRot * dt;
          c.life -= dt;
        }
        _confetti.removeWhere((c) => c.life <= 0);
        setState(() {});
      }
      return;
    }
    if (racePhase != 'racing') return;

    raceElapsedMs += dt * 1000;
    final targetSteer = (rightHeld ? 1.0 : 0.0) - (leftHeld ? 1.0 : 0.0);
    steerInput += (targetSteer - steerInput) * min(1.0, dt * 14);
    wheelAngle = steerInput * 0.45;

    final isDirt = track.config.env == 'dirt';
    final isTrack = track.config.env == 'track';
    final maxSpeed = isDirt ? 525.0 : (isTrack ? 615.0 : 575.0);
    final accel = isDirt ? 375.0 : 445.0;
    final turnRate = isDirt ? 3.15 : (isTrack ? 3.35 : 3.25);

    final steerAbs = steerInput.abs();
    final speedFactor = (carSpeed / 240).clamp(0.28, 1.0);
    carAngle += steerInput * turnRate * speedFactor * dt;

    final targetCruise = onRoad ? maxSpeed : maxSpeed * 0.56;
    final turnDrag = steerAbs * (isDirt ? 180.0 : 150.0);
    if (carSpeed < targetCruise) {
      carSpeed = min(targetCruise, carSpeed + (accel - turnDrag * 0.45) * dt);
    } else {
      carSpeed = max(targetCruise, carSpeed - 280 * dt);
    }
    if (steerAbs > 0.15) carSpeed = max(185.0, carSpeed - turnDrag * dt);

    final grip = isDirt ? (onRoad ? 4.4 : 3.2) : (onRoad ? 7.5 : 4.2);
    carVx += (cos(carAngle) * carSpeed - carVx) * min(1.0, grip * dt);
    carVy += (sin(carAngle) * carSpeed - carVy) * min(1.0, grip * dt);
    carX += carVx * dt;
    carY += carVy * dt;

    final prevIdx = nearestIdx;
    final near = findNearestTrackPoint(track, carX, carY, prevIdx);
    nearestIdx = near.idx;

    final halfRoad = track.config.roadWidth * 0.5;
    final wallLimit = halfRoad + 4;
    onRoad = near.dist <= halfRoad + 2;

    if (wallHitCooldown > 0) wallHitCooldown -= dt;
    final touchingWall = near.dist > wallLimit;
    if (touchingWall) {
      final dx = carX - near.pt.x;
      final dy = carY - near.pt.y;
      final nx = dx / (near.dist == 0 ? 1 : near.dist);
      final ny = dy / (near.dist == 0 ? 1 : near.dist);
      carX = near.pt.x + nx * wallLimit;
      carY = near.pt.y + ny * wallLimit;
      final vDotN = carVx * nx + carVy * ny;
      if (vDotN > 0) {
        carVx -= vDotN * nx * 1.15;
        carVy -= vDotN * ny * 1.15;
      }
      carSpeed = max(190.0, carSpeed * 0.92);
      if (!wasTouchingWall && wallHitCooldown <= 0) {
        wallHitCooldown = 0.55;
        camShake = min(6.0, camShake + 3.5);
        HapticFeedback.heavyImpact();
        _sound.playBump();
        final sparkRng = Random();
        const sparkCols = [Color(0xFFFEF08A), Color(0xFFFBBF24), Color(0xFFFB923C)];
        for (int s = 0; s < 14; s++) {
          final spAng = atan2(ny, nx) + (sparkRng.nextDouble() - 0.5) * 2.2;
          final spSpd = 90 + sparkRng.nextDouble() * 190;
          particles.add(RaceParticle(
            x: carX - nx * 8,
            y: carY - ny * 8,
            vx: cos(spAng) * spSpd + carVx * 0.25,
            vy: sin(spAng) * spSpd + carVy * 0.25,
            life: 0.26 + sparkRng.nextDouble() * 0.16,
            maxLife: 0.42,
            size: 2.0 + sparkRng.nextDouble() * 2.4,
            color: sparkCols[s % sparkCols.length],
          ));
        }
      }
    }
    wasTouchingWall = touchingWall;

    final vAng = atan2(carVy, carVx);
    final slipAngle = atan2(sin(carAngle - vAng), cos(carAngle - vAng)).abs();
    drifting = (slipAngle > 0.15 && carSpeed > 210) || (steerAbs > 0.68 && carSpeed > 280);

    final rearX = carX - cos(carAngle) * 14;
    final rearY = carY - sin(carAngle) * 14;
    final perpX = -sin(carAngle) * 8.5;
    final perpY = cos(carAngle) * 8.5;
    final rL = Offset(rearX + perpX, rearY + perpY);
    final rR = Offset(rearX - perpX, rearY - perpY);

    if ((drifting && onRoad) || isDirt) {
      if (prevRearL != null && prevRearR != null) {
        final a = isDirt ? 0.18 : 0.34;
        skidSegments.add(SkidSegment(prevRearL!.dx, prevRearL!.dy, rL.dx, rL.dy, a));
        skidSegments.add(SkidSegment(prevRearR!.dx, prevRearR!.dy, rR.dx, rR.dy, a));
        if (skidSegments.length > 420) skidSegments.removeRange(0, 2);
      }
      prevRearL = rL;
      prevRearR = rR;
    } else {
      prevRearL = null;
      prevRearR = null;
    }

    final rng = Random();
    if (drifting) {
      if (rng.nextDouble() < 0.72) {
        final pCol = !onRoad ? const Color(0xFF86EFAC) : const Color(0x73E2E8F0);
        particles.add(RaceParticle(
          x: rearX + (rng.nextDouble() - 0.5) * 12,
          y: rearY + (rng.nextDouble() - 0.5) * 12,
          vx: -carVx * 0.12 + (rng.nextDouble() - 0.5) * 35,
          vy: -carVy * 0.12 + (rng.nextDouble() - 0.5) * 35,
          life: 0.42,
          maxLife: 0.42,
          size: 4 + rng.nextDouble() * 4.5,
          color: pCol,
        ));
      }
    }

    for (int i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.life -= dt;
      if (p.life <= 0) particles.removeAt(i);
    }

    if (raceElapsedMs - lastGhostSampleMs >= 40 && recordedGhost.length < 900) {
      lastGhostSampleMs = raceElapsedMs;
      recordedGhost.add([
        double.parse((raceElapsedMs / 1000).toStringAsFixed(3)),
        double.parse(carX.toStringAsFixed(1)),
        double.parse(carY.toStringAsFixed(1)),
        double.parse(carAngle.toStringAsFixed(3)),
      ]);
    }

    final n = track.pts.length;
    final sector = ((near.idx / n) * 4).floor();
    if (sector >= 1 && sector <= 3) checkpoints.add(sector);
    if (prevIdx > n * 0.85 && near.idx < n * 0.15 && checkpoints.length >= 3) {
      _finishRace();
    }

    final lookX = carX + cos(carAngle) * (carSpeed * 0.16);
    final lookY = carY + sin(carAngle) * (carSpeed * 0.16);
    camX += (lookX - camX) * min(1.0, dt * 8.5);
    camY += (lookY - camY) * min(1.0, dt * 8.5);
    camShake = max(0.0, camShake - dt * 22);
    _sound.updateEngine(carSpeed);

    setState(() {});
  }

  Future<void> _finishRace() async {
    racePhase = 'finished';
    leftHeld = false;
    rightHeld = false;
    HapticFeedback.mediumImpact();
    _sound.stopEngine();
    _sound.playFinish();

    final finalMs = raceElapsedMs.round();
    final refMs = _sessionBestMs ?? activeGhost?.timeMs;
    _finishDeltaMs = refMs != null ? (finalMs - refMs) : null;
    final beatPersonal = _sessionBestMs == null || finalMs < _sessionBestMs!;
    if (beatPersonal) {
      _sessionBestMs = finalMs;
    }
    final beatWorld = activeGhost?.timeMs != null && finalMs < activeGhost!.timeMs!;
    if (beatPersonal || beatWorld) {
      isNewRecord = true;
      _spawnConfetti();
    }
    int medals = 0;
    if (finalMs <= track.bronzeMs) medals = 1;
    if (finalMs <= track.silverMs) medals = 2;
    if (finalMs <= track.goldMs) medals = 3;
    widget.onFinish(finalMs, medals);

    setState(() => finishRankMsg = 'در حال ثبت رکورد در جدول آنلاین...');
    final res = await ApiService.submitScore(
      trackId: widget.config.id,
      player: widget.playerName,
      timeMs: finalMs,
      car: widget.carSkin.id,
      ghost: recordedGhost,
      avatarId: widget.avatarId,
      token: widget.authToken,
      aliases: widget.aliases,
    );
    if (mounted) {
      if (res.ok && res.rank != null) {
        widget.onRank?.call(res.rank!);
        if (res.rank == 1 && beatPersonal && !isNewRecord) {
          isNewRecord = true;
          _spawnConfetti();
          HapticFeedback.heavyImpact();
        }
      }
      setState(() {
        finishRankMsg = res.ok && res.rank != null
            ? 'رتبه شما در جدول آنلاین: #${res.rank} از ${res.total} راننده'
            : (res.error != null
                ? 'خطا در ثبت آنلاین (${res.error}) - ذخیره محلی انجام شد'
                : 'رکورد محلی ذخیره شد (با اتصال اینترنت خودکار ثبت می‌شود)');
      });
    }
  }

  void _spawnConfetti() {
    final rng = Random();
    const cols = [
      Color(0xFFFBBF24),
      Color(0xFF7C3AED),
      Color(0xFF06B6D4),
      Color(0xFF34D399),
      Color(0xFFFB7185),
    ];
    _confetti.clear();
    for (int i = 0; i < 48; i++) {
      _confetti.add(_ConfettiPiece(
        x: rng.nextDouble(),
        y: -0.05 - rng.nextDouble() * 0.2,
        vx: (rng.nextDouble() - 0.5) * 0.45,
        vy: 0.25 + rng.nextDouble() * 0.45,
        rot: rng.nextDouble() * pi * 2,
        vRot: (rng.nextDouble() - 0.5) * 8,
        size: 5 + rng.nextDouble() * 5,
        color: cols[i % cols.length],
        life: 3.2 + rng.nextDouble() * 1.4,
      ));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sound.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kmh = (carSpeed * 0.36).round();
    final gear = (kmh / 38).ceil().clamp(1, 6);
    final topMs = activeGhost?.timeMs;
    String deltaText = 'اولین رکورد را ثبت کن!';
    Color deltaCol = const Color(0xFF94A3B8);
    if (topMs != null) {
      final diff = (raceElapsedMs - topMs) / 1000.0;
      deltaText = diff <= 0 ? 'نفر اول ${diff.toStringAsFixed(2)}s' : '+${diff.toStringAsFixed(2)}s تا رکورد';
      deltaCol = diff <= 0 ? const Color(0xFF34D399) : const Color(0xFFFB7185);
    }

    final entryZoom = racePhase == 'countdown'
        ? 1.0 + 0.34 * Curves.easeOutCubic.transform((countdownTimer / 2.4).clamp(0.0, 1.0))
        : 1.0;
    final braking = racePhase == 'countdown' || drifting || wallHitCooldown > 0.25;
    return Scaffold(
      backgroundColor: const Color(0xFF080B12),
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: RacePainter(
                track: track,
                carX: carX,
                carY: carY,
                carAngle: carAngle,
                carSpeed: carSpeed,
                wheelAngle: wheelAngle,
                camX: camX,
                camY: camY,
                camShake: camShake,
                skin: widget.carSkin,
                skidSegments: skidSegments,
                particles: particles,
                activeGhost: activeGhost,
                raceElapsedSec: raceElapsedMs / 1000.0,
                isRacing: racePhase == 'racing',
                entryZoom: entryZoom,
                isBraking: braking,
              ),
            ),
          ),

          // Left / Right Touch Zones
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => setState(() => leftHeld = true),
                    onPointerUp: (_) => setState(() => leftHeld = false),
                    onPointerCancel: (_) => setState(() => leftHeld = false),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 90),
                        width: 44,
                        decoration: BoxDecoration(
                          gradient: leftHeld
                              ? LinearGradient(colors: [const Color(0xFF7C3AED).withValues(alpha: 0.18), Colors.transparent])
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => setState(() => rightHeld = true),
                    onPointerUp: (_) => setState(() => rightHeld = false),
                    onPointerCancel: (_) => setState(() => rightHeld = false),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 90),
                        width: 44,
                        decoration: BoxDecoration(
                          gradient: rightHeld
                              ? LinearGradient(begin: Alignment.centerRight, end: Alignment.centerLeft, colors: [const Color(0xFF7C3AED).withValues(alpha: 0.18), Colors.transparent])
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Top HUD
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                      Row(
                        children: [
                          _hudIconBtn(Icons.menu_rounded, () => Navigator.pop(context)),
                          const SizedBox(width: 6),
                          _hudIconBtn(Icons.refresh_rounded, () {
                            _sound.stopEngine();
                            setState(_resetRace);
                          }),
                          const SizedBox(width: 6),
                          _hudIconBtn(SoundService.sfxEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded, () {
                            setState(() => _sound.toggleSfx());
                          }),
                          const SizedBox(width: 6),
                          _hudIconBtn(SoundService.musicEnabled ? Icons.music_note_rounded : Icons.music_off_rounded, () {
                            setState(() => _sound.toggleMusic());
                          }),
                        ],
                      ),
                      const SizedBox(width: 6),
                      Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xDD1E1E28), Color(0xDD111116)],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0x997C3AED), width: 1.2),
                          boxShadow: const [BoxShadow(color: Color(0x337C3AED), blurRadius: 10)],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: racePhase == 'racing' ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  formatTime(raceElapsedMs.round()),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    height: 1.05,
                                    letterSpacing: 0.4,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              deltaText,
                              style: TextStyle(fontSize: 8.5, height: 1.1, fontWeight: FontWeight.w700, color: deltaCol),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xCC141418),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0x33FFFFFF)),
                          ),
                          child: Text(
                            widget.config.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Builder(builder: (_) {
                    final playerProg = track.pts.isEmpty ? 0.0 : (nearestIdx / track.pts.length).clamp(0.0, 1.0);
                    final ghostMs = activeGhost?.timeMs;
                    final ghostProg = (ghostMs != null && ghostMs > 0) ? (raceElapsedMs / ghostMs).clamp(0.0, 1.0) : null;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xBB141418),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x28FFFFFF), width: 0.8),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '${(playerProg * 100).round()}%',
                            style: const TextStyle(
                              color: Color(0xFFA78BFA),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: SizedBox(
                              height: 12,
                              child: LayoutBuilder(
                                builder: (context, c) => Stack(
                                  alignment: Alignment.centerLeft,
                                  clipBehavior: Clip.none,
                                  children: [
                                    // Track rail
                                    Container(
                                      height: 4.5,
                                      width: c.maxWidth,
                                      decoration: BoxDecoration(
                                        color: const Color(0x33FFFFFF),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                    // Sector ticks (25%, 50%, 75%)
                                    for (final s in [0.25, 0.50, 0.75])
                                      Positioned(
                                        left: c.maxWidth * s - 0.5,
                                        child: Container(width: 1, height: 7, color: const Color(0x44FFFFFF)),
                                      ),
                                    // Player filled progress
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 80),
                                      height: 4.5,
                                      width: c.maxWidth * playerProg,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(colors: [Color(0xFF5B21B6), Color(0xFFA78BFA)]),
                                        borderRadius: BorderRadius.circular(99),
                                        boxShadow: const [BoxShadow(color: Color(0x667C3AED), blurRadius: 6)],
                                      ),
                                    ),
                                    // Opponent (ghost) marker
                                    if (ghostProg != null)
                                      Positioned(
                                        left: (c.maxWidth * ghostProg - 4.5).clamp(0.0, c.maxWidth - 9),
                                        child: Container(
                                          width: 9,
                                          height: 9,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: const Color(0xFF06B6D4),
                                            border: Border.all(color: Colors.white, width: 1.2),
                                            boxShadow: const [BoxShadow(color: Color(0x8806B6D4), blurRadius: 6)],
                                          ),
                                        ),
                                      ),
                                    // Player leading marker
                                    Positioned(
                                      left: (c.maxWidth * playerProg - 5).clamp(0.0, c.maxWidth - 10),
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: const Color(0xFF7C3AED),
                                          border: Border.all(color: Colors.white, width: 1.5),
                                          boxShadow: const [BoxShadow(color: Color(0xAA7C3AED), blurRadius: 8)],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.flag_rounded, size: 13, color: Color(0xFFFBBF24)),
                        ],
                      ),
                    );
                  }),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            width: 94,
                            height: 94,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xCC141418),
                              border: Border.all(color: const Color(0x44FFFFFF), width: 1.5),
                              boxShadow: const [
                                BoxShadow(color: Color(0x337C3AED), blurRadius: 14),
                                BoxShadow(color: Colors.black54, blurRadius: 12),
                              ],
                            ),
                            child: CustomPaint(
                              painter: _SpeedometerGaugePainter(speed: carSpeed, gear: gear, kmh: kmh),
                            ),
                          ),
                          if (drifting) ...[
                            const SizedBox(width: 8),
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7C3AED),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFA78BFA)),
                                boxShadow: const [BoxShadow(color: Color(0x557C3AED), blurRadius: 10)],
                              ),
                              child: const Text('DRIFT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white)),
                            ),
                          ],
                        ],
                      ),
                      Container(
                        width: 94,
                        height: 94,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xCC141418),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0x44FFFFFF)),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12)],
                        ),
                        child: CustomPaint(
                          painter: MinimapPainter(
                            track: track,
                            carX: carX,
                            carY: carY,
                            carAngle: carAngle,
                            activeGhost: activeGhost,
                            raceElapsedSec: raceElapsedMs / 1000.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // F1 Countdown Overlay
          if (racePhase == 'countdown')
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                decoration: BoxDecoration(
                  color: const Color(0xDD141418),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0x44FFFFFF)),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(5, (i) {
                        final litCount = ((2.4 - countdownTimer) / 0.45).floor() + 1;
                        final on = i < litCount;
                        return Container(
                          width: 20,
                          height: 20,
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: on ? const Color(0xFFEF4444) : const Color(0xFF1E293B),
                            border: Border.all(color: const Color(0x44FFFFFF)),
                            boxShadow: on ? [const BoxShadow(color: Color(0xCCEF4444), blurRadius: 16)] : null,
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${lastBeepSec.clamp(1, 3)}',
                      style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),

          // Finish Modal with celebration confetti & pop-in animation
          if (racePhase == 'finished')
            Stack(
              children: [
                if (_confetti.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _ConfettiPainter(_confetti)),
                    ),
                  ),
                Container(
                  color: Colors.black54,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(20),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.86, end: 1.0),
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutBack,
                    builder: (context, scale, child) => Transform.scale(
                      scale: scale,
                      child: Opacity(opacity: scale.clamp(0.0, 1.0), child: child),
                    ),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: const Color(0xEE141418),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: isNewRecord ? const Color(0xAAFBBF24) : const Color(0x557C3AED),
                          width: 1.6,
                        ),
                        boxShadow: [
                          if (isNewRecord) const BoxShadow(color: Color(0x33FBBF24), blurRadius: 28),
                          const BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 14)),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isNewRecord) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0x33FBBF24), Color(0x22F59E0B)]),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: const Color(0x88FBBF24)),
                              ),
                              child: const Text('🏆 رکورد جدید!', style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w900, fontSize: 12)),
                            ),
                          ],
                          Text(widget.config.title, style: const TextStyle(color: Color(0xFFA78BFA), fontWeight: FontWeight.w800, fontSize: 13)),
                          const SizedBox(height: 6),
                          Text(
                            formatTime(raceElapsedMs.round()),
                            style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
                          ),
                          if (_finishDeltaMs != null && _finishDeltaMs != 0) ...[
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: _finishDeltaMs! < 0 ? const Color(0x2834D399) : const Color(0x28FB7185),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: _finishDeltaMs! < 0 ? const Color(0x6634D399) : const Color(0x66FB7185),
                                ),
                              ),
                              child: Text(
                                '${_finishDeltaMs! < 0 ? '-' : '+'}${(_finishDeltaMs!.abs() / 1000).toStringAsFixed(2)}s نسبت به رکورد',
                                style: TextStyle(
                                  color: _finishDeltaMs! < 0 ? const Color(0xFF34D399) : const Color(0xFFFB7185),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Text(finishRankMsg ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF7C3AED),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 48),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                  onPressed: () => setState(_resetRace),
                                  child: const Text('تکرار مسابقه', style: TextStyle(fontWeight: FontWeight.w800)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white24),
                                    minimumSize: const Size(0, 48),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('منوی اصلی', style: TextStyle(fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _hudIconBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: const Color(0xCC141418),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x33FFFFFF)),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
      ),
    );
  }
}

class _SpeedometerGaugePainter extends CustomPainter {
  final double speed;
  final int gear;
  final int kmh;

  _SpeedometerGaugePainter({required this.speed, required this.gear, required this.kmh});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    const startAngle = 140 * pi / 180;
    const sweepTotal = 260 * pi / 180;
    final ratio = (speed / 600.0).clamp(0.0, 1.0);

    // Background arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );

    // Redline zone (last 20%)
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle + sweepTotal * 0.80,
      sweepTotal * 0.20,
      false,
      Paint()
        ..color = const Color(0x66EF4444)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );

    // Active speed arc (neon purple -> magenta -> redline)
    if (ratio > 0.01) {
      final grad = const SweepGradient(
        startAngle: 0.0,
        endAngle: sweepTotal,
        colors: [Color(0xFF7C3AED), Color(0xFFA855F7), Color(0xFFEF4444)],
        stops: [0.0, 0.72, 1.0],
        transform: GradientRotation(startAngle),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepTotal * ratio,
        false,
        Paint()
          ..shader = grad
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // Tick marks
    for (int i = 0; i <= 10; i++) {
      final a = startAngle + (sweepTotal * (i / 10));
      final isMajor = i % 2 == 0;
      final rIn = radius - (isMajor ? 9 : 6);
      final rOut = radius - 3;
      canvas.drawLine(
        Offset(center.dx + cos(a) * rIn, center.dy + sin(a) * rIn),
        Offset(center.dx + cos(a) * rOut, center.dy + sin(a) * rOut),
        Paint()
          ..color = i >= 8 ? const Color(0xFFEF4444) : const Color(0x88FFFFFF)
          ..strokeWidth = isMajor ? 1.6 : 1.0,
      );
    }

    // Needle (عقربه)
    final needleAngle = startAngle + sweepTotal * ratio;
    final needleTip = Offset(
      center.dx + cos(needleAngle) * (radius - 7),
      center.dy + sin(needleAngle) * (radius - 7),
    );
    canvas.drawLine(
      center,
      needleTip,
      Paint()
        ..color = const Color(0xFFEF4444)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 4.5, Paint()..color = Colors.white);
    canvas.drawCircle(center, 2.5, Paint()..color = const Color(0xFF7C3AED));

    // Digital km/h & gear at bottom
    final tp = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: '$kmh\n',
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900, height: 1.0),
          ),
          TextSpan(
            text: 'G$gear',
            style: const TextStyle(color: Color(0xFFA78BFA), fontSize: 9, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy + 11));
  }

  @override
  bool shouldRepaint(covariant _SpeedometerGaugePainter oldDelegate) =>
      oldDelegate.kmh != kmh || oldDelegate.gear != gear || (oldDelegate.speed - speed).abs() > 1.0;
}

class _ConfettiPiece {
  double x, y, vx, vy, rot, vRot, size, life;
  final Color color;
  _ConfettiPiece({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.rot,
    required this.vRot,
    required this.size,
    required this.color,
    required this.life,
  });
}

class _ConfettiPainter extends CustomPainter {
  final List<_ConfettiPiece> pieces;
  _ConfettiPainter(this.pieces);

  @override
  void paint(Canvas canvas, Size size) {
    for (final c in pieces) {
      canvas.save();
      canvas.translate(c.x * size.width, c.y * size.height);
      canvas.rotate(c.rot);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: c.size, height: c.size * 0.55), const Radius.circular(1.5)),
        Paint()..color = c.color.withValues(alpha: (c.life / 1.5).clamp(0.0, 1.0)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => true;
}
