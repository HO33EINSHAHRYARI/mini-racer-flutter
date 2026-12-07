import 'dart:convert';
import 'dart:math';
import 'dart:ui' show ImageFilter;
import 'dart:ui' as ui show Image, instantiateImageCodec;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  final BuiltTrack? precomputedTrack;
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
    this.precomputedTrack,
    required this.onFinish,
    this.onRank,
  });

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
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
  final Set<int> _leftPointers = {};
  final Set<int> _rightPointers = {};
  String racePhase = 'countdown'; // countdown | racing | finished
  bool _paused = false;
  bool _exitDialogOpen = false;
  double countdownTimer = 2.4;
  int lastBeepSec = 4;
  double raceElapsedMs = 0;
  int _nextSector = 1;
  int _runGen = 0;
  final List<SkidSegment> skidSegments = [];
  final List<RaceParticle> particles = [];
  final List<List<double>> recordedGhost = [];
  double lastGhostSampleMs = -100;
  GhostData? activeGhost;
  ui.Image? _ghostAvatarImage;
  double wallHitCooldown = 0;
  bool wasTouchingWall = false;
  String? finishRankMsg;
  bool _submittingRank = false;
  int? _finishOnlineRank;
  int? _finishOnlineTotal;
  int? _thisRunRank;
  bool isNewRecord = false;
  bool _isNewTrackRecord = false;
  bool _isFirstEmptyTrackRecord = false;
  bool _beatPersonalThisRun = false;
  int? _sessionBestMs;
  int? _finishDeltaMs;
  final List<_ConfettiPiece> _confetti = [];

  static final Random _fxRng = Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionBestMs = widget.personalBestMs;
    // Defer immersiveSticky until the route transition completes so the HUD never jumps mid-fade.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final routeAnim = ModalRoute.of(context)?.animation;
      if (routeAnim == null || routeAnim.isCompleted) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        void onStatus(AnimationStatus status) {
          if (status == AnimationStatus.completed) {
            routeAnim.removeStatusListener(onStatus);
            if (mounted) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
          }
        }
        routeAnim.addStatusListener(onStatus);
      }
    });
    _sound.init().then((_) {
      final ls = WidgetsBinding.instance.lifecycleState;
      if (mounted &&
          !_paused &&
          !_exitDialogOpen &&
          racePhase != 'finished' &&
          ls != AppLifecycleState.paused &&
          ls != AppLifecycleState.inactive) {
        _sound.startMusic();
      }
    });
    preloadCarSprites();
    track = widget.precomputedTrack ?? buildTrack(widget.config);
    _resetRace();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _leftPointers.clear();
      _rightPointers.clear();
      leftHeld = false;
      rightHeld = false;
      _sound.stopEngine();
      _sound.stopMusic();
      if (racePhase != 'finished' && !_paused && !_exitDialogOpen && mounted) {
        setState(() => _paused = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (racePhase != 'finished' && !_paused && !_exitDialogOpen && mounted) {
        _sound.startMusic();
      }
    }
  }

  Future<void> _loadGhost() async {
    final gen = _runGen;
    final res = await ApiService.getLeaderboard(widget.config.id);
    if (!mounted || gen != _runGen || res.topGhost == null) return;
    final ghost = res.topGhost!;
    setState(() => activeGhost = ghost);

    String? photoB64 = ghost.avatarPhoto;
    if (photoB64 == null || photoB64.isEmpty) {
      for (final e in res.entries) {
        if (e.player.trim().toLowerCase() == ghost.player.trim().toLowerCase() &&
            e.avatarPhoto != null &&
            e.avatarPhoto!.isNotEmpty) {
          photoB64 = e.avatarPhoto;
          break;
        }
      }
    }
    if (photoB64 == null || photoB64.isEmpty) {
      final prof = await ApiService.getPlayerProfile(ghost.player);
      if (!mounted || gen != _runGen) return;
      photoB64 = prof.avatarPhoto;
    }
    if (photoB64 != null && photoB64.isNotEmpty) {
      try {
        final raw = photoB64.contains(',') ? photoB64.split(',').last : photoB64;
        final bytes = base64Decode(raw);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (!mounted || gen != _runGen) {
          frame.image.dispose();
          return;
        }
        setState(() {
          _ghostAvatarImage?.dispose();
          _ghostAvatarImage = frame.image;
        });
      } catch (_) {}
    }
  }

  void _resetRace() {
    final wasFinished = racePhase == 'finished';
    _runGen++;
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
    _leftPointers.clear();
    _rightPointers.clear();
    leftHeld = false;
    rightHeld = false;
    _paused = false;
    skidSegments.clear();
    particles.clear();
    recordedGhost.clear();
    lastGhostSampleMs = -100;
    _nextSector = 1;
    raceElapsedMs = 0;
    racePhase = 'countdown';
    countdownTimer = 2.4;
    lastBeepSec = 4;
    wallHitCooldown = 0;
    wasTouchingWall = false;
    finishRankMsg = null;
    _submittingRank = false;
    _finishOnlineRank = null;
    _finishOnlineTotal = null;
    _thisRunRank = null;
    isNewRecord = false;
    _isNewTrackRecord = false;
    _isFirstEmptyTrackRecord = false;
    _beatPersonalThisRun = false;
    _finishDeltaMs = null;
    _confetti.clear();
    if (activeGhost == null || wasFinished) {
      _loadGhost();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_paused) return;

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
    steerInput += (targetSteer - steerInput) * (1.0 - exp(-14.0 * dt));
    wheelAngle = steerInput * 0.45;

    final isTrack = track.config.env == 'track';
    final maxSpeed = isTrack ? 615.0 : 575.0;
    const accel = 445.0;
    final turnRate = isTrack ? 3.35 : 3.25;

    final steerAbs = steerInput.abs();
    final speedFactor = (carSpeed / 240).clamp(0.28, 1.0);
    carAngle += steerInput * turnRate * speedFactor * dt;

    final targetCruise = onRoad ? maxSpeed : maxSpeed * 0.56;
    final turnDrag = steerAbs * 150.0;
    if (carSpeed < targetCruise) {
      carSpeed = min(targetCruise, carSpeed + (accel - turnDrag * 0.45) * dt);
    } else {
      carSpeed = max(targetCruise, carSpeed - 280 * dt);
    }
    if (steerAbs > 0.15 && carSpeed > 185.0) {
      carSpeed = max(185.0, carSpeed - turnDrag * dt);
    }

    final grip = onRoad ? 7.5 : 4.2;
    final gripAlpha = 1.0 - exp(-grip * dt);
    carVx += (cos(carAngle) * carSpeed - carVx) * gripAlpha;
    carVy += (sin(carAngle) * carSpeed - carVy) * gripAlpha;
    carX += carVx * dt;
    carY += carVy * dt;

    final prevIdx = nearestIdx;
    final near = findNearestTrackPoint(track, carX, carY, prevIdx);
    nearestIdx = near.idx;

    final halfRoad = track.config.roadWidth * 0.5;
    final wallLimit = halfRoad + 2.0;
    onRoad = near.dist <= halfRoad + 1.0;

    // Continuous segment projection between prev/next track points for smooth barrier collision
    final ptsLen = track.pts.length;
    final pCur = track.pts[near.idx];
    final pPrev = track.pts[(near.idx - 1 + ptsLen) % ptsLen];
    final pNext = track.pts[(near.idx + 1) % ptsLen];
    double bestProjX = pCur.x, bestProjY = pCur.y;
    double bestDistSq = (carX - pCur.x) * (carX - pCur.x) + (carY - pCur.y) * (carY - pCur.y);
    for (final seg in [(pPrev, pCur), (pCur, pNext)]) {
      final ax = seg.$1.x, ay = seg.$1.y;
      final abx = seg.$2.x - ax, aby = seg.$2.y - ay;
      final abLenSq = abx * abx + aby * aby;
      if (abLenSq > 0.0001) {
        final t = (((carX - ax) * abx + (carY - ay) * aby) / abLenSq).clamp(0.0, 1.0);
        final px = ax + abx * t;
        final py = ay + aby * t;
        final dSq = (carX - px) * (carX - px) + (carY - py) * (carY - py);
        if (dSq < bestDistSq) {
          bestDistSq = dSq;
          bestProjX = px;
          bestProjY = py;
        }
      }
    }
    final segDist = sqrt(bestDistSq);

    if (wallHitCooldown > 0) wallHitCooldown -= dt;
    final touchingWall = segDist > wallLimit;
    if (touchingWall) {
      final dx = carX - bestProjX;
      final dy = carY - bestProjY;
      final nx = dx / (segDist == 0 ? 1 : segDist);
      final ny = dy / (segDist == 0 ? 1 : segDist);
      carX = bestProjX + nx * wallLimit;
      carY = bestProjY + ny * wallLimit;
      final vDotN = carVx * nx + carVy * ny;
      if (vDotN > 0) {
        carVx -= vDotN * nx * 1.18;
        carVy -= vDotN * ny * 1.18;
      }
      // Deflect toward nearest track tangent (forward or reverse) without 180-deg flip
      final fwdAng = atan2(near.pt.ty, near.pt.tx);
      final fwdDiff = atan2(sin(fwdAng - carAngle), cos(fwdAng - carAngle));
      final targetAng = fwdDiff.abs() <= (pi / 2) ? fwdAng : (fwdAng + pi);
      final angDiff = atan2(sin(targetAng - carAngle), cos(targetAng - carAngle));
      carAngle += angDiff * (1.0 - exp(-5.0 * dt));
      if (!wasTouchingWall) {
        final impactPenalty = (vDotN.abs() / maxSpeed).clamp(0.10, 0.42);
        carSpeed = max(55.0, carSpeed * (1.0 - impactPenalty));
      } else {
        carSpeed = max(55.0, carSpeed * exp(-1.6 * dt));
      }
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
    drifting = (slipAngle > 0.11 && carSpeed > 185) || (steerAbs > 0.52 && carSpeed > 220);

    final rearX = carX - cos(carAngle) * 14;
    final rearY = carY - sin(carAngle) * 14;
    final perpX = -sin(carAngle) * 8.5;
    final perpY = cos(carAngle) * 8.5;
    final rL = Offset(rearX + perpX, rearY + perpY);
    final rR = Offset(rearX - perpX, rearY - perpY);

    if (drifting && onRoad) {
      if (prevRearL != null && prevRearR != null) {
        const a = 0.64;
        const skCol = Color(0xFF04060A);
        skidSegments.add(SkidSegment(prevRearL!.dx, prevRearL!.dy, rL.dx, rL.dy, a, color: skCol));
        skidSegments.add(SkidSegment(prevRearR!.dx, prevRearR!.dy, rR.dx, rR.dy, a, color: skCol));
        if (skidSegments.length > 480) skidSegments.removeRange(0, 2);
      }
      prevRearL = rL;
      prevRearR = rR;
    } else {
      prevRearL = null;
      prevRearR = null;
    }

    if (drifting) {
      // Sling-Drift style soft white-grey misty smoke over bold black skid marks
      final smokeCol = widget.trailSkin.id == 'smoke'
          ? const Color(0xFFE2E8F0)
          : Color.lerp(const Color(0xFFE2E8F0), widget.trailSkin.color.withValues(alpha: 1.0), 0.30)!;
      for (final wheelPos in [rL, rR]) {
        if (_fxRng.nextDouble() < 0.85) {
          final life = 0.42 + _fxRng.nextDouble() * 0.16;
          particles.add(RaceParticle(
            x: wheelPos.dx + (_fxRng.nextDouble() - 0.5) * 6.0,
            y: wheelPos.dy + (_fxRng.nextDouble() - 0.5) * 6.0,
            vx: -carVx * 0.08 + (_fxRng.nextDouble() - 0.5) * 28,
            vy: -carVy * 0.08 + (_fxRng.nextDouble() - 0.5) * 28,
            life: life,
            maxLife: life,
            size: 13.0 + _fxRng.nextDouble() * 6.0,
            growRate: 26.0 + _fxRng.nextDouble() * 14.0,
            isSmoke: true,
            color: smokeCol,
          ));
        }
      }
      if (particles.length > 180) {
        particles.removeRange(0, particles.length - 180);
      }
    }

    final dragFactor = pow(0.08, dt).toDouble();
    for (int i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      if (p.isSmoke) {
        p.vx *= dragFactor;
        p.vy *= dragFactor;
        p.size += p.growRate * dt;
      }
      p.life -= dt;
      if (p.life <= 0) particles.removeAt(i);
    }

    if (raceElapsedMs - lastGhostSampleMs >= 40 && recordedGhost.length < 1500) {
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
    if (sector == _nextSector) {
      _nextSector++;
    }
    if (prevIdx > n * 0.85 && near.idx < n * 0.15 && _nextSector >= 4) {
      _finishRace();
    }

    final lookX = carX + cos(carAngle) * (carSpeed * 0.16);
    final lookY = carY + sin(carAngle) * (carSpeed * 0.16);
    final camAlpha = 1.0 - exp(-8.5 * dt);
    camX += (lookX - camX) * camAlpha;
    camY += (lookY - camY) * camAlpha;
    camShake = max(0.0, camShake - dt * 22);
    _sound.updateEngine(carSpeed);

    setState(() {});
  }

  Future<void> _finishRace() async {
    final gen = _runGen;
    racePhase = 'finished';
    _leftPointers.clear();
    _rightPointers.clear();
    leftHeld = false;
    rightHeld = false;
    _paused = false;
    camShake = 0;
    HapticFeedback.mediumImpact();
    _sound.stopEngine();
    _sound.playFinish();

    if (raceElapsedMs > lastGhostSampleMs && recordedGhost.length < 1500) {
      recordedGhost.add([
        double.parse((raceElapsedMs / 1000).toStringAsFixed(3)),
        double.parse(carX.toStringAsFixed(1)),
        double.parse(carY.toStringAsFixed(1)),
        double.parse(carAngle.toStringAsFixed(3)),
      ]);
    }

    final finalMs = raceElapsedMs.round();
    final hadPrevPersonal = _sessionBestMs != null;
    final trackMs = activeGhost?.timeMs;
    _finishDeltaMs = trackMs != null ? (finalMs - trackMs) : null;
    final beatPersonal = !hadPrevPersonal || finalMs < _sessionBestMs!;
    _beatPersonalThisRun = beatPersonal;
    if (beatPersonal) {
      _sessionBestMs = finalMs;
    }
    final beatWorld = trackMs != null && finalMs < trackMs;
    final isFirstEverOnEmptyTrack = trackMs == null;
    _isNewTrackRecord = beatWorld || isFirstEverOnEmptyTrack;
    _isFirstEmptyTrackRecord = isFirstEverOnEmptyTrack;
    if (_isNewTrackRecord) {
      isNewRecord = true;
      _spawnConfetti();
    }
    int medals = 0;
    if (finalMs <= track.bronzeMs) medals = 1;
    if (finalMs <= track.silverMs) medals = 2;
    if (finalMs <= track.goldMs) medals = 3;
    widget.onFinish(finalMs, medals);

    final estRunRank = beatPersonal ? null : ApiService.estimateRunRank(widget.config.id, finalMs);
    final isGuest = widget.authToken == null || widget.authToken!.trim().isEmpty;
    if (isGuest) {
      if (beatPersonal && recordedGhost.isNotEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('mr_guest_ghost_${widget.config.id}', jsonEncode(recordedGhost));
        } catch (_) {}
      }
      if (mounted && gen == _runGen) {
        setState(() {
          _submittingRank = false;
          _thisRunRank = estRunRank;
          finishRankMsg = 'ثبت محلی • برای ثبت در جدول رکوردها وارد حساب شوید';
        });
      }
      return;
    }

    setState(() {
      _submittingRank = true;
      finishRankMsg = null;
      _thisRunRank = estRunRank;
    });
    final res = await ApiService.submitScore(
      trackId: widget.config.id,
      player: widget.playerName,
      timeMs: finalMs,
      car: widget.carSkin.id,
      ghost: List<List<double>>.from(recordedGhost),
      avatarId: widget.avatarId,
      token: widget.authToken,
      aliases: widget.aliases,
    );
    if (res.ok && res.rank != null && gen == _runGen) {
      widget.onRank?.call(res.rank!);
    }
    if (mounted && gen == _runGen) {
      if (res.ok && res.rank != null) {
        if (res.rank == 1 && !isNewRecord && (trackMs == null || finalMs < trackMs)) {
          isNewRecord = true;
          _isNewTrackRecord = true;
          _spawnConfetti();
          HapticFeedback.heavyImpact();
        } else if (res.rank! > 1 && _isFirstEmptyTrackRecord) {
          isNewRecord = false;
          _isNewTrackRecord = false;
          _isFirstEmptyTrackRecord = false;
          _confetti.clear();
        }
      }
      final String? errMsg;
      if (res.ok && res.rank != null) {
        errMsg = null;
      } else if (res.error == 'banned') {
        errMsg = 'حساب یا دستگاه شما مسدود است؛ رکورد ثبت نشد';
      } else if (res.error != null &&
          res.error != 'unauthorized' &&
          !res.error!.startsWith('HTTP 5') &&
          res.error != 'HTTP 408' &&
          res.error != 'HTTP 429' &&
          res.error != 'HTTP 403') {
        errMsg = 'رکورد توسط سرور تأیید نشد (${res.error})';
      } else {
        errMsg = 'رکورد ذخیره شد (همگام‌سازی خودکار با اینترنت)';
      }
      setState(() {
        _submittingRank = false;
        if (res.ok && res.rank != null) {
          _finishOnlineRank = res.rank;
          _finishOnlineTotal = res.total;
          if (beatPersonal) {
            _thisRunRank = res.rank;
          } else {
            _thisRunRank = res.roundRank ?? _thisRunRank ?? res.rank;
          }
        }
        finishRankMsg = errMsg;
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
    _runGen++;
    WidgetsBinding.instance.removeObserver(this);
    RacePainter.disposeStaticCache(track);
    _ghostAvatarImage?.dispose();
    _ghostAvatarImage = null;
    _ticker.dispose();
    _sound.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<bool?> _showRaceNeonConfirmDialog({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String message,
    required String cancelLabel,
    required String confirmLabel,
    Color confirmBg = const Color(0xFF7C3AED),
    Color confirmBorder = const Color(0xAAF0ABFC),
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: Container(
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x55A855F7), blurRadius: 24, offset: Offset(0, 6)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22.5),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF231144), Color(0xFF120824), Color(0xFF0A0516)],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: iconColor.withValues(alpha: 0.16),
                      border: Border.all(color: iconColor.withValues(alpha: 0.65), width: 1.2),
                      boxShadow: [BoxShadow(color: iconColor.withValues(alpha: 0.35), blurRadius: 16)],
                    ),
                    child: Icon(icon, color: iconColor, size: 25),
                  ),
                  const SizedBox(height: 12),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.5)),
                  const SizedBox(height: 18),
                  Row(
                    children: [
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
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Center(
                              child: Text(cancelLabel, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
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
                            onPressed: () => Navigator.pop(ctx, true),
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
          ),
        ),
      ),
    );
  }

  Future<void> _confirmRestartRace() async {
    if (racePhase != 'racing' || raceElapsedMs <= 2500) {
      _sound.stopEngine();
      setState(_resetRace);
      return;
    }
    if (_exitDialogOpen) return;
    _exitDialogOpen = true;
    setState(() {
      _paused = true;
      _leftPointers.clear();
      _rightPointers.clear();
      leftHeld = false;
      rightHeld = false;
    });
    _sound.stopEngine();
    _sound.stopMusic();
    final shouldRestart = await _showRaceNeonConfirmDialog(
      icon: Icons.refresh_rounded,
      iconColor: const Color(0xFFC084FC),
      title: 'شروع مجدد؟',
      message: 'آیا می‌خواهید این دور را از ابتدا شروع کنید؟',
      cancelLabel: 'ادامه',
      confirmLabel: 'شروع مجدد',
    );
    if (!mounted) return;
    _exitDialogOpen = false;
    if (shouldRestart == true) {
      setState(_resetRace);
      _sound.startMusic();
    } else {
      setState(() => _paused = false);
      if (racePhase == 'racing') _sound.startEngine();
      _sound.startMusic();
    }
  }

  Future<void> _confirmExitRace() async {
    if (_exitDialogOpen || racePhase != 'racing') return;
    _exitDialogOpen = true;
    setState(() {
      _paused = true;
      _leftPointers.clear();
      _rightPointers.clear();
      leftHeld = false;
      rightHeld = false;
    });
    _sound.stopEngine();
    _sound.stopMusic();
    final shouldExit = await _showRaceNeonConfirmDialog(
      icon: Icons.pause_circle_rounded,
      iconColor: const Color(0xFFFB7185),
      title: 'خروج از مسابقه؟',
      message: 'با خروج از مسابقه، رکورد این دور ثبت نمی‌شود.',
      cancelLabel: 'ادامه مسابقه',
      confirmLabel: 'خروج',
      confirmBg: const Color(0xFFDC2626),
      confirmBorder: const Color(0xCCFB7185),
    );
    if (!mounted) return;
    _exitDialogOpen = false;
    if (shouldExit == true) {
      Navigator.of(context).pop();
    } else {
      setState(() => _paused = false);
      if (racePhase == 'racing') _sound.startEngine();
      _sound.startMusic();
    }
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
    return PopScope(
      canPop: racePhase == 'finished',
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_paused && !_exitDialogOpen) {
          setState(() => _paused = false);
          if (racePhase == 'racing') _sound.startEngine();
          _sound.startMusic();
        } else if (racePhase == 'racing') {
          _confirmExitRace();
        } else if (racePhase == 'countdown') {
          Navigator.of(context).pop();
        }
      },
      child: Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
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
                ghostAvatarImage: _ghostAvatarImage,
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
                    onPointerDown: (e) {
                      _leftPointers.add(e.pointer);
                      if (!leftHeld) setState(() => leftHeld = true);
                    },
                    onPointerUp: (e) {
                      _leftPointers.remove(e.pointer);
                      if (_leftPointers.isEmpty && leftHeld) setState(() => leftHeld = false);
                    },
                    onPointerCancel: (e) {
                      _leftPointers.remove(e.pointer);
                      if (_leftPointers.isEmpty && leftHeld) setState(() => leftHeld = false);
                    },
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
                    onPointerDown: (e) {
                      _rightPointers.add(e.pointer);
                      if (!rightHeld) setState(() => rightHeld = true);
                    },
                    onPointerUp: (e) {
                      _rightPointers.remove(e.pointer);
                      if (_rightPointers.isEmpty && rightHeld) setState(() => rightHeld = false);
                    },
                    onPointerCancel: (e) {
                      _rightPointers.remove(e.pointer);
                      if (_rightPointers.isEmpty && rightHeld) setState(() => rightHeld = false);
                    },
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
                          _hudIconBtn(
                            Icons.menu_rounded,
                            () => racePhase == 'racing' ? _confirmExitRace() : Navigator.pop(context),
                          ),
                          const SizedBox(width: 4),
                          _hudIconBtn(
                            Icons.refresh_rounded,
                            _confirmRestartRace,
                          ),
                          const SizedBox(width: 4),
                          _hudIconBtn(
                            SoundService.sfxEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            () => setState(() => _sound.toggleSfx()),
                            muted: !SoundService.sfxEnabled,
                          ),
                          const SizedBox(width: 4),
                          _hudIconBtn(
                            SoundService.musicEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
                            () => setState(() => _sound.toggleMusic()),
                            muted: !SoundService.musicEnabled,
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      _hudGlassBox(
                        width: 84,
                        height: 38,
                        radius: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5.5,
                                  height: 5.5,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: racePhase == 'racing' ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                    boxShadow: [
                                      BoxShadow(
                                        color: (racePhase == 'racing' ? const Color(0xFF22C55E) : const Color(0xFFF59E0B)).withValues(alpha: 0.8),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formatTime(raceElapsedMs.round()),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    height: 1.05,
                                    letterSpacing: 0.3,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  deltaText,
                                  maxLines: 1,
                                  style: TextStyle(fontSize: 8.2, height: 1.1, fontWeight: FontWeight.w800, color: deltaCol),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: _hudGlassBox(
                          height: 38,
                          radius: 12,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Center(
                            child: Directionality(
                              textDirection: TextDirection.rtl,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.route_rounded, color: Color(0xFFC084FC), size: 12),
                                    const SizedBox(width: 4),
                                    Text(
                                      widget.config.title,
                                      maxLines: 1,
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Builder(builder: (_) {
                    final playerProg = track.pts.isEmpty
                        ? 0.0
                        : ((nearestIdx > track.pts.length * 0.85 && _nextSector <= 1)
                            ? 0.0
                            : (nearestIdx / track.pts.length).clamp(0.0, 1.0));
                    final ghostMs = activeGhost?.timeMs;
                    final ghostProg = (ghostMs != null && ghostMs > 0) ? (raceElapsedMs / ghostMs).clamp(0.0, 1.0) : null;
                    return _hudGlassBox(
                      radius: 12,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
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
                              height: 11,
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
                                        left: (c.maxWidth * ghostProg - 4.5).clamp(0.0, (c.maxWidth - 9).clamp(0.0, double.infinity)),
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
                                      left: (c.maxWidth * playerProg - 5).clamp(0.0, (c.maxWidth - 10).clamp(0.0, double.infinity)),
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
                          _hudGlassBox(
                            width: 96,
                            height: 96,
                            isCircle: true,
                            child: SizedBox.expand(
                              child: CustomPaint(
                                painter: _SpeedometerGaugePainter(speed: carSpeed, gear: gear, kmh: kmh),
                              ),
                            ),
                          ),
                          if (drifting) ...[
                            const SizedBox(width: 8),
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0xFFEC4899), Color(0xFF7C3AED)]),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: const Color(0xCCF9A8D4)),
                                boxShadow: const [BoxShadow(color: Color(0x66EC4899), blurRadius: 12)],
                              ),
                              child: const Text('دریفت', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white)),
                            ),
                          ],
                        ],
                      ),
                      _hudGlassBox(
                        width: 96,
                        height: 96,
                        radius: 20,
                        padding: const EdgeInsets.all(6),
                        child: SizedBox.expand(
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
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // F1 Countdown Overlay (Pro Glassmorphic Neon Start Gantry matching Finish Modal)
          if (racePhase == 'countdown')
            IgnorePointer(child: _buildCountdownOverlay()),

          // Lifecycle Pause Overlay (prevents softlock when returning from background)
          if (_paused && !_exitDialogOpen && racePhase != 'finished')
            Positioned.fill(
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Container(
                  color: const Color(0xB806040E),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(color: Color(0x55A855F7), blurRadius: 26, offset: Offset(0, 6)),
                        BoxShadow(color: Colors.black87, blurRadius: 20, offset: Offset(0, 10)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Stack(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF251146), Color(0xFF130926), Color(0xFF0A0516)],
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFFC084FC).withValues(alpha: 0.16),
                                    border: Border.all(color: const Color(0xFFC084FC).withValues(alpha: 0.65), width: 1.2),
                                    boxShadow: [BoxShadow(color: const Color(0xFFC084FC).withValues(alpha: 0.35), blurRadius: 16)],
                                  ),
                                  child: const Icon(Icons.pause_rounded, color: Color(0xFFC084FC), size: 28),
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'مسابقه متوقف شد',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w900),
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  height: 44,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Color(0xCCDDD6FE), width: 1.25),
                                      backgroundColor: const Color(0xFF7C3AED),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                      padding: EdgeInsets.zero,
                                    ),
                                    onPressed: () {
                                      setState(() => _paused = false);
                                      if (racePhase == 'racing') _sound.startEngine();
                                      _sound.startMusic();
                                    },
                                    child: const Center(
                                      child: Text('ادامه مسابقه', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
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
                                          onPressed: () {
                                            setState(_resetRace);
                                            _sound.startMusic();
                                          },
                                          child: const Center(
                                            child: Text('شروع مجدد', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            side: const BorderSide(color: Color(0xCCFB7185), width: 1.25),
                                            backgroundColor: const Color(0xFFDC2626),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                            padding: EdgeInsets.zero,
                                          ),
                                          onPressed: () => Navigator.of(context).pop(),
                                          child: const Center(
                                            child: Text('خروج', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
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
                                painter: _FinishBorderPainter(radius: 24, isNewRecord: true),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Finish Modal with Trophy/Flags header, Glassmorphic Neon Card & celebration confetti
          if (racePhase == 'finished')
            _buildFinishModal(context),
        ],
      ),
      ),
    ),
    );
  }

  Widget _buildCountdownOverlay() {
    final sec = lastBeepSec.clamp(1, 3);
    final litCount = (4 - sec).clamp(1, 3);
    final goFlash = countdownTimer <= 0.22;
    final subFrac = ((countdownTimer % 0.8) / 0.8).clamp(0.0, 1.0);
    final numScale = 1.0 + 0.16 * Curves.easeOut.transform(subFrac);
    final progress = (1.0 - (countdownTimer / 2.4)).clamp(0.0, 1.0);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(
                    color: goFlash ? const Color(0x5534D399) : const Color(0x55A855F7),
                    blurRadius: 34,
                    spreadRadius: 1,
                    offset: const Offset(0, 4),
                  ),
                  const BoxShadow(color: Color(0x2AFBBF24), blurRadius: 24, offset: Offset(0, -6)),
                  const BoxShadow(color: Color(0xB3000000), blurRadius: 28, offset: Offset(0, 14)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xDC231244), Color(0xEC100820)],
                      ),
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _FinishCardCheckeredPainter(isNewRecord: true),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _FinishBorderPainter(radius: 26, isNewRecord: true),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Pro 3-Pod Start Gantry synced with 3 beeps
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0xFF1A122E), Color(0xFF0A0614)],
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: const Color(0x44C084FC), width: 1.1),
                                  boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 4))],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List.generate(3, (i) {
                                    final on = goFlash || i < litCount;
                                    final lightCol = goFlash ? const Color(0xFF34D399) : const Color(0xFFEF4444);
                                    final lightHi = goFlash ? const Color(0xFFA7F3D0) : const Color(0xFFFCA5A5);
                                    final lightDark = goFlash ? const Color(0xFF065F46) : const Color(0xFF7F1D1D);
                                    return Container(
                                      width: 28,
                                      height: 28,
                                      margin: const EdgeInsets.symmetric(horizontal: 4),
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF07040E),
                                        border: Border.all(color: const Color(0x28FFFFFF), width: 0.9),
                                      ),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: on
                                              ? RadialGradient(colors: [lightHi, lightCol, lightDark])
                                              : const RadialGradient(colors: [Color(0xFF241C38), Color(0xFF100A1C)]),
                                          border: Border.all(
                                            color: on ? lightHi.withValues(alpha: 0.9) : const Color(0x28FFFFFF),
                                            width: 1.0,
                                          ),
                                          boxShadow: on
                                              ? [BoxShadow(color: lightCol.withValues(alpha: 0.85), blurRadius: 14, spreadRadius: 1)]
                                              : null,
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                              const SizedBox(height: 14),
                              // Big Pop Countdown Digit
                              Transform.scale(
                                scale: numScale,
                                child: Text(
                                  goFlash ? 'حرکت!' : '$sec',
                                  style: TextStyle(
                                    fontSize: goFlash ? 38 : 52,
                                    fontWeight: FontWeight.w900,
                                    fontStyle: FontStyle.italic,
                                    color: goFlash ? const Color(0xFF6EE7B7) : Colors.white,
                                    height: 1.0,
                                    shadows: [
                                      Shadow(
                                        color: goFlash ? const Color(0xCC10B981) : const Color(0xCCA855F7),
                                        blurRadius: 18,
                                      ),
                                      const Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              // Launch Readiness Progress Bar
                              SizedBox(
                                width: 148,
                                child: Container(
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: const Color(0x44000000),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: progress,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: goFlash
                                              ? const [Color(0xFF34D399), Color(0xFF6EE7B7)]
                                              : const [Color(0xFFA855F7), Color(0xFFFBBF24)],
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                        boxShadow: [
                                          BoxShadow(
                                            color: goFlash ? const Color(0x9934D399) : const Color(0x99A855F7),
                                            blurRadius: 6,
                                          ),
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
                    ),
                  ),
                ),
              ),
            ),
            // Overlapping Top Title Pill (matches Finish Modal track pill)
            Positioned(
              top: -15,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 270),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5.5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF3F2E6B), Color(0xFF1F143A)],
                    ),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: const Color(0xCCFDE68A), width: 1.2),
                    boxShadow: const [
                      BoxShadow(color: Color(0x66A855F7), blurRadius: 12),
                      BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bolt_rounded, color: Color(0xFFFBBF24), size: 15),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          widget.config.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinishModal(BuildContext context) {
    final accentCol = isNewRecord ? const Color(0xFFFBBF24) : const Color(0xFFFB7185);
    final deltaSec = _finishDeltaMs != null ? (_finishDeltaMs!.abs() / 1000).toStringAsFixed(2) : null;
    final bool improved = _finishDeltaMs != null && _finishDeltaMs! < 0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(
      children: [
        if (_confetti.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _ConfettiPainter(_confetti)),
            ),
          ),
        Container(
          color: const Color(0xA606040E),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.86, end: 1.0),
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) => Transform.scale(
              scale: scale,
              child: Opacity(opacity: scale.clamp(0.0, 1.0), child: child),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                  // Overlapping Trophy / Checkered Flags + Track Title Pill + Main Card
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: [
                      // Main Glassmorphic Neon Card
                      Container(
                        margin: const EdgeInsets.only(top: 90),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: [
                            BoxShadow(
                              color: isNewRecord ? const Color(0x44A855F7) : const Color(0x44EF4444),
                              blurRadius: 34,
                              spreadRadius: 1,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: isNewRecord ? const Color(0x2AFBBF24) : const Color(0x28FB7185),
                              blurRadius: 28,
                              offset: const Offset(0, -6),
                            ),
                            const BoxShadow(color: Color(0xB3000000), blurRadius: 28, offset: Offset(0, 14)),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(26),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: isNewRecord
                                      ? const [Color(0xDC231244), Color(0xEC100820)]
                                      : const [Color(0xDC381122), Color(0xEC170814)],
                                ),
                                borderRadius: BorderRadius.circular(26),
                              ),
                              child: Stack(
                                children: [
                                  // Subtle checkered flag pattern on left & right sides
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _FinishCardCheckeredPainter(isNewRecord: isNewRecord),
                                    ),
                                  ),
                                  // Glowing gradient border + corner sparkles
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _FinishBorderPainter(
                                        radius: 26,
                                        isNewRecord: isNewRecord,
                                      ),
                                    ),
                                  ),
                                  // Card Inner Content
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(18, 36, 18, 20),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // Neon Stopwatch + Big Tabular Time
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            textDirection: TextDirection.ltr,
                                            children: [
                                              SizedBox(
                                                width: 48,
                                                height: 48,
                                                child: CustomPaint(
                                                  painter: _NeonStopwatchPainter(
                                                    color: isNewRecord ? const Color(0xFFC084FC) : const Color(0xFFFB7185),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Text(
                                                formatTime(raceElapsedMs.round()),
                                                style: TextStyle(
                                                  fontSize: 38,
                                                  fontWeight: FontWeight.w900,
                                                  fontStyle: FontStyle.italic,
                                                  color: Colors.white,
                                                  letterSpacing: 1.0,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                  shadows: [
                                                    Shadow(
                                                      color: isNewRecord ? const Color(0x88A855F7) : const Color(0x88EF4444),
                                                      blurRadius: 16,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 14),

                                        // Record / Delta Status Capsule (Both New Record & Normal Finish)
                                        if (isNewRecord)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [Color(0xB39D174D), Color(0xB37E22CE)],
                                              ),
                                              borderRadius: BorderRadius.circular(99),
                                              border: Border.all(color: const Color(0xCCF472B6), width: 1.3),
                                              boxShadow: const [
                                                BoxShadow(color: Color(0x44EC4899), blurRadius: 16),
                                              ],
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFBBF24), size: 19),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    _isFirstEmptyTrackRecord
                                                        ? 'اولین رکورد پیست ثبت شد!'
                                                        : (deltaSec != null && improved
                                                            ? 'رکورد جدید پیست! -$deltaSec ثانیه'
                                                            : 'رکورد جدید پیست!'),
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontWeight: FontWeight.w900,
                                                      fontSize: 12.5,
                                                      fontFeatures: [FontFeature.tabularFigures()],
                                                    ),
                                                  ),
                                                ),
                                                if (improved) ...[
                                                  const SizedBox(width: 5),
                                                  const Icon(Icons.arrow_upward_rounded, color: Color(0xFF6EE7B7), size: 15),
                                                ],
                                              ],
                                            ),
                                          )
                                        else if (_finishDeltaMs == 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [Color(0xB392400E), Color(0xB378350F)],
                                              ),
                                              borderRadius: BorderRadius.circular(99),
                                              border: Border.all(color: const Color(0xCCFDE047), width: 1.3),
                                              boxShadow: const [
                                                BoxShadow(color: Color(0x44FBBF24), blurRadius: 14),
                                              ],
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.balance_rounded, color: Color(0xFFFDE047), size: 18),
                                                SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    'مساوی با رکورد پیست! (0.00 ثانیه)',
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: Color(0xFFFEF08A),
                                                      fontWeight: FontWeight.w900,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        else
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [Color(0xB3991B1B), Color(0xB37F1D1D)],
                                              ),
                                              borderRadius: BorderRadius.circular(99),
                                              border: Border.all(color: const Color(0xCCFB7185), width: 1.3),
                                              boxShadow: const [
                                                BoxShadow(color: Color(0x44EF4444), blurRadius: 14),
                                              ],
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.trending_down_rounded, color: Color(0xFFFCA5A5), size: 18),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    deltaSec != null && _finishDeltaMs != 0
                                                        ? 'رکورد شکسته نشد (+$deltaSec ثانیه)'
                                                        : 'رکورد جدیدی ثبت نشد!',
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Color(0xFFFEE2E2),
                                                      fontWeight: FontWeight.w900,
                                                      fontSize: 12,
                                                      fontFeatures: [FontFeature.tabularFigures()],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        if (_isNewTrackRecord || _finishDeltaMs != null) ...[
                                          const SizedBox(height: 6),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 10),
                                            child: Text(
                                              _isFirstEmptyTrackRecord
                                                  ? 'اولین اسم جدول به نام خودت ثبت شد! 🏁'
                                                  : _isNewTrackRecord
                                                      ? 'شبح قبلی بازنشسته شد! تاج پیست مال توئه 👑'
                                                      : (_finishDeltaMs == 0 || (_finishDeltaMs != null && _finishDeltaMs! <= 300))
                                                          ? 'فقط یه سرِ سپر با صدر جدول فاصله داشتی!'
                                                          : 'یه ذره تیزتر بپیچی، شبحو تو آینه می‌بینی!',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: _isNewTrackRecord
                                                    ? const Color(0xFFFDE68A)
                                                    : const Color(0xFFE2E8F0),
                                                fontSize: 11.2,
                                                fontWeight: FontWeight.w700,
                                                height: 1.35,
                                              ),
                                            ),
                                          ),
                                        ],

                                        const SizedBox(height: 12),

                                        // Online Rank Pill
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: _finishOnlineRank == 1
                                                  ? const [Color(0x44FBBF24), Color(0x66160D26)]
                                                  : const [Color(0x662B194D), Color(0x7710081F)],
                                            ),
                                            borderRadius: BorderRadius.circular(16),
                                            border: Border.all(
                                              color: _finishOnlineRank == 1
                                                  ? const Color(0x99FBBF24)
                                                  : const Color(0x55A78BFA),
                                              width: 1.15,
                                            ),
                                          ),
                                          child: _finishOnlineRank != null
                                              ? Row(
                                                  children: [
                                                    Container(
                                                      width: 30,
                                                      height: 30,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: _finishOnlineRank == 1
                                                            ? const Color(0x28FBBF24)
                                                            : const Color(0x28A855F7),
                                                        border: Border.all(
                                                          color: _finishOnlineRank == 1
                                                              ? const Color(0x88FBBF24)
                                                              : const Color(0x88C084FC),
                                                        ),
                                                      ),
                                                      child: Icon(
                                                        _finishOnlineRank == 1
                                                            ? Icons.workspace_premium_rounded
                                                            : Icons.leaderboard_rounded,
                                                        color: _finishOnlineRank == 1
                                                            ? const Color(0xFFFBBF24)
                                                            : const Color(0xFFC084FC),
                                                        size: 17,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 9),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          Text(
                                                            _beatPersonalThisRun
                                                                ? 'رتبه آنلاین شما'
                                                                : (_thisRunRank != null
                                                                    ? 'رتبه این دور: #$_thisRunRank'
                                                                    : (_finishOnlineRank == 1 ? 'همچنان صدرنشین جدول' : 'بهترین رتبه ثبت‌شده')),
                                                            style: const TextStyle(
                                                              color: Color(0xFFC4B5FD),
                                                              fontSize: 9.8,
                                                              fontWeight: FontWeight.w800,
                                                            ),
                                                          ),
                                                          Text(
                                                            _beatPersonalThisRun
                                                                ? (_finishOnlineTotal != null ? 'از $_finishOnlineTotal راننده' : 'ثبت‌شده در جدول آنلاین')
                                                                : (_finishOnlineTotal != null
                                                                    ? 'بهترین رکورد شما: #$_finishOnlineRank از $_finishOnlineTotal راننده'
                                                                    : 'بهترین رکورد شما: #$_finishOnlineRank'),
                                                            style: const TextStyle(
                                                              color: Colors.white,
                                                              fontSize: 10.8,
                                                              fontWeight: FontWeight.w800,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                                      decoration: BoxDecoration(
                                                        gradient: LinearGradient(
                                                          begin: Alignment.topCenter,
                                                          end: Alignment.bottomCenter,
                                                          colors: (_beatPersonalThisRun ? _finishOnlineRank == 1 : _thisRunRank == 1)
                                                              ? const [Color(0xFFFDE047), Color(0xFFD97706)]
                                                              : const [Color(0xFFA855F7), Color(0xFF6D28D9)],
                                                        ),
                                                        borderRadius: BorderRadius.circular(11),
                                                        border: Border.all(
                                                          color: (_beatPersonalThisRun ? _finishOnlineRank == 1 : _thisRunRank == 1)
                                                              ? const Color(0xFFFEF08A)
                                                              : const Color(0x99E9D5FF),
                                                          width: 1.0,
                                                        ),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: (_beatPersonalThisRun ? _finishOnlineRank == 1 : _thisRunRank == 1)
                                                                ? const Color(0x66FBBF24)
                                                                : const Color(0x669333EA),
                                                            blurRadius: 10,
                                                          ),
                                                        ],
                                                      ),
                                                      child: Directionality(
                                                        textDirection: TextDirection.ltr,
                                                        child: Text(
                                                          '#${_beatPersonalThisRun ? _finishOnlineRank : (_thisRunRank ?? _finishOnlineRank)}',
                                                          style: TextStyle(
                                                            color: (_beatPersonalThisRun ? _finishOnlineRank == 1 : _thisRunRank == 1)
                                                                ? const Color(0xFF1E1304)
                                                                : Colors.white,
                                                            fontSize: 14,
                                                            fontWeight: FontWeight.w900,
                                                            fontFeatures: const [FontFeature.tabularFigures()],
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              : (_submittingRank
                                                  ? const Row(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Icon(Icons.check_circle_rounded, color: Color(0xFF34D399), size: 14),
                                                        SizedBox(width: 5),
                                                        Text(
                                                          'رکورد ثبت شد',
                                                          style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 11, fontWeight: FontWeight.w800),
                                                        ),
                                                        Text('  •  ', style: TextStyle(color: Color(0x66FFFFFF), fontSize: 11)),
                                                        SizedBox(
                                                          width: 12,
                                                          height: 12,
                                                          child: CircularProgressIndicator(
                                                            strokeWidth: 1.8,
                                                            color: Color(0xFFC084FC),
                                                          ),
                                                        ),
                                                        SizedBox(width: 6),
                                                        Text(
                                                          'محاسبه رتبه...',
                                                          style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 11, fontWeight: FontWeight.w800),
                                                        ),
                                                      ],
                                                    )
                                                  : Row(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Icon(
                                                          (finishRankMsg != null && (finishRankMsg!.contains('مسدود') || finishRankMsg!.contains('تأیید نشد')))
                                                              ? Icons.error_outline_rounded
                                                              : Icons.check_circle_rounded,
                                                          color: (finishRankMsg != null && (finishRankMsg!.contains('مسدود') || finishRankMsg!.contains('تأیید نشد')))
                                                              ? const Color(0xFFFB7185)
                                                              : const Color(0xFF34D399),
                                                          size: 14,
                                                        ),
                                                        const SizedBox(width: 6),
                                                        Flexible(
                                                          child: Text(
                                                            finishRankMsg ?? '',
                                                            textAlign: TextAlign.center,
                                                            style: TextStyle(
                                                              color: (finishRankMsg != null && (finishRankMsg!.contains('مسدود') || finishRankMsg!.contains('تأیید نشد')))
                                                                  ? const Color(0xFFFDA4AF)
                                                                  : const Color(0xFFC4B5FD),
                                                              fontSize: 11,
                                                              fontWeight: FontWeight.w700,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    )),
                                        ),

                                        const SizedBox(height: 18),

                                        // Action Buttons Row
                                        Row(
                                          children: [
                                            Expanded(
                                              child: GestureDetector(
                                                onTap: () => setState(_resetRace),
                                                child: Container(
                                                  height: 48,
                                                  decoration: BoxDecoration(
                                                    gradient: const LinearGradient(
                                                      begin: Alignment.topLeft,
                                                      end: Alignment.bottomRight,
                                                      colors: [Color(0xFFA855F7), Color(0xFF6D28D9)],
                                                    ),
                                                    borderRadius: BorderRadius.circular(15),
                                                    border: Border.all(color: const Color(0xAAECFEFF).withValues(alpha: 0.45), width: 1.1),
                                                    boxShadow: const [
                                                      BoxShadow(color: Color(0x669333EA), blurRadius: 16, offset: Offset(0, 4)),
                                                    ],
                                                  ),
                                                  child: const Row(
                                                    mainAxisAlignment: MainAxisAlignment.center,
                                                    children: [
                                                      Icon(Icons.refresh_rounded, color: Colors.white, size: 19),
                                                      SizedBox(width: 6),
                                                      Text('تکرار مسابقه', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: GestureDetector(
                                                onTap: () => Navigator.pop(context),
                                                child: Container(
                                                  height: 48,
                                                  decoration: BoxDecoration(
                                                    color: const Color(0x99120B24),
                                                    borderRadius: BorderRadius.circular(15),
                                                    border: Border.all(color: const Color(0x66A78BFA), width: 1.1),
                                                  ),
                                                  child: const Row(
                                                    mainAxisAlignment: MainAxisAlignment.center,
                                                    children: [
                                                      Icon(Icons.home_outlined, color: Color(0xFFE9D5FF), size: 19),
                                                      SizedBox(width: 6),
                                                      Text('منوی اصلی', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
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

                      // Trophy & Crossed Checkered Flags Graphic (above card)
                      Positioned(
                        top: -5,
                        child: SizedBox(
                          width: 250,
                          height: 118,
                          child: CustomPaint(
                            painter: _FinishTrophyHeaderPainter(isNewRecord: isNewRecord),
                          ),
                        ),
                      ),

                      // Overlapping Track Title Pill with Laurel Wreaths
                      Positioned(
                        top: 72,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 270),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF341863), Color(0xFF1A0D36)],
                            ),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: accentCol.withValues(alpha: 0.78), width: 1.3),
                            boxShadow: [
                              BoxShadow(color: accentCol.withValues(alpha: 0.28), blurRadius: 14),
                              const BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 22,
                                child: CustomPaint(painter: _LaurelPainter(color: accentCol, flip: false)),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  widget.config.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 18,
                                height: 22,
                                child: CustomPaint(painter: _LaurelPainter(color: accentCol, flip: true)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              ),
            ),
          ),
        ),
      ],
    ),
    );
  }

  Widget _hudGlassBox({
    double? width,
    double? height,
    EdgeInsetsGeometry? padding,
    double radius = 12,
    bool isCircle = false,
    required Widget child,
  }) {
    const accent = Color(0xFFA855F7);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.42),
            blurRadius: 14,
            offset: const Offset(0, 2),
          ),
          const BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isCircle ? 999 : radius),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xE83B1D6E), Color(0xEE140B29)],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: isCircle ? 10 : 2,
              right: isCircle ? 10 : 2,
              height: isCircle ? 34 : ((height ?? 38) * 0.48),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(isCircle ? 99 : radius)),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.24),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _HudBtnBorderPainter(
                    radius: isCircle ? 999 : radius,
                    accent: const Color(0xFFC084FC),
                  ),
                ),
              ),
            ),
            if (padding != null)
              Padding(padding: padding, child: child)
            else
              child,
          ],
        ),
      ),
    );
  }

  Widget _hudIconBtn(
    IconData icon,
    VoidCallback onTap, {
    bool muted = false,
  }) {
    const accent = Color(0xFFA855F7);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 37,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: muted ? 0.16 : 0.42),
                blurRadius: muted ? 8 : 14,
                offset: const Offset(0, 2),
              ),
              const BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 4)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Deep violet 3D glass base gradient
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: muted
                          ? const [Color(0xD9201338), Color(0xE60D0818)]
                          : const [Color(0xE83B1D6E), Color(0xEE140B29)],
                    ),
                  ),
                ),
                // Top glossy specular highlight
                Positioned(
                  top: 0,
                  left: 2,
                  right: 2,
                  height: 18,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: muted ? 0.10 : 0.24),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                // Gradient neon violet border
                Positioned.fill(
                  child: CustomPaint(
                    painter: _HudBtnBorderPainter(
                      radius: 14,
                      accent: muted ? const Color(0xFF7C3AED) : const Color(0xFFC084FC),
                    ),
                  ),
                ),
                // Icon with subtle violet glow (RadialGradient avoids Impeller glyph-shadow bug)
                Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!muted)
                      Container(
                        width: 26,
                        height: 26,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [Color(0x66A855F7), Colors.transparent],
                          ),
                        ),
                      ),
                    Icon(
                      icon,
                      color: muted ? const Color(0x99E9D5FF) : Colors.white,
                      size: 19,
                    ),
                  ],
                ),
              ],
            ),
          ),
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
    tp.dispose();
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
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      pieces.isNotEmpty || oldDelegate.pieces.isNotEmpty;
}

