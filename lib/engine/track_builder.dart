import 'dart:math';
import 'package:flutter/material.dart';
import '../models/game_data.dart';

class TrackPoint {
  final double x;
  final double y;
  double tx = 1;
  double ty = 0;
  double nx = 0;
  double ny = 1;
  double dist = 0;

  TrackPoint(this.x, this.y);
}

class TrackProp {
  final double x;
  final double y;
  final double w;
  final double h;
  final String kind; // block | tree
  final int shade;
  final int litSeed;

  TrackProp({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.kind,
    required this.shade,
    required this.litSeed,
  });
}

class BuiltTrack {
  final TrackConfig config;
  final List<TrackPoint> pts;
  final double totalLen;
  final List<TrackProp> props;
  final int goldMs;
  final int silverMs;
  final int bronzeMs;
  final Rect bounds;

  BuiltTrack({
    required this.config,
    required this.pts,
    required this.totalLen,
    required this.props,
    required this.goldMs,
    required this.silverMs,
    required this.bronzeMs,
    required this.bounds,
  });
}

TrackPoint _catmullRom(TrackPoint p0, TrackPoint p1, TrackPoint p2, TrackPoint p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  return TrackPoint(
    0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3),
    0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3),
  );
}

BuiltTrack buildTrack(TrackConfig cfg) {
  final rng = mulberry32(cfg.seed);
  const numCtrl = 14;
  const baseR = 920.0;
  final ctrl = <TrackPoint>[];
  for (int i = 0; i < numCtrl; i++) {
    final ang = (i / numCtrl) * pi * 2;
    final wobble = 1 + (rng() - 0.5) * 2 * cfg.complexity + sin(ang * 3 + rng() * 2) * (cfg.complexity * 0.45);
    final r = baseR * wobble.clamp(0.55, 1.42);
    ctrl.add(TrackPoint(cos(ang) * r * 1.22, sin(ang) * r * 0.88));
  }

  const samplesPerSeg = 26;
  final pts = <TrackPoint>[];
  for (int i = 0; i < numCtrl; i++) {
    final p0 = ctrl[(i - 1 + numCtrl) % numCtrl];
    final p1 = ctrl[i];
    final p2 = ctrl[(i + 1) % numCtrl];
    final p3 = ctrl[(i + 2) % numCtrl];
    for (int s = 0; s < samplesPerSeg; s++) {
      pts.add(_catmullRom(p0, p1, p2, p3, s / samplesPerSeg));
    }
  }

  final n = pts.length;
  for (int i = 0; i < n; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % n];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len = sqrt(dx * dx + dy * dy);
    final safeLen = len == 0 ? 1.0 : len;
    a.tx = dx / safeLen;
    a.ty = dy / safeLen;
    a.nx = -a.ty;
    a.ny = a.tx;
  }

  // Rotate track points so pts[0] (Start/Finish line) always sits on the straightest segment
  int bestStart = 0;
  double minCurvature = double.infinity;
  const halfWin = 10;
  for (int i = 0; i < n; i++) {
    double curv = 0;
    for (int k = -halfWin; k < halfWin; k++) {
      final p1 = pts[(i + k + n) % n];
      final p2 = pts[(i + k + 1 + n) % n];
      final dot = (p1.tx * p2.tx + p1.ty * p2.ty).clamp(-1.0, 1.0);
      curv += 1.0 - dot;
    }
    if (curv < minCurvature) {
      minCurvature = curv;
      bestStart = i;
    }
  }
  if (bestStart != 0) {
    final rotated = <TrackPoint>[
      ...pts.sublist(bestStart),
      ...pts.sublist(0, bestStart),
    ];
    pts
      ..clear()
      ..addAll(rotated);
  }

  double totalLen = 0;
  for (int i = 0; i < n; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % n];
    final len = sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2));
    a.dist = totalLen;
    totalLen += len == 0 ? 1.0 : len;
  }

  final props = <TrackProp>[];
  for (int i = 0; i < 120; i++) {
    final idx = (rng() * n).floor() % n;
    final p = pts[idx];
    final side = rng() > 0.5 ? 1.0 : -1.0;
    final offset = cfg.roadWidth * (0.90 + rng() * 2.1);
    final px = p.x + p.nx * side * offset + (rng() - 0.5) * 60;
    final py = p.y + p.ny * side * offset + (rng() - 0.5) * 60;

    final w = 28 + rng() * 44;
    final h = 28 + rng() * 44;
    final propRadius = sqrt(w * w + h * h) * 0.5;
    final requiredClearanceSq = pow(cfg.roadWidth * 0.5 + 28.0 + propRadius, 2);

    double minDistSq = double.infinity;
    for (int j = 0; j < n; j += 2) {
      final dx = px - pts[j].x;
      final dy = py - pts[j].y;
      final d2 = dx * dx + dy * dy;
      if (d2 < minDistSq) minDistSq = d2;
    }
    if (minDistSq > requiredClearanceSq) {
      props.add(TrackProp(
        x: px,
        y: py,
        w: w,
        h: h,
        kind: rng() > 0.36 ? 'block' : 'tree',
        shade: (rng() * 3).floor(),
        litSeed: (rng() * 100).floor(),
      ));
    }
  }

  final avgSpeed = cfg.env == 'dirt' ? 430.0 : (cfg.env == 'track' ? 500.0 : 470.0);
  final goldMs = ((totalLen / avgSpeed) * 1000 * 1.04).round();
  final silverMs = (goldMs * 1.15).round();
  final bronzeMs = (goldMs * 1.30).round();

  double minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
  for (final p in pts) {
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }

  return BuiltTrack(
    config: cfg,
    pts: pts,
    totalLen: totalLen,
    props: props,
    goldMs: goldMs,
    silverMs: silverMs,
    bronzeMs: bronzeMs,
    bounds: Rect.fromLTRB(minX, minY, maxX, maxY),
  );
}

({int idx, double dist, TrackPoint pt}) findNearestTrackPoint(BuiltTrack track, double x, double y, int hintIdx) {
  final pts = track.pts;
  final n = pts.length;
  int bestIdx = hintIdx % n;
  double bestDistSq = double.infinity;
  for (int offset = -30; offset <= 30; offset++) {
    final idx = (hintIdx + offset + n) % n;
    final dx = x - pts[idx].x;
    final dy = y - pts[idx].y;
    final d2 = dx * dx + dy * dy;
    if (d2 < bestDistSq) {
      bestDistSq = d2;
      bestIdx = idx;
    }
  }
  if (bestDistSq > pow(track.config.roadWidth * 2.5, 2)) {
    for (int idx = 0; idx < n; idx++) {
      final dx = x - pts[idx].x;
      final dy = y - pts[idx].y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDistSq) {
        bestDistSq = d2;
        bestIdx = idx;
      }
    }
  }
  return (idx: bestIdx, dist: sqrt(bestDistSq), pt: pts[bestIdx]);
}
