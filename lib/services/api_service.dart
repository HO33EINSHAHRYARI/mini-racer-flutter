import 'dart:convert';
import 'package:http/http.dart' as http;

class LeaderboardEntry {
  final String player;
  final int timeMs;
  final String car;
  final String? avatarId;
  final String? avatarPhoto;

  LeaderboardEntry({
    required this.player,
    required this.timeMs,
    required this.car,
    this.avatarId,
    this.avatarPhoto,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
        player: (j['player'] ?? 'راننده').toString(),
        timeMs: (j['time_ms'] as num?)?.toInt() ?? 0,
        car: (j['car'] ?? 'crimson').toString(),
        avatarId: j['avatar_id']?.toString(),
        avatarPhoto: j['avatar_photo']?.toString(),
      );
}

class GhostData {
  final String player;
  final int? timeMs;
  final String car;
  final String? avatarId;
  final List<List<double>> frames;

  GhostData({
    required this.player,
    this.timeMs,
    required this.car,
    this.avatarId,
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
      avatarId: j['avatar_id']?.toString(),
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

class TrackTopSummary {
  final LeaderboardEntry top;
  final int? myRank;
  final int? myTimeMs;

  TrackTopSummary({required this.top, this.myRank, this.myTimeMs});
}

class AuthUser {
  final String token;
  final String email;
  final String username;
  final String avatarId;
  final String? avatarPhoto;
  final String selectedCar;
  final String selectedTrail;
  final Map<String, int> medals;
  final Map<String, int> bestTimes;

  AuthUser({
    required this.token,
    required this.email,
    required this.username,
    required this.avatarId,
    this.avatarPhoto,
    required this.selectedCar,
    required this.selectedTrail,
    required this.medals,
    required this.bestTimes,
  });

  factory AuthUser.fromJson(Map<String, dynamic> j) {
    final rawMedals = j['medals'] is Map ? (j['medals'] as Map) : const {};
    final rawTimes = j['best_times'] is Map ? (j['best_times'] as Map) : const {};
    return AuthUser(
      token: (j['token'] ?? '').toString(),
      email: (j['email'] ?? '').toString(),
      username: (j['username'] ?? 'راننده').toString(),
      avatarId: (j['avatar_id'] ?? 'helmet').toString(),
      avatarPhoto: j['avatar_photo']?.toString(),
      selectedCar: (j['selected_car'] ?? 'crimson').toString(),
      selectedTrail: (j['selected_trail'] ?? 'smoke').toString(),
      medals: {
        for (final e in rawMedals.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      bestTimes: {
        for (final e in rawTimes.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
    );
  }
}

class AuthResult {
  final bool ok;
  final String message;
  final AuthUser? user;

  AuthResult({required this.ok, required this.message, this.user});
}

class ApiService {
  static const String _base = 'https://arefazad.ir/mini-racer/api.php';
  static final Map<String, ({LeaderboardResponse res, DateTime at})> _lbCache = {};
  static final Map<String, Future<LeaderboardResponse>> _inflightLb = {};
  static Future<Map<String, TrackTopSummary>?>? _inflightTops;
  static ({Map<String, TrackTopSummary> data, DateTime at})? _topsCache;

  static Future<AuthResult> register({
    required String email,
    required String password,
    required String username,
    required String avatarId,
    required String selectedCar,
    required String selectedTrail,
    List<String>? aliases,
  }) async {
    return _postAuth('register', {
      'email': email.trim(),
      'password': password,
      'username': username.trim(),
      'avatar_id': avatarId,
      'selected_car': selectedCar,
      'selected_trail': selectedTrail,
      if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
    });
  }

  static Future<AuthResult> login({
    required String email,
    required String password,
    List<String>? aliases,
  }) async {
    return _postAuth('login', {
      'email': email.trim(),
      'password': password,
      if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
    });
  }

  static Future<AuthResult> forgotPassword({required String email}) async {
    return _postAuth('forgot_password', {'email': email.trim()});
  }

  static Future<AuthResult> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    return _postAuth('reset_password', {
      'email': email.trim(),
      'code': code.trim(),
      'new_password': newPassword,
    });
  }

  static Future<AuthResult> syncProfile({
    required String token,
    required String username,
    required String avatarId,
    String? avatarPhoto,
    required String selectedCar,
    required String selectedTrail,
    required Map<String, int> medals,
    List<String>? aliases,
  }) async {
    return _postAuth('update_profile', {
      'token': token,
      'username': username,
      'avatar_id': avatarId,
      'avatar_photo': avatarPhoto,
      'selected_car': selectedCar,
      'selected_trail': selectedTrail,
      'medals': medals,
      if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
    });
  }

  static Future<AuthResult> _postAuth(String action, Map<String, dynamic> payload) async {
    try {
      final uri = Uri.parse('$_base?action=$action');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));
      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) {
        return AuthResult(ok: false, message: 'پاسخ نامعتبر از سرور (${res.statusCode})');
      }
      final ok = decoded['ok'] == true;
      final msg = (decoded['message'] ?? (ok ? 'انجام شد' : 'خطا در ارتباط با سرور')).toString();
      final user = decoded['user'] is Map<String, dynamic>
          ? AuthUser.fromJson(decoded['user'] as Map<String, dynamic>)
          : null;
      return AuthResult(ok: ok, message: msg, user: user);
    } on FormatException {
      return AuthResult(ok: false, message: 'پاسخ سرور قابل خواندن نیست.');
    } catch (_) {
      return AuthResult(ok: false, message: 'اتصال به سرور برقرار نشد. اینترنت خود را بررسی کنید.');
    }
  }

  static Future<Map<String, TrackTopSummary>?> getTrackTops(
    List<String> trackIds, {
    List<String> myNames = const [],
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _topsCache != null &&
        DateTime.now().difference(_topsCache!.at) < const Duration(seconds: 20)) {
      return _topsCache!.data;
    }
    if (_inflightTops != null) return _inflightTops!;

    final future = () async {
      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final tracks = trackIds.map(Uri.encodeComponent).join(',');
        final me = myNames.where((s) => s.trim().isNotEmpty).map(Uri.encodeComponent).join(',');
        final uri = Uri.parse('$_base?action=get_track_tops&tracks=$tracks&me=$me&_=$ts');
        final res = await http.get(uri).timeout(const Duration(seconds: 9));
        if (res.statusCode != 200) return null;
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        if (json['ok'] != true || json['tops'] is! Map) return null;
        final rawTops = json['tops'] as Map<String, dynamic>;
        final out = <String, TrackTopSummary>{};
        for (final e in rawTops.entries) {
          if (e.value is! Map<String, dynamic>) continue;
          final v = e.value as Map<String, dynamic>;
          if (v['top'] is! Map<String, dynamic>) continue;
          out[e.key] = TrackTopSummary(
            top: LeaderboardEntry.fromJson(v['top'] as Map<String, dynamic>),
            myRank: (v['my_rank'] as num?)?.toInt(),
            myTimeMs: (v['my_time_ms'] as num?)?.toInt(),
          );
        }
        _topsCache = (data: out, at: DateTime.now());
        return out;
      } catch (_) {
        return null;
      } finally {
        _inflightTops = null;
      }
    }();
    _inflightTops = future;
    return future;
  }

  static Future<LeaderboardResponse> getLeaderboard(String trackId, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _lbCache[trackId];
      if (cached != null && DateTime.now().difference(cached.at) < const Duration(seconds: 15)) {
        return cached.res;
      }
    }
    final inflight = _inflightLb[trackId];
    if (inflight != null) return inflight;

    final future = () async {
      try {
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
            final out = LeaderboardResponse(ok: true, entries: list, topGhost: tg);
            _lbCache[trackId] = (res: out, at: DateTime.now());
            return out;
          } catch (_) {
            if (attempt == 0) {
              await Future.delayed(const Duration(milliseconds: 500));
            }
          }
        }
        return LeaderboardResponse(ok: false, entries: []);
      } finally {
        _inflightLb.remove(trackId);
      }
    }();
    _inflightLb[trackId] = future;
    return future;
  }

  static Future<({bool ok, int? rank, int? total})> submitScore({
    required String trackId,
    required String player,
    required int timeMs,
    required String car,
    required List<List<double>> ghost,
    String? avatarId,
    String? token,
    List<String>? aliases,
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
              if (avatarId != null) 'avatar_id': avatarId,
              if (token != null && token.isNotEmpty) 'token': token,
              if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
              'ghost': ghost,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return (ok: false, rank: null, total: null);
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        _lbCache.remove(trackId);
        _topsCache = null;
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