class _FinishTrophyHeaderPainter extends CustomPainter {
  final bool isNewRecord;
  const _FinishTrophyHeaderPainter({required this.isNewRecord});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.48;

    // Central radial glow
    final glowColor = isNewRecord ? const Color(0xFFFBBF24) : const Color(0xFFEF4444);
    canvas.drawCircle(
      Offset(cx, cy),
      68,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: 0.44),
            (isNewRecord ? const Color(0xFF7C3AED) : const Color(0xFFFB7185)).withValues(alpha: 0.22),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: 68)),
    );

    // Draw Left & Right Checkered Flags
    _drawFlag(canvas, Offset(cx - 20, cy + 28), -0.48, flip: true);
    _drawFlag(canvas, Offset(cx + 20, cy + 28), 0.48, flip: false);

    _drawTrophy(canvas, Offset(cx, cy), isGold: isNewRecord);

    // Floating 4-point sparkles
    _drawSparkle(canvas, Offset(cx - 56, cy - 28), 7, isNewRecord ? const Color(0xFFFDE047) : const Color(0xFFFCA5A5));
    _drawSparkle(canvas, Offset(cx + 58, cy - 24), 6, isNewRecord ? const Color(0xFFE9D5FF) : const Color(0xFFFB7185));
    _drawSparkle(canvas, Offset(cx + 42, cy - 44), 4.5, isNewRecord ? const Color(0xFFFBBF24) : const Color(0xFFFECDD3));
    _drawSparkle(canvas, Offset(cx - 42, cy - 42), 4, isNewRecord ? const Color(0xFF38BDF8) : const Color(0xFFEF4444));
  }

  void _drawFlag(Canvas canvas, Offset base, double angle, {required bool flip}) {
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(angle);
    if (flip) canvas.scale(-1, 1);

    // Flagpole
    canvas.drawLine(
      const Offset(0, 12),
      const Offset(0, -64),
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(const Offset(0, -65), 3.0, Paint()..color = isNewRecord ? const Color(0xFFFBBF24) : const Color(0xFFFB7185));

    // Waving flag grid (5 cols x 3 rows)
    const cols = 5;
    const rows = 3;
    const cw = 9.5;
    const ch = 9.0;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final wave = sin(c * 0.75) * 2.5;
        final x = 2.0 + c * cw;
        final y = -62.0 + r * ch + wave;
        final isWhite = (r + c) % 2 == 0;
        final rect = Rect.fromLTWH(x, y, cw + 0.4, ch + 0.4);
        canvas.drawRect(
          rect,
          Paint()..color = isWhite ? const Color(0xFFF8FAFC) : const Color(0xFF1E1B2E),
        );
      }
    }
    canvas.restore();
  }

  void _drawTrophy(Canvas canvas, Offset c, {required bool isGold}) {
    canvas.save();
    canvas.translate(c.dx, c.dy - 3);
    canvas.scale(1.17);
    canvas.translate(-c.dx, -c.dy);

    final handleCol = isGold ? const Color(0xFFF59E0B) : const Color(0xFF94A3B8);
    final cupColors = isGold
        ? const [Color(0xFFFEF08A), Color(0xFFFBBF24), Color(0xFFD97706)]
        : const [Color(0xFFF1F5F9), Color(0xFF94A3B8), Color(0xFF475569)];
    final rimCol = isGold ? const Color(0xFFFEF9C3) : const Color(0xFFE2E8F0);
    final baseCol = isGold ? const Color(0xFFB45309) : const Color(0xFF64748B);

    // Handles
    final handlePaint = Paint()
      ..color = handleCol
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCenter(center: Offset(c.dx - 22, c.dy - 10), width: 18, height: 22), pi * 0.55, pi * 0.95, false, handlePaint);
    canvas.drawArc(Rect.fromCenter(center: Offset(c.dx + 22, c.dy - 10), width: 18, height: 22), -pi * 0.5, pi * 0.95, false, handlePaint);

    // Cup Body
    final cupPath = Path()
      ..moveTo(c.dx - 21, c.dy - 26)
      ..lineTo(c.dx + 21, c.dy - 26)
      ..quadraticBezierTo(c.dx + 20, c.dy + 4, c.dx + 7, c.dy + 9)
      ..lineTo(c.dx + 7, c.dy + 16)
      ..lineTo(c.dx - 7, c.dy + 16)
      ..lineTo(c.dx - 7, c.dy + 9)
      ..quadraticBezierTo(c.dx - 20, c.dy + 4, c.dx - 21, c.dy - 26)
      ..close();

    canvas.drawPath(
      cupPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: cupColors,
        ).createShader(Rect.fromCenter(center: c, width: 44, height: 48)),
    );

    // Rim & Highlight
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(c.dx, c.dy - 26), width: 45, height: 6), const Radius.circular(3)),
      Paint()..color = rimCol,
    );
    canvas.drawLine(
      Offset(c.dx - 11, c.dy - 18),
      Offset(c.dx - 8, c.dy - 2),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    // Pedestal Base
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(c.dx, c.dy + 20), width: 28, height: 8), const Radius.circular(3)),
      Paint()..color = baseCol,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(c.dx, c.dy + 26), width: 34, height: 7), const Radius.circular(3)),
      Paint()..color = const Color(0xFF1F1635),
    );
    canvas.restore();
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _FinishTrophyHeaderPainter oldDelegate) => oldDelegate.isNewRecord != isNewRecord;
}

