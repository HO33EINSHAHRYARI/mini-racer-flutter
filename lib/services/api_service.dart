import 'dart:convert';
import 'package:http/http.dart' as http;

class LeaderboardEntry {
  final String player;
  final int timeMs;
  final String car;

  LeaderboardEntry({
    required this.player,
    required this.timeMs,
    required this.car,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
        player: (j['player'] ?? 'راننده').toString(),
        timeMs: (j['time_ms'] as num?)?.toInt() ?? 0,
        car: (j['car'] ?? 'crimson').toString(),
      );
}

class GhostData {
  final String player;
  final int? timeMs;
  final String car;
  final List<List<double>> frames;

  GhostData({
    required this.player,
    this.timeMs,
    required this.car,
    required this.frames,
  });

  factory GhostData.fromJson(Map<String, dynamic> j) {
    final rawFrames = (j['frames'] as List?) ?? [];
    final parsed = rawFrames
        .whereType<List>()
        .where((f) => f.length >= 4)
        .map((f) => [
              (f[0] as num).toDouble(),
              (f[1] as num).toDouble(),
              (f[2] as num).toDouble(),
              (f[3] as num).toDouble(),
            ])
        .toList();
    return GhostData(
      player: (j['player'] ?? 'نفر اول').toString(),
      timeMs: (j['time_ms'] as num?)?.toInt(),
      car: (j['car'] ?? 'crimson').toString(),
      frames: parsed,
    );
  }
}

class LeaderboardResponse {
  final bool ok;
  final List<LeaderboardEntry> entries;
  final GhostData? topGhost;

  LeaderboardResponse({this.ok = false, required this.entries, this.topGhost});
}

class ApiService {
  static const String _base = 'https://arefazad.ir/mini-racer/api.php';

  static Future<LeaderboardResponse> getLeaderboard(String trackId) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final uri = Uri.parse('$_base?action=get_leaderboard&track=${Uri.encodeComponent(trackId)}&_=$ts');
        final res = await http.get(uri).timeout(const Duration(seconds: 9));
        if (res.statusCode != 200) continue;
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        if (json['ok'] != true) continue;
        final list = ((json['entries'] as List?) ?? [])
            .whereType<Map<String, dynamic>>()
            .map(LeaderboardEntry.fromJson)
            .toList();
        final tg = json['top_ghost'] is Map<String, dynamic>
            ? GhostData.fromJson(json['top_ghost'] as Map<String, dynamic>)
            : null;
        return LeaderboardResponse(ok: true, entries: list, topGhost: tg);
      } catch (_) {
        if (attempt == 0) {
          await Future.delayed(const Duration(milliseconds: 500));
        }
      }
    }
    return LeaderboardResponse(ok: false, entries: []);
  }

  static Future<({bool ok, int? rank, int? total})> submitScore({
    required String trackId,
    required String player,
    required int timeMs,
    required String car,
    required List<List<double>> ghost,
  }) async {
    try {
      final uri = Uri.parse('$_base?action=submit_score');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'track': trackId,
              'player': player,
              'time_ms': timeMs,
              'car': car,
              'ghost': ghost,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return (ok: false, rank: null, total: null);
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        return (
          ok: true,
          rank: (json['rank'] as num?)?.toInt(),
          total: (json['total'] as num?)?.toInt(),
        );
      }
      return (ok: false, rank: null, total: null);
    } catch (_) {
      return (ok: false, rank: null, total: null);
    }
  }
}
