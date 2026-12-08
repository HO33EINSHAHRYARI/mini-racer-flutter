import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class LeaderboardEntry {
  final String player;
  final int timeMs;
  final String car;
  final String? avatarId;
  final String? avatarPhoto;
  final bool isPremium;

  LeaderboardEntry({
    required this.player,
    required this.timeMs,
    required this.car,
    this.avatarId,
    this.avatarPhoto,
    this.isPremium = false,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
        player: (j['player'] ?? 'راننده').toString(),
        timeMs: (j['time_ms'] as num?)?.toInt() ?? 0,
        car: (j['car'] ?? 'f1_crimson').toString(),
        avatarId: j['avatar_id']?.toString(),
        avatarPhoto: j['avatar_photo']?.toString(),
        isPremium: (j['is_premium'] == true) || (j['is_premium'] == 1) || (j['is_premium']?.toString() == '1'),
      );
}

class GhostData {
  final String player;
  final int? timeMs;
  final String car;
  final String? avatarId;
  final String? avatarPhoto;
  final List<List<double>> frames;

  GhostData({
    required this.player,
    this.timeMs,
    required this.car,
    this.avatarId,
    this.avatarPhoto,
    required this.frames,
  });

  factory GhostData.fromJson(Map<String, dynamic> j) {
    final rawFrames = (j['frames'] as List?) ?? [];
    final parsed = rawFrames
        .whereType<List>()
        .where((f) => f.length >= 4 && f[0] is num && f[1] is num && f[2] is num && f[3] is num)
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
      avatarPhoto: j['avatar_photo']?.toString(),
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
  final bool isPremium;
  final bool isAdmin;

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
    this.isPremium = false,
    this.isAdmin = false,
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
      selectedCar: (j['selected_car'] ?? 'f1_crimson').toString(),
      selectedTrail: (j['selected_trail'] ?? 'smoke').toString(),
      medals: {
        for (final e in rawMedals.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      bestTimes: {
        for (final e in rawTimes.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      isPremium: (j['is_premium'] == true) || (j['is_premium'] == 1) || (j['is_premium']?.toString() == '1'),
      isAdmin: (j['is_admin'] == true) || (j['is_admin'] == 1) || (j['is_admin']?.toString() == '1'),
    );
  }
}

class AuthResult {
  final bool ok;
  final String message;
  final AuthUser? user;

  AuthResult({required this.ok, required this.message, this.user});
}

class HangoutItem {
  final int id;
  final String player;
  final String kind; // 'chat' or 'record'
  final int msgCode;
  final String? message;
  final String? replyTo;
  final int? replyToId;
  final String? replySnippet;
  final String? meta;
  final int ts;
  final String driverTier;
  final String avatarId;
  final bool isEdited;
  final bool isPremium;

  HangoutItem({
    required this.id,
    required this.player,
    required this.kind,
    required this.msgCode,
    this.message,
    this.replyTo,
    this.replyToId,
    this.replySnippet,
    required this.meta,
    required this.ts,
    required this.driverTier,
    required this.avatarId,
    this.isEdited = false,
    this.isPremium = false,
  });

  factory HangoutItem.fromJson(Map<String, dynamic> j) => HangoutItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        player: (j['player'] ?? 'راننده').toString(),
        kind: (j['kind'] ?? 'chat').toString(),
        msgCode: (j['msg_code'] as num?)?.toInt() ?? 0,
        message: j['message']?.toString(),
        replyTo: j['reply_to']?.toString(),
        replyToId: (j['reply_to_id'] as num?)?.toInt(),
        replySnippet: j['reply_snippet']?.toString(),
        meta: j['meta']?.toString(),
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        driverTier: (j['driver_tier'] ?? 'راننده پیست').toString(),
        avatarId: (j['avatar_id'] ?? 'helmet').toString(),
        isEdited: (j['is_edited'] == true) || (j['is_edited'] == 1) || (j['is_edited']?.toString() == '1'),
        isPremium: (j['is_premium'] == true) || (j['is_premium'] == 1) || (j['is_premium']?.toString() == '1'),
      );
}

class AppPushNotice {
  final int id;
  final String title;
  final String body;
  final int ts;

  const AppPushNotice({
    required this.id,
    required this.title,
    required this.body,
    this.ts = 0,
  });

  factory AppPushNotice.fromJson(Map<String, dynamic> j) => AppPushNotice(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: (j['title'] ?? '').toString().trim(),
        body: (j['body'] ?? '').toString().trim(),
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

class AppRemoteConfig {
  final int minVersionCode;
  final int latestVersionCode;
  final String latestVersionName;
  final String updateUrl;
  final String updateMessage;
  final String telegramChannel;
  final String telegramGroup;
  final String supportTelegram;
  final AppPushNotice? pushNotice;

  const AppRemoteConfig({
    this.minVersionCode = 1,
    this.latestVersionCode = 1,
    this.latestVersionName = '1.0.0',
    this.updateUrl = 'https://arefazad.ir/mini-racer/',
    this.updateMessage = 'نسخه جدید Apex Rush منتشر شد!',
    this.telegramChannel = '',
    this.telegramGroup = '',
    this.supportTelegram = 'https://t.me/Ho33einXD',
    this.pushNotice,
  });

  factory AppRemoteConfig.fromJson(Map<String, dynamic> j) => AppRemoteConfig(
        minVersionCode: (j['min_version_code'] as num?)?.toInt() ?? 1,
        latestVersionCode: (j['latest_version_code'] as num?)?.toInt() ?? 1,
        latestVersionName: (j['latest_version_name'] ?? '1.0.0').toString(),
        updateUrl: (j['update_url'] ?? 'https://arefazad.ir/mini-racer/').toString(),
        updateMessage: (j['update_message'] ?? 'نسخه جدید Apex Rush منتشر شد!').toString(),
        telegramChannel: (j['telegram_channel'] ?? '').toString(),
        telegramGroup: (j['telegram_group'] ?? '').toString(),
        supportTelegram: (j['support_telegram'] ?? 'https://t.me/Ho33einXD').toString(),
        pushNotice: j['push_notice'] is Map<String, dynamic>
            ? AppPushNotice.fromJson(j['push_notice'] as Map<String, dynamic>)
            : null,
      );
}

class AppAnnouncement {
  final int id;
  final String title;
  final String body;
  final String badge;
  final bool isPinned;
  final int ts;

  const AppAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    required this.badge,
    required this.isPinned,
    required this.ts,
  });

  factory AppAnnouncement.fromJson(Map<String, dynamic> j) => AppAnnouncement(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: (j['title'] ?? '').toString(),
        body: (j['body'] ?? '').toString(),
        badge: (j['badge'] ?? 'خبر').toString(),
        isPinned: (j['is_pinned'] == true) || (j['is_pinned'] == 1) || (j['is_pinned']?.toString() == '1'),
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

typedef BootstrapBundle = ({
  AppRemoteConfig config,
  List<AppAnnouncement> announcements,
  Map<String, TrackTopSummary> tops,
  bool? isPremium,
});

class ApiService {
  static const String _base = 'https://arefazad.ir/mini-racer/api.php';
  static final Map<String, ({LeaderboardResponse res, DateTime at})> _lbCache = {};
  static final Map<String, Future<LeaderboardResponse>> _inflightLb = {};
  static final Map<String, ({({bool ok, String? driverTier, int totalMedals, int tracksCount, int firsts, int seconds, int thirds, String? avatarPhoto}) res, DateTime at})> _profileCache = {};
  static final Map<String, Future<({bool ok, String? driverTier, int totalMedals, int tracksCount, int firsts, int seconds, int thirds, String? avatarPhoto})>> _inflightProfile = {};
  static ({Future<Map<String, TrackTopSummary>?> future, String myNamesKey})? _inflightTops;
  static ({Map<String, TrackTopSummary> data, DateTime at, String myNamesKey})? _topsCache;
  static const MethodChannel _deviceChannel = MethodChannel('ir.arefazad.mini_racer/links');
  static String? _cachedDeviceHash;

  static Future<String> getDeviceHash() async {
    if (_cachedDeviceHash != null) return _cachedDeviceHash!;
    if (kIsWeb) {
      _cachedDeviceHash = '';
      return '';
    }
    try {
      final h = await _deviceChannel.invokeMethod<String>('getDeviceHash');
      _cachedDeviceHash = (h ?? '').trim();
    } catch (_) {
      _cachedDeviceHash = '';
    }
    return _cachedDeviceHash!;
  }

  static Future<AuthResult> register({
    required String email,
    required String password,
    required String username,
    required String avatarId,
    required String selectedCar,
    required String selectedTrail,
    List<String>? aliases,
  }) async {
    final deviceHash = await getDeviceHash();
    return _postAuth('register', {
      'email': email.trim(),
      'password': password,
      'username': username.trim(),
      'avatar_id': avatarId,
      'selected_car': selectedCar,
      'selected_trail': selectedTrail,
      if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
      if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
    });
  }

  static Future<AuthResult> login({
    required String email,
    required String password,
    List<String>? aliases,
  }) async {
    final deviceHash = await getDeviceHash();
    return _postAuth('login', {
      'email': email.trim(),
      'password': password,
      if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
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

  static Map<String, TrackTopSummary> _parseTrackTops(Map<String, dynamic> rawTops) {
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
    return out;
  }

  static ({AppRemoteConfig config, List<AppAnnouncement> announcements}) _parseAppConfigBundle(
    Map<String, dynamic> json,
  ) {
    final cfgRaw = json['config'];
    final cfgMap = cfgRaw is Map<String, dynamic> ? Map<String, dynamic>.from(cfgRaw) : <String, dynamic>{};
    if (cfgMap['push_notice'] == null && json['push_notice'] is Map<String, dynamic>) {
      cfgMap['push_notice'] = json['push_notice'];
    }
    final cfg = AppRemoteConfig.fromJson(cfgMap);
    final list = ((json['announcements'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AppAnnouncement.fromJson)
        .toList();
    return (config: cfg, announcements: list);
  }

  static Future<Map<String, TrackTopSummary>?> getTrackTops(
    List<String> trackIds, {
    List<String> myNames = const [],
    bool forceRefresh = false,
  }) async {
    final myNamesKey = myNames.map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).join(',');
    if (!forceRefresh &&
        _topsCache != null &&
        _topsCache!.myNamesKey == myNamesKey &&
        DateTime.now().difference(_topsCache!.at) < const Duration(seconds: 20)) {
      return _topsCache!.data;
    }
    if (!forceRefresh && _inflightTops != null && _inflightTops!.myNamesKey == myNamesKey) {
      return _inflightTops!.future;
    }

    late final Future<Map<String, TrackTopSummary>?> future;
    future = () async {
      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final tracks = trackIds.map(Uri.encodeComponent).join(',');
        final me = myNames.where((s) => s.trim().isNotEmpty).map(Uri.encodeComponent).join(',');
        final uri = Uri.parse('$_base?action=get_track_tops&tracks=$tracks&me=$me&avatar_mode=url&_=$ts');
        final res = await http.get(uri).timeout(const Duration(seconds: 9));
        if (res.statusCode != 200) return null;
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        if (json['ok'] != true || json['tops'] is! Map) return null;
        final out = _parseTrackTops(json['tops'] as Map<String, dynamic>);
        _topsCache = (data: out, at: DateTime.now(), myNamesKey: myNamesKey);
        return out;
      } catch (_) {
        return null;
      } finally {
        if (_inflightTops?.future == future) {
          _inflightTops = null;
        }
      }
    }();
    _inflightTops = (future: future, myNamesKey: myNamesKey);
    return future;
  }

  static Future<({bool ok, String? driverTier, int totalMedals, int tracksCount, int firsts, int seconds, int thirds, String? avatarPhoto})> getPlayerProfile(
    String player, {
    bool forceRefresh = false,
  }) async {
    final key = player.trim().toLowerCase();
    if (!forceRefresh) {
      final cached = _profileCache[key];
      if (cached != null && DateTime.now().difference(cached.at) < const Duration(seconds: 60)) {
        return cached.res;
      }
    }
    final inflight = _inflightProfile[key];
    if (inflight != null) return inflight;

    final future = () async {
      try {
        final uri = Uri.parse('$_base?action=get_player_profile&player=${Uri.encodeComponent(player)}');
        final res = await http.get(uri).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final json = jsonDecode(res.body) as Map<String, dynamic>;
          final p = json['profile'];
          if (json['ok'] == true && p is Map<String, dynamic>) {
            final out = (
              ok: true,
              driverTier: p['driver_tier']?.toString(),
              totalMedals: (p['total_medals'] as num?)?.toInt() ?? 0,
              tracksCount: (p['tracks_count'] as num?)?.toInt() ?? 0,
              firsts: (p['firsts'] as num?)?.toInt() ?? 0,
              seconds: (p['seconds'] as num?)?.toInt() ?? 0,
              thirds: (p['thirds'] as num?)?.toInt() ?? 0,
              avatarPhoto: p['avatar_photo']?.toString(),
            );
            _profileCache[key] = (res: out, at: DateTime.now());
            return out;
          }
        }
      } catch (_) {}
      return (ok: false, driverTier: null, totalMedals: 0, tracksCount: 0, firsts: 0, seconds: 0, thirds: 0, avatarPhoto: null);
    }();
    _inflightProfile[key] = future;
    try {
      return await future;
    } finally {
      _inflightProfile.remove(key);
    }
  }

  static int? estimateRunRank(String trackId, int timeMs) {
    final cached = _lbCache[trackId];
    if (cached == null || !cached.res.ok || cached.res.entries.isEmpty) return null;
    final faster = cached.res.entries.where((e) => e.timeMs < timeMs).length;
    return faster + 1;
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
            final uri = Uri.parse('$_base?action=get_leaderboard&track=${Uri.encodeComponent(trackId)}&avatar_mode=url&_=$ts');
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

  static Future<({bool ok, int? rank, int? roundRank, int? total, String? error})> submitScore({
    required String trackId,
    required String player,
    required int timeMs,
    required String car,
    required List<List<double>> ghost,
    String? avatarId,
    String? token,
    List<String>? aliases,
    bool queueOnFailure = true,
  }) async {
    final deviceHash = await getDeviceHash();
    final payload = <String, dynamic>{
      'track': trackId,
      'player': player,
      'time_ms': timeMs,
      'car': car,
      'avatar_id': ?avatarId,
      if (token != null && token.isNotEmpty) 'token': token,
      if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
      if (aliases != null && aliases.isNotEmpty) 'aliases': aliases,
      'ghost': ghost,
    };
    // Write-ahead queue: persist locally before network call so even an instant app-kill never loses the record
    if (queueOnFailure) {
      await _queueOfflineScore(payload);
    }
    try {
      final uri = Uri.parse('$_base?action=submit_score');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        if (kDebugMode) debugPrint('submitScore HTTP ${res.statusCode}: ${res.body}');
        final isBan = res.statusCode == 403 &&
            (res.body.contains('device_banned') || res.body.contains('account_banned'));
        final transient = !isBan &&
            (res.statusCode >= 500 ||
                res.statusCode == 401 ||
                res.statusCode == 403 ||
                res.statusCode == 408 ||
                res.statusCode == 429);
        if (!transient && queueOnFailure) {
          await _removeOfflineScore(trackId, timeMs);
        }
        return (
          ok: false,
          rank: null,
          roundRank: null,
          total: null,
          error: isBan ? 'banned' : (res.statusCode == 401 ? 'unauthorized' : 'HTTP ${res.statusCode}'),
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        if (queueOnFailure) {
          await _removeOfflineScore(trackId, timeMs);
        }
        _lbCache.remove(trackId);
        _topsCache = null;
        _topsCache = null;
        return (
          ok: true,
          rank: (json['rank'] as num?)?.toInt(),
          roundRank: (json['round_rank'] as num?)?.toInt(),
          total: (json['total'] as num?)?.toInt(),
          error: null,
        );
      }
      if (kDebugMode) debugPrint('submitScore ok=false: ${res.body}');
      if (queueOnFailure) {
        await _removeOfflineScore(trackId, timeMs);
      }
      return (ok: false, rank: null, roundRank: null, total: null, error: json['error']?.toString() ?? 'server_rejected');
    } catch (e) {
      if (kDebugMode) debugPrint('submitScore exception: $e');
      return (ok: false, rank: null, roundRank: null, total: null, error: null);
    }
  }

  static Future<void> _removeOfflineScore(String trackId, int timeMs) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('mr_pending_scores');
      if (raw == null || raw.isEmpty) return;
      final Map<String, dynamic> pending = jsonDecode(raw) as Map<String, dynamic>;
      final existing = pending[trackId];
      if (existing is Map && ((existing['time_ms'] as num?)?.toInt() ?? 0) == timeMs) {
        pending.remove(trackId);
        await prefs.setString('mr_pending_scores', jsonEncode(pending));
      }
    } catch (_) {}
  }

  static Future<void> _queueOfflineScore(Map<String, dynamic> payload) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('mr_pending_scores');
      final Map<String, dynamic> pending =
          raw != null && raw.isNotEmpty ? (jsonDecode(raw) as Map<String, dynamic>) : {};
      final trackId = (payload['track'] ?? '').toString();
      if (trackId.isEmpty) return;
      final existing = pending[trackId];
      final newMs = (payload['time_ms'] as num?)?.toInt() ?? 0;
      if (existing is Map && ((existing['time_ms'] as num?)?.toInt() ?? 99999999) <= newMs) {
        return; // Keep the faster offline record for this track
      }
      pending[trackId] = payload;
      await prefs.setString('mr_pending_scores', jsonEncode(pending));
    } catch (_) {}
  }

  static void clearUserCaches() {
    _lbCache.clear();
    _inflightLb.clear();
    _profileCache.clear();
    _inflightProfile.clear();
    _topsCache = null;
    _inflightTops = null;
    _hangoutAvatarsCache.clear();
  }

  static bool _syncingPendingScores = false;

  static Future<bool> syncPendingScores({String? token, String? playerName}) async {
    if (_syncingPendingScores) return false;
    _syncingPendingScores = true;
    try {
      final hasToken = token != null && token.trim().isNotEmpty;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('mr_pending_scores');
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded.isEmpty) return false;

      bool anySynced = false;
      final resolvedTimes = <String, int?>{};
      for (final trackId in decoded.keys.toList()) {
        final item = decoded[trackId];
        if (item is! Map<String, dynamic>) {
          resolvedTimes[trackId] = null;
          continue;
        }
        final rawTime = item['time_ms'];
        if (rawTime is! num) {
          resolvedTimes[trackId] = null;
          continue;
        }
        final timeMs = rawTime.toInt();
        final itemToken = item['token']?.toString().trim() ?? '';
        if (!hasToken && itemToken.isEmpty) {
          continue;
        }
        final ghostRaw = (item['ghost'] as List?) ?? const [];
        final ghost = ghostRaw
            .whereType<List>()
            .where((f) => f.every((e) => e is num))
            .map((f) => f.map((e) => (e as num).toDouble()).toList())
            .toList();
        final res = await submitScore(
          trackId: trackId,
          player: (playerName != null && playerName.isNotEmpty) ? playerName : (item['player'] ?? 'راننده').toString(),
          timeMs: timeMs,
          car: (item['car'] ?? 'f1_crimson').toString(),
          ghost: ghost,
          avatarId: item['avatar_id']?.toString(),
          token: (token != null && token.isNotEmpty) ? token : item['token']?.toString(),
          aliases: (item['aliases'] as List?)?.map((e) => e.toString()).toList(),
          queueOnFailure: false,
        );
        if (res.ok) {
          resolvedTimes[trackId] = timeMs;
          anySynced = true;
        } else if (res.error != null &&
            res.error != 'unauthorized' &&
            !res.error!.startsWith('HTTP 5') &&
            res.error != 'HTTP 408' &&
            res.error != 'HTTP 429' &&
            res.error != 'HTTP 403') {
          // Permanently rejected/banned: remove so it doesn't retry forever
          resolvedTimes[trackId] = timeMs;
        }
      }

      if (resolvedTimes.isNotEmpty) {
        final latestRaw = prefs.getString('mr_pending_scores');
        final latestMap = (latestRaw != null && latestRaw.isNotEmpty)
            ? Map<String, dynamic>.from(jsonDecode(latestRaw) as Map)
            : <String, dynamic>{};
        for (final e in resolvedTimes.entries) {
          final cur = latestMap[e.key];
          if (e.value == null) {
            latestMap.remove(e.key);
          } else if (cur is Map && (cur['time_ms'] as num?)?.toInt() == e.value) {
            latestMap.remove(e.key);
          }
        }
        await prefs.setString('mr_pending_scores', jsonEncode(latestMap));
      }
      return anySynced;
    } catch (_) {
      return false;
    } finally {
      _syncingPendingScores = false;
    }
  }

  static final Map<String, ({String hash, String data})> _hangoutAvatarsCache = {};

  static Future<({List<HangoutItem> items, Map<String, String> avatars})?> getHangoutFeed({int sinceId = 0}) async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final sinceParam = sinceId > 0 ? '&since_id=$sinceId' : '';
      final uri = Uri.parse('$_base?action=get_hangout&skip_avatars=1$sinceParam&_=$ts');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) return null;
      final items = ((json['items'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(HangoutItem.fromJson)
          .toList();

      final rawHashes = json['avatar_hashes'];
      final serverHashes = <String, String>{};
      if (rawHashes is Map) {
        rawHashes.forEach((k, v) {
          final key = k.toString().trim().toLowerCase();
          final h = v?.toString().trim() ?? '';
          if (key.isNotEmpty && h.isNotEmpty) serverHashes[key] = h;
        });
      }

      // Remove avatars whose photo was deleted on server (only on full fetch)
      if (sinceId <= 0) {
        _hangoutAvatarsCache.removeWhere((k, _) => !serverHashes.containsKey(k));
      }

      // Fetch ONLY players whose avatar hash is new or changed
      final missing = <String>[];
      for (final e in serverHashes.entries) {
        final cached = _hangoutAvatarsCache[e.key];
        if (cached == null || cached.hash != e.value) {
          missing.add(e.key);
        }
      }
      if (missing.isNotEmpty) {
        try {
          final need = missing.map(Uri.encodeComponent).join(',');
          final avUri = Uri.parse('$_base?action=get_hangout&need_avatars=$need&_=${ts + 1}');
          final avRes = await http.get(avUri).timeout(const Duration(seconds: 8));
          if (avRes.statusCode == 200) {
            final avJson = jsonDecode(avRes.body) as Map<String, dynamic>;
            final rawAvatars = avJson['avatars'];
            if (rawAvatars is Map) {
              rawAvatars.forEach((k, v) {
                final key = k.toString().trim().toLowerCase();
                final val = v?.toString() ?? '';
                final h = serverHashes[key] ?? '';
                if (key.isNotEmpty && val.isNotEmpty && h.isNotEmpty) {
                  _hangoutAvatarsCache[key] = (hash: h, data: val);
                }
              });
            }
          }
        } catch (_) {}
      }

      final outAvatars = <String, String>{
        for (final e in _hangoutAvatarsCache.entries) e.key: e.value.data,
      };
      return (items: items, avatars: outAvatars);
    } catch (_) {
      return null;
    }
  }

  static Future<({bool ok, int? id, String? error, String? message, int? remainingSeconds})> postHangoutMessage({
    required String player,
    required String token,
    int msgCode = 0,
    String? message,
    String? replyTo,
    int? replyToId,
    String? replySnippet,
  }) async {
    try {
      final deviceHash = await getDeviceHash();
      final uri = Uri.parse('$_base?action=post_hangout');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'player': player.trim(),
              'token': token.trim(),
              if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
              'msg_code': msgCode,
              if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
              if (replyTo != null && replyTo.trim().isNotEmpty) 'reply_to': replyTo.trim(),
              if (replyToId != null && replyToId > 0) 'reply_to_id': replyToId,
              if (replySnippet != null && replySnippet.trim().isNotEmpty) 'reply_snippet': replySnippet.trim(),
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        try {
          final j = jsonDecode(res.body) as Map<String, dynamic>;
          return (
            ok: false,
            id: null,
            error: j['error']?.toString() ?? 'HTTP ${res.statusCode}',
            message: j['message']?.toString(),
            remainingSeconds: (j['remaining_seconds'] as num?)?.toInt(),
          );
        } catch (_) {
          return (ok: false, id: null, error: 'HTTP ${res.statusCode}', message: null, remainingSeconds: null);
        }
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] == true) {
        final rawId = json['id'] ?? (json['item'] is Map ? (json['item'] as Map)['id'] : null);
        return (ok: true, id: (rawId as num?)?.toInt(), error: null, message: null, remainingSeconds: null);
      }
      return (
        ok: false,
        id: null,
        error: json['error']?.toString() ?? 'error',
        message: json['message']?.toString(),
        remainingSeconds: (json['remaining_seconds'] as num?)?.toInt(),
      );
    } catch (_) {
      return (ok: false, id: null, error: 'network', message: null, remainingSeconds: null);
    }
  }

  static Future<bool> editHangoutMessage({
    required int id,
    required String player,
    required String token,
    required String message,
  }) async {
    try {
      final deviceHash = await getDeviceHash();
      final uri = Uri.parse('$_base?action=edit_hangout');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'id': id,
              'player': player.trim(),
              'token': token.trim(),
              if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
              'message': message.trim(),
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return json['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> deleteHangoutMessage({
    required int id,
    required String player,
    required String token,
  }) async {
    try {
      final deviceHash = await getDeviceHash();
      final uri = Uri.parse('$_base?action=delete_hangout');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'id': id,
              'player': player.trim(),
              'token': token.trim(),
              if (deviceHash.isNotEmpty) 'device_hash': deviceHash,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return json['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<({AppRemoteConfig config, List<AppAnnouncement> announcements})?> getAppConfig() async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final uri = Uri.parse('$_base?action=get_app_config&_=$ts');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) return null;
      return _parseAppConfigBundle(json);
    } catch (_) {
      return null;
    }
  }

  static Future<BootstrapBundle?> getBootstrap(
    List<String> trackIds, {
    List<String> myNames = const [],
    String? token,
  }) async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final tracks = trackIds.map(Uri.encodeComponent).join(',');
      final me = myNames.where((s) => s.trim().isNotEmpty).map(Uri.encodeComponent).join(',');
      final uri = Uri.parse('$_base?action=get_bootstrap&tracks=$tracks&me=$me&avatar_mode=url&_=$ts');
      final headers = <String, String>{};
      if (token != null && token.trim().isNotEmpty) {
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) return null;
      final bundle = _parseAppConfigBundle(json);
      final tops = json['tops'] is Map<String, dynamic>
          ? _parseTrackTops(json['tops'] as Map<String, dynamic>)
          : <String, TrackTopSummary>{};
      final myNamesKey = myNames.map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).join(',');
      _topsCache = (data: tops, at: DateTime.now(), myNamesKey: myNamesKey);
      final isPrem = json['is_premium'] is bool ? json['is_premium'] as bool : null;
      return (config: bundle.config, announcements: bundle.announcements, tops: tops, isPremium: isPrem);
    } catch (_) {
      return null;
    }
  }

  static Future<({bool ok, String message})> _postAdminAction(String action, Map<String, dynamic> payload) async {
    try {
      final uri = Uri.parse('$_base?action=$action');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return (ok: json['ok'] == true, message: (json['message'] ?? 'خطا در عملیات').toString());
    } catch (_) {
      return (ok: false, message: 'خطا در ارتباط با سرور');
    }
  }

  static Future<({bool ok, String message})> adminDeleteHangout({required String token, required int id}) =>
      _postAdminAction('admin_delete_hangout', {'token': token, 'id': id});

  static Future<({bool ok, String message})> adminBanUser({
    required String token,
    required String targetPlayer,
    required int durationHours,
    required String reason,
  }) =>
      _postAdminAction('admin_ban_user', {
        'token': token,
        'target_player': targetPlayer,
        'duration_hours': durationHours,
        'reason': reason,
      });

  static Future<({bool ok, String message})> adminBanDevice({
    required String token,
    required String targetPlayer,
    required int durationHours,
    required String reason,
  }) =>
      _postAdminAction('admin_ban_device', {
        'token': token,
        'target_player': targetPlayer,
        'duration_hours': durationHours,
        'reason': reason,
      });

  static Future<({bool ok, String message})> adminUnbanUser({
    required String token,
    required String targetPlayer,
  }) =>
      _postAdminAction('admin_unban_user', {'token': token, 'target_player': targetPlayer});

  static const MethodChannel _billingChannel = MethodChannel('ir.apexrush.game/billing');
  static const String _pendingPurchaseKey = 'mr_pending_bazaar_purchase';
  static String? _cachedStore;

  static Future<String> getStoreName() async {
    if (_cachedStore != null) return _cachedStore!;
    if (kIsWeb) {
      _cachedStore = 'bazaar';
      return _cachedStore!;
    }
    try {
      final s = await _billingChannel.invokeMethod<String>('getStore');
      _cachedStore = (s == 'myket') ? 'myket' : 'bazaar';
    } catch (_) {
      _cachedStore = 'bazaar';
    }
    return _cachedStore!;
  }

  static Future<({bool ok, bool rejected, String message})> _recordPurchasePayload({
    required String token,
    required Map<String, dynamic> receipt,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final sku = (receipt['sku'] ?? 'premium_pass').toString();
    final pToken = (receipt['purchaseToken'] ?? receipt['purchase_token'] ?? '').toString();
    final orderId = (receipt['orderId'] ?? receipt['order_id'] ?? '').toString();
    final dataSig = (receipt['dataSignature'] ?? receipt['data_signature'] ?? '').toString();
    final origJson = (receipt['originalJson'] ?? receipt['original_json'] ?? '').toString();
    try {
      final uri = Uri.parse('$_base?action=record_purchase');
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'token': token,
              'sku': sku,
              'purchase_token': pToken,
              'order_id': orderId,
              'data_signature': dataSig,
              'original_json': origJson,
            }),
          )
          .timeout(const Duration(seconds: 10));
      Map<String, dynamic> json = const {};
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) json = decoded;
      } catch (_) {}
      final msg = (json['message'] ?? '').toString();
      if (res.statusCode == 200 && json['ok'] == true) {
        await prefs.remove(_pendingPurchaseKey);
        return (ok: true, rejected: false, message: msg.isNotEmpty ? msg : 'حساب پریمیوم فعال شد!');
      }
      final isClientRejection = (res.statusCode == 200 && json['ok'] == false) ||
          (res.statusCode >= 400 &&
              res.statusCode < 500 &&
              res.statusCode != 401 &&
              res.statusCode != 408 &&
              res.statusCode != 429);
      if (isClientRejection) {
        await prefs.remove(_pendingPurchaseKey);
        return (ok: false, rejected: true, message: msg.isNotEmpty ? msg : 'تأیید خرید توسط سرور انجام نشد.');
      }
    } catch (_) {}

    await prefs.setString(
      _pendingPurchaseKey,
      jsonEncode({
        'sku': sku,
        'purchaseToken': pToken,
        'orderId': orderId,
        'dataSignature': dataSig,
        'originalJson': origJson,
      }),
    );
    return (
      ok: false,
      rejected: false,
      message: 'خطا در اتصال به سرور؛ به محض اتصال پایدار، خرید به‌صورت خودکار ثبت می‌شود.',
    );
  }

  static Future<bool> syncPendingPurchase({required String token}) async {
    if (token.trim().isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingPurchaseKey);
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final res = await _recordPurchasePayload(
        token: token,
        receipt: Map<String, dynamic>.from(decoded),
      );
      return res.ok;
    } catch (_) {
      return false;
    }
  }

  static Future<({bool ok, String message, bool isPremium})> purchasePremium({
    required String token,
    String payload = '',
  }) async {
    if (token.trim().isEmpty) {
      return (
        ok: false,
        message: 'برای خرید حساب پریمیوم، ابتدا وارد حساب کاربری خود شوید تا خرید شما همیشه قابل بازیابی باشد.',
        isPremium: false,
      );
    }
    final store = await getStoreName();
    final storeLabel = store == 'myket' ? 'مایکت' : 'کافه‌بازار';
    if (kIsWeb) {
      return (ok: false, message: 'پرداخت $storeLabel فقط در نسخه اندروید فعال است.', isPremium: false);
    }
    try {
      // Pre-check: if already purchased on this store account, verify with server
      final existing = await _billingChannel.invokeMapMethod<String, dynamic>('queryPurchased');
      if (existing != null && existing['ok'] == true) {
        final skus = ((existing['skus'] as List?) ?? const []).map((e) => e.toString()).toList();
        if (skus.contains('premium_pass') || skus.contains('vip_pass')) {
          final purchases = ((existing['purchases'] as List?) ?? const []).whereType<Map>().toList();
          final match = purchases.cast<Map?>().firstWhere(
                (p) => p?['sku'] == 'premium_pass' || p?['sku'] == 'vip_pass',
                orElse: () => null,
              );
          if (match != null) {
            final rec = await _recordPurchasePayload(
              token: token,
              receipt: Map<String, dynamic>.from(match),
            );
            if (!rec.ok) {
              return (ok: false, message: rec.message, isPremium: false);
            }
            return (
              ok: true,
              message: 'خرید قبلی شما در $storeLabel یافت و روی حساب شما فعال شد!',
              isPremium: true,
            );
          }
        }
      }

      final res = await _billingChannel.invokeMapMethod<String, dynamic>(
        'purchaseProduct',
        {'sku': 'premium_pass', 'payload': payload},
      );
      if (res == null || res['ok'] != true) {
        return (
          ok: false,
          message: (res?['message'] ?? 'پرداخت انجام نشد').toString(),
          isPremium: false,
        );
      }
      final rec = await _recordPurchasePayload(
        token: token,
        receipt: Map<String, dynamic>.from(res),
      );
      if (!rec.ok) {
        return (ok: false, message: rec.message, isPremium: false);
      }
      return (
        ok: true,
        message: 'حساب پریمیوم با موفقیت خریداری و در حساب شما ثبت شد!',
        isPremium: true,
      );
    } catch (e) {
      return (ok: false, message: 'خطا در ارتباط با درگاه $storeLabel', isPremium: false);
    }
  }

  static Future<({bool ok, String message, bool isPremium})> restoreBazaarPurchases({
    required String token,
  }) async {
    if (token.trim().isEmpty) {
      return (
        ok: false,
        message: 'برای بازیابی خرید، ابتدا وارد حساب کاربری خود شوید.',
        isPremium: false,
      );
    }
    final store = await getStoreName();
    final storeLabel = store == 'myket' ? 'مایکت' : 'کافه‌بازار';
    if (kIsWeb) {
      return (ok: false, message: 'فقط در نسخه اندروید پشتیبانی می‌شود.', isPremium: false);
    }
    try {
      final res = await _billingChannel.invokeMapMethod<String, dynamic>('queryPurchased');
      if (res == null || res['ok'] != true) {
        return (
          ok: false,
          message: (res?['message'] ?? 'بررسی خریدهای قبلی ناموفق بود').toString(),
          isPremium: false,
        );
      }
      final skus = ((res['skus'] as List?) ?? const []).map((e) => e.toString()).toList();
      final hasPrem = skus.contains('premium_pass') || skus.contains('vip_pass');
      if (!hasPrem) {
        return (ok: true, message: 'خرید پریمیوم قبلی در $storeLabel یافت نشد.', isPremium: false);
      }
      final purchases = ((res['purchases'] as List?) ?? const []).whereType<Map>().toList();
      final match = purchases.cast<Map?>().firstWhere(
            (p) => p?['sku'] == 'premium_pass' || p?['sku'] == 'vip_pass',
            orElse: () => null,
          );
      if (match == null) {
        return (ok: false, message: 'اطلاعات رسید خرید ناقص است.', isPremium: false);
      }
      final rec = await _recordPurchasePayload(
        token: token,
        receipt: Map<String, dynamic>.from(match),
      );
      if (!rec.ok) {
        return (ok: false, message: rec.message, isPremium: false);
      }
      return (
        ok: true,
        message: 'حساب پریمیوم شما از $storeLabel بازیابی و در سرور ثبت شد!',
        isPremium: true,
      );
    } catch (_) {
      return (ok: false, message: 'خطا در بازیابی خرید از $storeLabel', isPremium: false);
    }
  }
}