class _LaurelPainter extends CustomPainter {
  final Color color;
  final bool flip;
  const _LaurelPainter({required this.color, required this.flip});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (flip) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final paint = Paint()..color = color;
    final stemPaint = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final stem = Path()
      ..moveTo(size.width * 0.75, size.height * 0.88)
      ..quadraticBezierTo(size.width * 0.25, size.height * 0.52, size.width * 0.55, size.height * 0.14);
    canvas.drawPath(stem, stemPaint);

    const leafAngles = [-0.8, -0.5, -0.2, 0.15];
    for (int i = 0; i < 4; i++) {
      final t = i / 3.0;
      final lx = size.width * (0.62 - t * 0.18);
      final ly = size.height * (0.80 - t * 0.58);
      canvas.save();
      canvas.translate(lx, ly);
      canvas.rotate(leafAngles[i]);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 6.2, height: 3.1), paint);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LaurelPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.flip != flip;
}

class _FinishCardCheckeredPainter extends CustomPainter {
  final bool isNewRecord;
  const _FinishCardCheckeredPainter({required this.isNewRecord});

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 14.0;
    final cols = (size.width / cell).ceil();
    final rows = (size.height / cell).ceil();
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if ((r + c) % 2 != 0) continue;
        final nx = (c * cell) / size.width;
        // Strongest on far left and far right edges, fading completely in center
        final edgeDist = min(nx, 1.0 - nx);
        if (edgeDist > 0.26) continue;
        final fade = (1.0 - edgeDist / 0.26).clamp(0.0, 1.0);
        final alpha = 0.08 * fade * fade;
        canvas.drawRect(
          Rect.fromLTWH(c * cell, r * cell, cell, cell),
          Paint()..color = (isNewRecord ? const Color(0xFFC084FC) : const Color(0xFFFB7185)).withValues(alpha: alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FinishCardCheckeredPainter oldDelegate) => oldDelegate.isNewRecord != isNewRecord;
}

class _FinishBorderPainter extends CustomPainter {
  final double radius;
  final bool isNewRecord;
  const _FinishBorderPainter({required this.radius, required this.isNewRecord});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.8), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isNewRecord
            ? const [Color(0xFFF3E8FF), Color(0xFFFBBF24), Color(0xFFA855F7), Color(0xFFC084FC)]
            : const [Color(0xFFFECDD3), Color(0xFFEF4444), Color(0xFF9F1239), Color(0xFFFB7185)],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);

    // Subtle corner highlights
    final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.75);
    canvas.drawCircle(Offset(radius * 0.55, radius * 0.55), 1.6, dotPaint);
    canvas.drawCircle(Offset(size.width - radius * 0.55, radius * 0.55), 1.6, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _FinishBorderPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.isNewRecord != isNewRecord;
}

class _NeonStopwatchPainter extends CustomPainter {
  final Color color;
  const _NeonStopwatchPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.56;
    final cy = size.height * 0.56;
    final r = size.width * 0.34;

    // Outer glow
    canvas.drawCircle(
      Offset(cx, cy),
      r + 4,
      Paint()..color = color.withValues(alpha: 0.24),
    );

    // Speed lines to the left
    final speedPaint = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx - r - 9, cy - 5), Offset(cx - r - 3, cy - 5), speedPaint);
    canvas.drawLine(Offset(cx - r - 12, cy + 1), Offset(cx - r - 3, cy + 1), speedPaint);
    canvas.drawLine(Offset(cx - r - 7, cy + 7), Offset(cx - r - 3, cy + 7), speedPaint);

    // Top crown button
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy - r - 4), width: 9, height: 4), const Radius.circular(2)),
      Paint()..color = const Color(0xFFE9D5FF),
    );

    // Ring
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()
        ..color = const Color(0xFF1A0E33)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // Hands
    final handPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx, cy), Offset(cx, cy - r * 0.56), handPaint);
    canvas.drawLine(Offset(cx, cy), Offset(cx + r * 0.44, cy + r * 0.2), handPaint);
    canvas.drawCircle(Offset(cx, cy), 2.4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _NeonStopwatchPainter oldDelegate) => oldDelegate.color != color;
}

class _HudBtnBorderPainter extends CustomPainter {
  final double radius;
  final Color accent;
  const _HudBtnBorderPainter({required this.radius, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.75), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.72),
          accent.withValues(alpha: 0.90),
          const Color(0x444C1D95),
          accent.withValues(alpha: 0.55),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _HudBtnBorderPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.accent != accent;
}
