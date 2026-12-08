import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import '../services/sound_service.dart';
import '../engine/track_builder.dart';
import '../engine/race_painter.dart';
import '../widgets/home_painters.dart';
import '../widgets/neon_dialogs.dart';
import 'race_screen.dart';

class HomeScreen extends StatefulWidget {
  final BootstrapBundle? initialBootstrap;
  final bool initialSyncedPending;

  const HomeScreen({
    super.key,
    this.initialBootstrap,
    this.initialSyncedPending = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _bgCtrl;
  late PageController _garagePageCtrl;
  int _garagePageIdx = 0;
  bool _garageAnimating = false;
  bool _isLaunchingRace = false;
  final SoundService _uiSound = SoundService();
  int _tabIndex = 0; // 0: Daily, 1: Hangout, 2: Garage, 3: Leaderboard
  String _playerName = 'Racer${100 + Random().nextInt(899)}';
  String _selectedCarId = 'f1_cobalt';
  String _selectedTrailId = 'smoke';
  String _selectedAvatarId = 'helmet';
  String? _avatarImagePath;
  String? _avatarPhotoB64;
  String? _authToken;
  String? _authEmail;
  bool _isPremium = false;
  bool _isAdminFlag = false;
  bool _premiumSheetBusy = false;
  int _lbReqGen = 0;
  bool _promptedAuthAfterRace = false;
  final Set<String> _myAliases = {};
  final Map<String, int> _bestTimes = {};
  final Map<String, int> _medals = {};
  final Map<String, int> _trackBestRanks = {};
  final Map<String, LeaderboardEntry?> _trackTopEntries = {};
  int? _bestRank;

  LeaderboardEntry? _dailyTopEntry;
  String _lbTrackId = '';
  List<LeaderboardEntry> _lbEntries = [];
  bool _lbLoading = false;
  bool _lbError = false;
  List<HangoutItem> _hangoutItems = [];
  Map<String, String> _hangoutAvatars = {};
  bool _hangoutLoading = false;
  bool _hangoutError = false;
  bool _hangoutSending = false;
  bool _hangoutShowScrollDown = false;
  DateTime? _lastHangoutPostAt;
  ({int id, String player, String snippet})? _replyToTarget;
  HangoutItem? _editingHangoutItem;
  int? _highlightedHangoutId;
  AppRemoteConfig _appConfig = const AppRemoteConfig();
  List<AppAnnouncement> _announcements = const [];
  bool _hasUnreadAnnouncements = false;
  bool _promptedOptionalUpdate = false;
  bool _showingForceUpdate = false;
  bool _newsSheetOpen = false;
  bool _pendingHangoutRefresh = false;
  bool _hangoutFetchInFlight = false;
  String _storeName = 'bazaar';
  String get _storeLabel => _storeName == 'myket' ? 'مایکت' : 'کافه‌بازار';
  Timer? _syncProfileDebounce;
  final Set<int> _hangoutInFlightOptimisticIds = {};
  final TextEditingController _nameCtrl = TextEditingController();

  late final PageController _trackSliderCtrl;
  int _trackSliderIdx = 0;
  final Map<String, BuiltTrack> _previewTrackCache = {};

  BuiltTrack _cachedBuildTrack(TrackConfig cfg) {
    final key = '${cfg.id}_${cfg.seed}_${cfg.complexity}_${cfg.roadWidth}_${cfg.env}';
    return _previewTrackCache.putIfAbsent(key, () => buildTrack(cfg));
  }

  static const int _kAppVersionCode = 1;
  static const String _kAppVersionName = '1.0.0';
  static const MethodChannel _kLinkChannel = MethodChannel('ir.arefazad.mini_racer/links');
  final TextEditingController _hangoutCtrl = TextEditingController();
  final FocusNode _hangoutFocus = FocusNode();
  final ScrollController _hangoutScrollCtrl = ScrollController();
  final Map<int, GlobalKey> _hangoutItemKeys = {};
  final Map<String, Uint8List> _avatarBytesCache = {};

  static const List<({int code, String emoji, String text})> _kHangoutPresets = [
    (code: 1, emoji: '🔥', text: 'رکوردتو زدم، ببینم چیکار می‌کنی!'),
    (code: 2, emoji: '👑', text: 'این پیست فعلاً دست منه!'),
    (code: 3, emoji: '👏', text: 'عجب تایمی زدی، دمت گرم!'),
    (code: 4, emoji: '⚡', text: 'کی پایه رقابت توی چالش روزانه‌ست؟'),
    (code: 5, emoji: '🚗', text: 'با این سرعت فقط گردمو می‌بینید!'),
    (code: 6, emoji: '🎯', text: 'الان میام رکورد پیست رو بزنم!'),
    (code: 7, emoji: '😎', text: 'کسی حریفم نیست توی این مسیر؟'),
    (code: 8, emoji: '🏁', text: 'بیاید چالش هفتگی کل‌کل کنیم!'),
    (code: 9, emoji: '💨', text: 'نیترو تا ته! چه مسابقه‌ای بود!'),
    (code: 10, emoji: '🛡️', text: 'تاجم رو پس می‌گیرم، منتظر باش!'),
    (code: 11, emoji: '🤝', text: 'رقابت تنگاتنگی بود، خوش گذشت!'),
    (code: 12, emoji: '🏆', text: 'امروز روز منه، کسی جلودارم نیست!'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bgCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
    final initCarIdx = kCarSkins.indexWhere((c) => c.id == _selectedCarId);
    _garagePageIdx = initCarIdx >= 0 ? initCarIdx : 0;
    _garagePageCtrl = PageController(
      initialPage: _garagePageIdx,
      viewportFraction: 0.78,
    );
    _trackSliderCtrl = PageController();
    _uiSound.init();
    preloadCarSprites();
    _lbTrackId = getDailyConfig(0).id;
    final initBundle = widget.initialBootstrap;
    if (initBundle != null) {
      final todayId = _lbTrackId;
      _applyTrackTopsData(initBundle.tops, _allHomeTrackIds(todayId), todayId);
      _appConfig = initBundle.config;
      _announcements = initBundle.announcements;
    }
    _loadPrefs();
    ApiService.getStoreName().then((s) {
      if (mounted && s != _storeName) setState(() => _storeName = s);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bgCtrl.dispose();
    _garagePageCtrl.dispose();
    _trackSliderCtrl.dispose();
    _uiSound.dispose();
    _nameCtrl.dispose();
    _hangoutCtrl.dispose();
    _hangoutFocus.dispose();
    _hangoutScrollCtrl.dispose();
    _syncProfileDebounce?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ApiService.syncPendingScores(token: _authToken, playerName: _playerName).then((synced) {
        if (synced && mounted) _loadDailyTop(forceRefresh: true);
      });
      if (_authToken != null && _authToken!.isNotEmpty && !_isPremium) {
        ApiService.syncPendingPurchase(token: _authToken!).then((synced) async {
          if (synced && mounted) {
            setState(() => _isPremium = true);
            await _savePrefs(syncRemote: false);
          }
        });
      }
      _loadAppConfig();
    }
  }

  void _syncGarageController() {
    final carIdx = kCarSkins.indexWhere((c) => c.id == _selectedCarId);
    final target = carIdx >= 0 ? carIdx : 0;
    _garagePageIdx = target;
    if (_garagePageCtrl.hasClients) {
      _garagePageCtrl.jumpToPage(target);
    } else {
      _garagePageCtrl.dispose();
      _garagePageCtrl = PageController(initialPage: target, viewportFraction: 0.78);
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        final savedToken = prefs.getString('mr_token');
        final savedName = prefs.getString('mr_name');
        if (savedName != null && savedName.isNotEmpty) {
          final isGuestOld = (savedToken == null || savedToken.isEmpty) &&
              !RegExp(r'^[a-zA-Z0-9]{3,16}$').hasMatch(savedName);
          if (isGuestOld) {
            _playerName = 'Racer${100 + Random().nextInt(899)}';
            prefs.setString('mr_name', _playerName);
          } else {
            _playerName = savedName;
          }
        } else {
          prefs.setString('mr_name', _playerName);
        }
        _selectedAvatarId = prefs.getString('mr_avatar') ?? 'helmet';
        _avatarImagePath = prefs.getString('mr_avatar_path');
        _avatarPhotoB64 = prefs.getString('mr_avatar_photo');
        _authToken = prefs.getString('mr_token');
        _authEmail = prefs.getString('mr_email');
        _isPremium = (_authToken != null && _authToken!.isNotEmpty) && (prefs.getBool('mr_is_premium') ?? false);
        _isAdminFlag = (_authToken != null && _authToken!.isNotEmpty) && (prefs.getBool('mr_is_admin') ?? false);
        final savedCar = prefs.getString('mr_car');
        _selectedCarId = (savedCar != null && kCarSkins.any((c) => c.id == savedCar))
            ? savedCar
            : kCarSkins.first.id;
        final curCarObj = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
        if (curCarObj.isPremiumOnly && !_isPremium) {
          _selectedCarId = kCarSkins.first.id;
        }
        _syncGarageController();
        final savedTrail = prefs.getString('mr_trail') ?? kTrailSkins.first.id;
        final curTrailObj = kTrailSkins.firstWhere((t) => t.id == savedTrail, orElse: () => kTrailSkins.first);
        _selectedTrailId = (curTrailObj.isPremiumOnly && !_isPremium) ? kTrailSkins.first.id : curTrailObj.id;
        if (_authToken != null && _authToken!.isNotEmpty && !_isPremium) {
          ApiService.syncPendingPurchase(token: _authToken!).then((synced) async {
            if (synced && mounted) {
              setState(() => _isPremium = true);
              await _savePrefs();
            }
          });
        }
        _promptedAuthAfterRace = prefs.getBool('mr_prompted_auth') ?? false;
        SoundService.sfxEnabled = prefs.getBool('mr_sfx') ?? true;
        SoundService.musicEnabled = prefs.getBool('mr_music') ?? true;
        _myAliases.addAll(prefs.getStringList('mr_aliases') ?? const []);
        _myAliases.add(_playerName);
        if (!(prefs.getBool('mr_records_reset_v3') ?? false)) {
          for (final k in prefs.getKeys().toList()) {
            if (k.startsWith('mr_bt_') || k.startsWith('mr_rk_') || k == 'mr_best_rank' || k == 'mr_pending_scores') {
              prefs.remove(k);
            }
          }
          prefs.setBool('mr_records_reset_v3', true);
        }
        _bestRank = prefs.getInt('mr_best_rank');
        _nameCtrl.text = _playerName;
        final validTrackIds = <String>{
          ...kCampaignStages.map((s) => s.id),
          ...kAlwaysOnModes.map((m) => m.id),
          getWeeklyConfig().id,
          for (int d = 0; d <= 6; d++) getDailyConfig(d).id,
        };
        for (final key in prefs.getKeys()) {
          if (key.startsWith('mr_md_')) {
            final id = key.substring(6);
            final md = prefs.getInt(key);
            if (md != null && md > 0 && (validTrackIds.contains(id) || id.startsWith('daily_') || id.startsWith('weekly_'))) {
              _medals[id] = md;
            }
          }
        }
        for (final st in kCampaignStages) {
          final bt = prefs.getInt('mr_bt_${st.id}');
          final rk = prefs.getInt('mr_rk_${st.id}');
          if (bt != null) {
            final prev = _bestTimes[st.id];
            if (prev == null || bt < prev) _bestTimes[st.id] = bt;
          }
          if (rk != null) _trackBestRanks[st.id] ??= rk;
        }
        for (int d = 0; d <= 6; d++) {
          final cfg = getDailyConfig(d);
          final bt = prefs.getInt('mr_bt_${cfg.id}');
          final rk = prefs.getInt('mr_rk_${cfg.id}');
          if (bt != null) {
            final prev = _bestTimes[cfg.id];
            if (prev == null || bt < prev) _bestTimes[cfg.id] = bt;
          }
          if (rk != null) _trackBestRanks[cfg.id] ??= rk;
        }
        for (final cfg in [getWeeklyConfig(), ...kAlwaysOnModes]) {
          final bt = prefs.getInt('mr_bt_${cfg.id}');
          final rk = prefs.getInt('mr_rk_${cfg.id}');
          if (bt != null) {
            final prev = _bestTimes[cfg.id];
            if (prev == null || bt < prev) _bestTimes[cfg.id] = bt;
          }
          if (rk != null) _trackBestRanks[cfg.id] ??= rk;
        }
      });
      final initBundle = widget.initialBootstrap;
      if (initBundle != null) {
        if (initBundle.isPremium != null && initBundle.isPremium != _isPremium) {
          if (!mounted) return;
          setState(() {
            _isPremium = initBundle.isPremium!;
            final curCarObj = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
            if (curCarObj.isPremiumOnly && !_isPremium) {
              _selectedCarId = kCarSkins.first.id;
              _syncGarageController();
            }
            final curTrailObj = kTrailSkins.firstWhere((t) => t.id == _selectedTrailId, orElse: () => kTrailSkins.first);
            if (curTrailObj.isPremiumOnly && !_isPremium) {
              _selectedTrailId = kTrailSkins.first.id;
            }
          });
          await _savePrefs(syncRemote: false);
        }
        await _applyAppConfigBundle(initBundle.config, initBundle.announcements);
        if (!widget.initialSyncedPending) {
          final synced = await ApiService.syncPendingScores(token: _authToken, playerName: _playerName);
          if (synced && mounted) {
            unawaited(_loadDailyTop(forceRefresh: true));
          }
        }
      } else {
        await ApiService.syncPendingScores(token: _authToken, playerName: _playerName);
        if (mounted) _loadStartupBundle();
      }
    } catch (_) {}
  }

  Future<void> _savePrefs({bool syncRemote = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mr_name', _playerName);
      await prefs.setString('mr_car', _selectedCarId);
      await prefs.setString('mr_trail', _selectedTrailId);
      await prefs.setString('mr_avatar', _selectedAvatarId);
      await prefs.setBool('mr_sfx', SoundService.sfxEnabled);
      await prefs.setBool('mr_music', SoundService.musicEnabled);
      if (_avatarImagePath != null) {
        await prefs.setString('mr_avatar_path', _avatarImagePath!);
      } else {
        await prefs.remove('mr_avatar_path');
      }
      if (_avatarPhotoB64 != null && _avatarPhotoB64!.isNotEmpty) {
        await prefs.setString('mr_avatar_photo', _avatarPhotoB64!);
      } else {
        await prefs.remove('mr_avatar_photo');
      }
      if (_authToken != null && _authToken!.isNotEmpty) {
        await prefs.setString('mr_token', _authToken!);
      } else {
        await prefs.remove('mr_token');
      }
      if (_authEmail != null && _authEmail!.isNotEmpty) {
        await prefs.setString('mr_email', _authEmail!);
      } else {
        await prefs.remove('mr_email');
      }
      await prefs.setBool('mr_is_premium', _isPremium);
      await prefs.setBool('mr_is_admin', _isAdminFlag);
      _myAliases.add(_playerName);
      await prefs.setStringList('mr_aliases', _myAliases.toList());
      if (_bestRank != null) {
        await prefs.setInt('mr_best_rank', _bestRank!);
      }
      for (final e in _bestTimes.entries) {
        await prefs.setInt('mr_bt_${e.key}', e.value);
      }
      for (final e in _medals.entries) {
        await prefs.setInt('mr_md_${e.key}', e.value);
      }
      for (final e in _trackBestRanks.entries) {
        await prefs.setInt('mr_rk_${e.key}', e.value);
      }
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith('mr_rk_')) {
          final id = k.substring(6);
          if (!_trackBestRanks.containsKey(id)) {
            await prefs.remove(k);
          }
        }
      }
      if (syncRemote && _authToken != null && _authToken!.isNotEmpty) {
        _syncProfileDebounce?.cancel();
        _syncProfileDebounce = Timer(const Duration(milliseconds: 1200), () async {
          if (!mounted || _authToken == null || _authToken!.isEmpty) return;
          try {
            final syncRes = await ApiService.syncProfile(
              token: _authToken!,
              username: _playerName,
              avatarId: _selectedAvatarId,
              avatarPhoto: _avatarPhotoB64,
              selectedCar: _selectedCarId,
              selectedTrail: _selectedTrailId,
              medals: _medals,
              aliases: _myAliases.toList(),
            );
            if (syncRes.ok && syncRes.user != null && mounted) {
              final u = syncRes.user!;
              if (u.isPremium != _isPremium) {
                setState(() => _isPremium = u.isPremium);
              }
            }
          } catch (_) {}
        });
      }
    } catch (_) {}
  }

  int get _totalMedals => _medals.values.fold(0, (a, b) => a + b);

  static const List<({String title, int minMedals, Color color, String desc})> _kDriverTiers = [
    (title: 'تازه‌کار', minMedals: 0, color: Color(0xFFCBD5E1), desc: 'شروع مسیر در دنیای سرعت'),
    (title: 'مبتدی', minMedals: 6, color: Color(0xFFA78BFA), desc: 'راننده مسلط به ریتم و شتاب'),
    (title: 'کاربلد', minMedals: 15, color: Color(0xFFC084FC), desc: 'متخصص عبور از پیچ‌های تند با دریفت'),
    (title: 'حرفه‌ای', minMedals: 30, color: Color(0xFFE879F9), desc: 'رقیب سرسخت در صدر جدول آنلاین'),
    (title: 'افسانه‌ای', minMedals: 60, color: Color(0xFFFBBF24), desc: 'بالاترین سطح افتخار و تسلط در Apex Rush'),
  ];

  ({String title, Color color, double progress, int index, String? nextTitle, int? remainingToNext}) _driverTier(int medals) {
    int curIdx = 0;
    for (int i = 0; i < _kDriverTiers.length; i++) {
      if (medals >= _kDriverTiers[i].minMedals) curIdx = i;
    }
    final cur = _kDriverTiers[curIdx];
    if (curIdx == _kDriverTiers.length - 1) {
      return (title: cur.title, color: cur.color, progress: 1.0, index: curIdx, nextTitle: null, remainingToNext: null);
    }
    final next = _kDriverTiers[curIdx + 1];
    final span = (next.minMedals - cur.minMedals).clamp(1, 999);
    final prog = ((medals - cur.minMedals) / span).clamp(0.10, 1.0);
    return (
      title: cur.title,
      color: cur.color,
      progress: prog,
      index: curIdx,
      nextTitle: next.title,
      remainingToNext: (next.minMedals - medals).clamp(0, 999),
    );
  }

  void _openTiersSheet() {
    final meds = _totalMedals;
    final cur = _driverTier(meds);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.80),
          padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 20),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF21143B), Color(0xFF100A1E)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cur.color.withValues(alpha: 0.16),
                      border: Border.all(color: cur.color.withValues(alpha: 0.75), width: 1.3),
                    ),
                    child: Icon(Icons.military_tech_rounded, color: cur.color, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'سطح فعلی: ${cur.title}',
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          cur.nextTitle != null
                              ? '$meds مدال کسب‌شده  •  ${cur.remainingToNext} مدال تا «${cur.nextTitle}»'
                              : '$meds مدال کسب‌شده  •  بالاترین سطح افتخار!',
                          style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _kDriverTiers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final t = _kDriverTiers[i];
                    final passed = i < cur.index;
                    final isCurrent = i == cur.index;
                    final nextMin = i + 1 < _kDriverTiers.length ? _kDriverTiers[i + 1].minMedals : t.minMedals;
                    final stepProg = isCurrent
                        ? (i == _kDriverTiers.length - 1
                            ? 1.0
                            : ((meds - t.minMedals) / (nextMin - t.minMedals)).clamp(0.05, 1.0))
                        : (passed ? 1.0 : 0.0);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isCurrent
                              ? [t.color.withValues(alpha: 0.22), const Color(0xFF150D26)]
                              : (passed
                                  ? [const Color(0x3310B981), const Color(0xFF120B22)]
                                  : [const Color(0x441E1535), const Color(0x440D0818)]),
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isCurrent
                              ? t.color.withValues(alpha: 0.85)
                              : (passed ? const Color(0x5534D399) : const Color(0x28FFFFFF)),
                          width: isCurrent ? 1.4 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                passed
                                    ? Icons.check_circle_rounded
                                    : (isCurrent ? Icons.bolt_rounded : Icons.lock_outline_rounded),
                                color: passed
                                    ? const Color(0xFF34D399)
                                    : (isCurrent ? t.color : const Color(0xFF64748B)),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  t.title,
                                  style: TextStyle(
                                    color: passed || isCurrent ? Colors.white : const Color(0xFF94A3B8),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: passed
                                      ? const Color(0x2234D399)
                                      : (isCurrent ? t.color.withValues(alpha: 0.18) : const Color(0x18FFFFFF)),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: passed
                                        ? const Color(0x6634D399)
                                        : (isCurrent ? t.color.withValues(alpha: 0.65) : const Color(0x22FFFFFF)),
                                  ),
                                ),
                                child: Text(
                                  passed
                                      ? 'رد شده'
                                      : (isCurrent ? 'سطح فعلی' : '${t.minMedals} مدال'),
                                  style: TextStyle(
                                    color: passed
                                        ? const Color(0xFF34D399)
                                        : (isCurrent ? t.color : const Color(0xFF94A3B8)),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            t.desc,
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, fontWeight: FontWeight.w600),
                          ),
                          if (isCurrent) ...[
                            const SizedBox(height: 7),
                            Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: const Color(0x55000000),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: FractionallySizedBox(
                                alignment: Alignment.centerRight,
                                widthFactor: stepProg,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: t.color,
                                    borderRadius: BorderRadius.circular(99),
                                    boxShadow: [BoxShadow(color: t.color.withValues(alpha: 0.65), blurRadius: 5)],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isMe(String player) => player == _playerName || _myAliases.contains(player);

  DriverAvatar _avatarFor(String player, [String? avatarId]) {
    if (_isMe(player)) {
      return kDriverAvatars.firstWhere((a) => a.id == _selectedAvatarId, orElse: () => kDriverAvatars.first);
    }
    if (avatarId != null && avatarId.isNotEmpty) {
      return kDriverAvatars.firstWhere((a) => a.id == avatarId, orElse: () => kDriverAvatars[hashString(player) % kDriverAvatars.length]);
    }
    return kDriverAvatars[hashString(player) % kDriverAvatars.length];
  }

  Uint8List? _decodeAvatarBytes(String b64) {
    final cached = _avatarBytesCache[b64];
    if (cached != null) return cached;
    try {
      final bytes = base64Decode(b64);
      if (_avatarBytesCache.length >= 80) {
        _avatarBytesCache.remove(_avatarBytesCache.keys.first);
      }
      _avatarBytesCache[b64] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _avatarCircle(DriverAvatar av, double size, {Color? borderColor, bool allowCustomPhoto = false, String? photoBase64}) {
    final b64 = (photoBase64 != null && photoBase64.isNotEmpty)
        ? photoBase64
        : (allowCustomPhoto ? _avatarPhotoB64 : null);
    final filePath = allowCustomPhoto ? _avatarImagePath : null;
    final hasFilePhoto = filePath != null && filePath.isNotEmpty;
    Widget? imgChild;
    if (b64 != null && b64.isNotEmpty) {
      if (b64.startsWith('http://') || b64.startsWith('https://')) {
        imgChild = ClipOval(
          child: Image.network(
            b64,
            fit: BoxFit.cover,
            width: size,
            height: size,
            errorBuilder: (_, _, _) => Icon(av.icon, size: size * 0.56, color: Colors.white),
          ),
        );
      } else {
        final bytes = _decodeAvatarBytes(b64);
        if (bytes != null) {
          imgChild = ClipOval(child: Image.memory(bytes, fit: BoxFit.cover, width: size, height: size, gaplessPlayback: true));
        }
      }
    } else if (hasFilePhoto) {
      imgChild = ClipOval(
        child: Image.file(
          File(filePath),
          fit: BoxFit.cover,
          width: size,
          height: size,
          errorBuilder: (_, _, _) => Icon(av.icon, size: size * 0.56, color: Colors.white),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: imgChild != null ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [av.c1, av.c2]),
        border: Border.all(color: borderColor ?? const Color(0x66FFFFFF), width: 1.2),
        boxShadow: [BoxShadow(color: av.c1.withValues(alpha: 0.4), blurRadius: 8)],
      ),
      child: imgChild ?? Icon(av.icon, size: size * 0.56, color: Colors.white),
    );
  }

  Future<void> _finalizeAuthSync(
    AuthUser u,
    String carId,
    Map<String, int> localToSync,
    List<String> aliasesSnapshot,
  ) async {
    await _savePrefs();
    if (localToSync.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in localToSync.entries) {
        List<List<double>> ghost = const [];
        final rawGhost = prefs.getString('mr_guest_ghost_${entry.key}');
        if (rawGhost != null && rawGhost.isNotEmpty) {
          try {
            ghost = (jsonDecode(rawGhost) as List)
                .whereType<List>()
                .where((f) => f.every((n) => n is num))
                .map((f) => f.map((n) => (n as num).toDouble()).toList())
                .toList();
          } catch (_) {}
        }
        await ApiService.submitScore(
          trackId: entry.key,
          player: u.username,
          timeMs: entry.value,
          car: carId,
          ghost: ghost,
          avatarId: u.avatarId,
          token: u.token,
          aliases: aliasesSnapshot,
        );
        await prefs.remove('mr_guest_ghost_${entry.key}');
      }
    }
    if (!mounted) return;
    _myAliases
      ..clear()
      ..add(u.username);
    await _savePrefs();
    if (!_isPremium) {
      final syncedPrem = await ApiService.syncPendingPurchase(token: u.token);
      if (syncedPrem && mounted) {
        setState(() => _isPremium = true);
        await _savePrefs();
      }
    }
    if (!mounted) return;
    _loadDailyTop(forceRefresh: localToSync.isNotEmpty);
    if (_tabIndex == 3) _loadLeaderboard(_lbTrackId);
  }

  void _openAuthSheet({int initialMode = 0}) {
    // mode: 0 = login, 1 = register, 2 = forgot, 3 = reset_code
    int mode = initialMode;
    bool loading = false;
    bool showPass = false;
    String? feedback;
    bool feedbackOk = false;
    final emailCtrl = TextEditingController(text: _authEmail ?? '');
    final passCtrl = TextEditingController();
    final userCtrl = TextEditingController(text: _playerName);
    final codeCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> submit() async {
            final cleanEmail = emailCtrl.text.trim();
            final emailValid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(cleanEmail);
            String? validationErr;
            if (mode == 1) {
              final cleanUser = userCtrl.text.trim();
              if (!RegExp(r'^[a-zA-Z0-9]{3,16}$').hasMatch(cleanUser)) {
                validationErr = 'نام کاربری باید فقط ترکیبی از حروف انگلیسی و عدد (۳ تا ۱۶ کاراکتر) باشد.';
              } else if (!emailValid) {
                validationErr = 'لطفاً یک ایمیل معتبر وارد کنید.';
              } else if (passCtrl.text.length < 6) {
                validationErr = 'رمز عبور باید حداقل ۶ کاراکتر باشد.';
              }
            } else if (mode == 0) {
              if (!emailValid) {
                validationErr = 'لطفاً یک ایمیل معتبر وارد کنید.';
              } else if (passCtrl.text.isEmpty) {
                validationErr = 'لطفاً رمز عبور خود را وارد کنید.';
              }
            } else if (mode == 2) {
              if (!emailValid) {
                validationErr = 'لطفاً یک ایمیل معتبر وارد کنید.';
              }
            } else {
              if (!emailValid) {
                validationErr = 'لطفاً یک ایمیل معتبر وارد کنید.';
              } else if (!RegExp(r'^\d{6}$').hasMatch(codeCtrl.text.trim())) {
                validationErr = 'کد بازیابی باید ۶ رقم باشد.';
              } else if (passCtrl.text.length < 6) {
                validationErr = 'رمز عبور جدید باید حداقل ۶ کاراکتر باشد.';
              }
            }
            if (validationErr != null) {
              setSheetState(() {
                loading = false;
                feedback = validationErr;
                feedbackOk = false;
              });
              return;
            }

            setSheetState(() {
              loading = true;
              feedback = null;
            });
            AuthResult res;
            if (mode == 0) {
              res = await ApiService.login(
                email: cleanEmail,
                password: passCtrl.text,
                aliases: _myAliases.toList(),
              );
            } else if (mode == 1) {
              res = await ApiService.register(
                email: cleanEmail,
                password: passCtrl.text,
                username: userCtrl.text.trim(),
                avatarId: _selectedAvatarId,
                selectedCar: _selectedCarId,
                selectedTrail: _selectedTrailId,
                aliases: _myAliases.toList(),
              );
            } else if (mode == 2) {
              res = await ApiService.forgotPassword(email: cleanEmail);
            } else {
              res = await ApiService.resetPassword(
                email: cleanEmail,
                code: codeCtrl.text.trim(),
                newPassword: passCtrl.text,
              );
            }
            if (!mounted) return;
            final shouldClose = res.ok && res.user != null;
            if (ctx.mounted && !shouldClose) {
              setSheetState(() {
                loading = false;
                feedback = res.message;
                feedbackOk = res.ok;
                if (res.ok && mode == 2) {
                  mode = 3;
                  passCtrl.clear();
                } else if (res.ok && mode == 3) {
                  mode = 0;
                  codeCtrl.clear();
                  passCtrl.clear();
                }
              });
            }
            if (res.ok && res.user != null) {
              final u = res.user!;
              final localToSync = Map<String, int>.from(_bestTimes);
              final aliasesSnapshot = _myAliases.toList();
              final validCar = kCarSkins.firstWhere(
                (c) => c.id == u.selectedCar && (!c.isPremiumOnly || u.isPremium),
                orElse: () => kCarSkins.first,
              );
              setState(() {
                _authToken = u.token;
                _authEmail = u.email;
                _isPremium = u.isPremium;
                _isAdminFlag = u.isAdmin;
                _playerName = u.username;
                _nameCtrl.text = u.username;
                _selectedAvatarId = u.avatarId;
                if (mode == 0 || u.avatarPhoto != null) {
                  _avatarPhotoB64 = u.avatarPhoto;
                  _avatarImagePath = null;
                }
                _selectedCarId = validCar.id;
                _syncGarageController();
                final validTrail = kTrailSkins.firstWhere(
                  (t) => t.id == u.selectedTrail && (!t.isPremiumOnly || u.isPremium),
                  orElse: () => kTrailSkins.first,
                );
                _selectedTrailId = validTrail.id;
                for (final e in u.medals.entries) {
                  final prev = _medals[e.key] ?? 0;
                  if (e.value > prev) _medals[e.key] = e.value;
                }
                for (final e in u.bestTimes.entries) {
                  final prev = _bestTimes[e.key];
                  if (prev == null || e.value < prev) _bestTimes[e.key] = e.value;
                }
              });
              if (ctx.mounted) Navigator.pop(ctx);
              unawaited(_finalizeAuthSync(u, validCar.id, localToSync, aliasesSnapshot));
            }
          }

          Widget field(
            TextEditingController c,
            String hint,
            IconData ic, {
            bool obscure = false,
            TextInputType? kb,
            List<TextInputFormatter>? formatters,
            TextInputAction action = TextInputAction.next,
            VoidCallback? onToggleObscure,
            VoidCallback? onSubmitted,
          }) {
            return Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF120824),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x66C084FC)),
              ),
              child: Row(
                children: [
                  Icon(ic, color: const Color(0xFFE879F9), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: c,
                      obscureText: obscure,
                      keyboardType: kb,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      textInputAction: action,
                      onSubmitted: onSubmitted != null ? (_) => onSubmitted() : null,
                      inputFormatters: formatters,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: hint,
                        hintTextDirection: TextDirection.rtl,
                        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                      ),
                    ),
                  ),
                  if (onToggleObscure != null)
                    GestureDetector(
                      onTap: onToggleObscure,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          obscure ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                          color: const Color(0xFFC4B5FD),
                          size: 18,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }

          final titles = ['ورود به حساب', 'ساخت حساب جدید', 'فراموشی رمز عبور', 'ثبت رمز عبور جدید'];
          final subtitles = [
            'رکوردها و حساب پریمیوم خود را بازیابی کنید',
            'حساب بسازید تا پیشرفت و خریدهایتان همیشه محفوظ بماند',
            'کد ۶ رقمی بازیابی به ایمیل شما ارسال می‌شود',
            'کد دریافت‌شده و رمز عبور جدید را وارد کنید',
          ];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF1F0C3B), Color(0xFF0E071B), Color(0xFF07040F)],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                    border: Border(top: BorderSide(color: Color(0xAAF0ABFC), width: 1.8)),
                    boxShadow: [BoxShadow(color: Color(0x55A855F7), blurRadius: 28, offset: Offset(0, -4))],
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 44,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                            ),
                          ),
                          // Holographic Hero Header Card
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: const [
                                BoxShadow(color: Color(0x44E879F9), blurRadius: 20, offset: Offset(0, 4)),
                                BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: Stack(
                                children: [
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topRight,
                                        end: Alignment.bottomLeft,
                                        colors: [Color(0xFF4C1D95), Color(0xFF26104E), Color(0xFF120826)],
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 46,
                                          height: 46,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF7C3AED)],
                                            ),
                                            border: Border.all(color: Colors.white70, width: 1.6),
                                            boxShadow: const [BoxShadow(color: Color(0xAAE879F9), blurRadius: 14)],
                                          ),
                                          child: Icon(
                                            mode == 1
                                                ? Icons.person_add_alt_1_rounded
                                                : (mode >= 2 ? Icons.vpn_key_rounded : Icons.lock_open_rounded),
                                            color: Colors.white,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              ShaderMask(
                                                shaderCallback: (bounds) => const LinearGradient(
                                                  colors: [Color(0xFFFDE047), Colors.white, Color(0xFFE9D5FF)],
                                                ).createShader(bounds),
                                                child: Text(
                                                  titles[mode],
                                                  style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w900),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitles[mode],
                                                style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 10.5, fontWeight: FontWeight.w700),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: NeonGradientBorderPainter(
                                          radius: 22,
                                          strokeWidth: 1.5,
                                          colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (mode == 1) ...[
                            field(
                              userCtrl,
                              'نام کاربری (فقط حروف انگلیسی و عدد)',
                              Icons.person_rounded,
                              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]'))],
                            ),
                            const SizedBox(height: 10),
                          ],
                          field(
                            emailCtrl,
                            'ایمیل (example@gmail.com)',
                            Icons.email_rounded,
                            kb: TextInputType.emailAddress,
                            action: mode == 2 ? TextInputAction.done : TextInputAction.next,
                            onSubmitted: mode == 2 && !loading ? submit : null,
                          ),
                          if (mode == 3) ...[
                            const SizedBox(height: 10),
                            field(codeCtrl, 'کد ۶ رقمی ارسال‌شده به ایمیل', Icons.pin_rounded, kb: TextInputType.number),
                          ],
                          if (mode != 2) ...[
                            const SizedBox(height: 10),
                            field(
                              passCtrl,
                              mode == 3
                                  ? 'رمز عبور جدید (حداقل ۶ کاراکتر)'
                                  : (mode == 1 ? 'رمز عبور (حداقل ۶ کاراکتر)' : 'رمز عبور'),
                              Icons.lock_rounded,
                              obscure: !showPass,
                              action: TextInputAction.done,
                              onToggleObscure: () => setSheetState(() => showPass = !showPass),
                              onSubmitted: !loading ? submit : null,
                            ),
                          ],
                          if (feedback != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: (feedbackOk ? const Color(0xFF34D399) : const Color(0xFFEF4444)).withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: (feedbackOk ? const Color(0xFF34D399) : const Color(0xFFEF4444)).withValues(alpha: 0.5)),
                              ),
                              child: Text(
                                feedback!,
                                style: TextStyle(color: feedbackOk ? const Color(0xFF6EE7B7) : const Color(0xFFFCA5A5), fontSize: 11.5, fontWeight: FontWeight.w700),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          GestureDetector(
                            onTap: loading ? null : submit,
                            child: Container(
                              padding: const EdgeInsets.only(bottom: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4C1D95),
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: const [
                                  BoxShadow(color: Color(0x77E879F9), blurRadius: 18, offset: Offset(0, 4)),
                                  BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
                                ],
                              ),
                              child: Container(
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFFE879F9), Color(0xFFA855F7), Color(0xFF7C3AED)]),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: const Color(0x99FFFFFF), width: 1.1),
                                ),
                                child: loading
                                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                                    : Text(
                                        mode == 0
                                            ? 'ورود به حساب'
                                            : (mode == 1 ? 'ثبت‌نام و ذخیره حساب' : (mode == 2 ? 'ارسال کد بازیابی' : 'تغییر رمز عبور')),
                                        style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w900),
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: mode == 0 ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
                            children: [
                              TextButton(
                                onPressed: loading
                                    ? null
                                    : () => setSheetState(() {
                                          mode = mode == 1 ? 0 : 1;
                                          feedback = null;
                                          codeCtrl.clear();
                                        }),
                                child: Text(
                                  mode == 1 ? 'حساب دارید؟ ورود' : 'حساب ندارید؟ ثبت‌نام',
                                  style: const TextStyle(color: Color(0xFFF0ABFC), fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (mode == 0)
                                TextButton(
                                  onPressed: loading
                                      ? null
                                      : () => setSheetState(() {
                                            mode = 2;
                                            feedback = null;
                                            passCtrl.clear();
                                            codeCtrl.clear();
                                          }),
                                  child: const Text('فراموشی رمز عبور؟', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12, fontWeight: FontWeight.w700)),
                                )
                              else if (mode >= 2)
                                TextButton(
                                  onPressed: loading
                                      ? null
                                      : () => setSheetState(() {
                                            mode = 0;
                                            feedback = null;
                                            passCtrl.clear();
                                            codeCtrl.clear();
                                          }),
                                  child: const Text('بازگشت به ورود', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12, fontWeight: FontWeight.w700)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), () {
        emailCtrl.dispose();
        passCtrl.dispose();
        userCtrl.dispose();
        codeCtrl.dispose();
      });
    });
  }

  Future<bool?> _showNeonConfirmDialog(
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
  }) =>
      showNeonConfirmDialog(
        dlgCtx,
        icon: icon,
        iconColor: iconColor,
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        confirmBg: confirmBg,
        confirmBorder: confirmBorder,
        borderColors: borderColors,
      );

  void _openProfileSheet() {
    _nameCtrl.text = _playerName;
    String? profileError;
    bool savingProfile = false;
    final curCar = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final curAv = _avatarFor(_playerName);
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF1F0C3B), Color(0xFF0E071B), Color(0xFF07040F)],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                    border: Border(top: BorderSide(color: Color(0xAAF0ABFC), width: 1.8)),
                    boxShadow: [BoxShadow(color: Color(0x55A855F7), blurRadius: 28, offset: Offset(0, -4))],
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                      ),
                    ),
                    // Holographic Hero Profile Card
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: const [
                          BoxShadow(color: Color(0x44E879F9), blurRadius: 20, offset: Offset(0, 4)),
                          BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Stack(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topRight,
                                  end: Alignment.bottomLeft,
                                  colors: [Color(0xFF4C1D95), Color(0xFF26104E), Color(0xFF120826)],
                                ),
                              ),
                              child: Row(
                                children: [
                                  _avatarCircle(curAv, 48, borderColor: const Color(0xFFF0ABFC), allowCustomPhoto: true),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Text('پروفایل راننده', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                                            if (_isPremium) ...[
                                              const SizedBox(width: 6),
                                              const Icon(Icons.verified_rounded, color: Color(0xFFE879F9), size: 17),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _authEmail != null ? _authEmail! : 'ماشین فعلی: ${curCar.name}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 11.2, fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: NeonGradientBorderPainter(
                                    radius: 22,
                                    strokeWidth: 1.5,
                                    colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              _uiSound.toggleSfx();
                              setState(() {});
                              setSheetState(() {});
                              _savePrefs(syncRemote: false);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Stack(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topRight,
                                        end: Alignment.bottomLeft,
                                        colors: SoundService.sfxEnabled
                                            ? const [Color(0xFF2E1259), Color(0xFF15082A)]
                                            : const [Color(0xFF1D0D36), Color(0xFF10071F)],
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          SoundService.sfxEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                                          size: 16,
                                          color: SoundService.sfxEnabled ? const Color(0xFFFDE047) : Colors.white54,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          SoundService.sfxEnabled ? 'افکت صوتی: روشن' : 'افکت صوتی: خاموش',
                                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: NeonGradientBorderPainter(
                                          radius: 14,
                                          strokeWidth: 1.25,
                                          colors: SoundService.sfxEnabled
                                              ? const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)]
                                              : const [Color(0x44A855F7), Color(0x44C084FC), Color(0x447C3AED), Color(0x44A855F7)],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              _uiSound.toggleMusic();
                              setState(() {});
                              setSheetState(() {});
                              _savePrefs(syncRemote: false);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Stack(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topRight,
                                        end: Alignment.bottomLeft,
                                        colors: SoundService.musicEnabled
                                            ? const [Color(0xFF2E1259), Color(0xFF15082A)]
                                            : const [Color(0xFF1D0D36), Color(0xFF10071F)],
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          SoundService.musicEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
                                          size: 16,
                                          color: SoundService.musicEnabled ? const Color(0xFFE879F9) : Colors.white54,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          SoundService.musicEnabled ? 'موزیک: روشن' : 'موزیک: خاموش',
                                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: NeonGradientBorderPainter(
                                          radius: 14,
                                          strokeWidth: 1.25,
                                          colors: SoundService.musicEnabled
                                              ? const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)]
                                              : const [Color(0x44A855F7), Color(0x44C084FC), Color(0x447C3AED), Color(0x44A855F7)],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topRight,
                                end: Alignment.bottomLeft,
                                colors: [Color(0xFF2B1055), Color(0xFF15082A)],
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _authToken != null ? Icons.verified_user_rounded : Icons.mail_lock_rounded,
                                  color: _authToken != null ? const Color(0xFF34D399) : const Color(0xFFFDE047),
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _authToken != null
                                        ? 'حساب کاربری متصل است و رکوردها ذخیره می‌شوند'
                                        : 'برای ذخیره رکوردها و پروفایل وارد شوید',
                                    style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  onTap: () async {
                                    if (_authToken != null) {
                                      final confirmLogout = await _showNeonConfirmDialog(
                                        ctx,
                                        icon: Icons.logout_rounded,
                                        iconColor: const Color(0xFFFB7185),
                                        title: 'خروج از حساب؟',
                                        message: 'اطلاعات محلی مهمان روی این دستگاه پاک می‌شود (رکوردهای ثبت‌شده روی حساب شما محفوظ می‌ماند).',
                                        confirmLabel: 'خروج از حساب',
                                      );
                                      if (confirmLogout != true) return;
                                      final newGuestName = 'Racer${100 + Random().nextInt(899)}';
                                final prefs = await SharedPreferences.getInstance();
                                for (final k in prefs.getKeys().toList()) {
                                  if (k.startsWith('mr_bt_') ||
                                      k.startsWith('mr_md_') ||
                                      k.startsWith('mr_rk_') ||
                                      k.startsWith('mr_guest_ghost_') ||
                                      k == 'mr_best_rank' ||
                                      k == 'mr_pending_scores' ||
                                      k == 'mr_pending_bazaar_purchase' ||
                                      k == 'mr_token' ||
                                      k == 'mr_email' ||
                                      k == 'mr_is_premium' ||
                                      k == 'mr_is_admin' ||
                                      k == 'mr_avatar_path' ||
                                      k == 'mr_avatar_photo' ||
                                      k == 'mr_aliases') {
                                    await prefs.remove(k);
                                  }
                                }
                                ApiService.clearUserCaches();
                                if (!mounted) return;
                                setState(() {
                                  _authToken = null;
                                  _authEmail = null;
                                  _isPremium = false;
                                  _isAdminFlag = false;
                                  _editingHangoutItem = null;
                                  _replyToTarget = null;
                                  _highlightedHangoutId = null;
                                  _playerName = newGuestName;
                                  _nameCtrl.text = newGuestName;
                                  _bestTimes.clear();
                                  _medals.clear();
                                  _trackBestRanks.clear();
                                  _bestRank = null;
                                  _avatarPhotoB64 = null;
                                  _avatarImagePath = null;
                                  _selectedAvatarId = 'helmet';
                                  _selectedCarId = kCarSkins.first.id;
                                  _selectedTrailId = 'smoke';
                                  _myAliases
                                    ..clear()
                                    ..add(newGuestName);
                                });
                                _syncGarageController();
                                if (ctx.mounted) setSheetState(() {});
                                await _savePrefs(syncRemote: false);
                                _loadDailyTop(forceRefresh: true);
                              } else {
                                Navigator.pop(ctx);
                                _openAuthSheet();
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: _authToken != null
                                      ? [const Color(0xFF3F3F46), const Color(0xFF27272A)]
                                      : [const Color(0xFF9333EA), const Color(0xFF6D28D9)],
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _authToken != null ? 'خروج' : 'ورود / ثبت‌نام',
                                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: NeonGradientBorderPainter(
                                  radius: 16,
                                  strokeWidth: 1.3,
                                  colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _neonSectionHeader('آواتار پروفایل (یا انتخاب از گالری)'),
                    const SizedBox(height: 8),
                    _holoCard(
                      radius: 16,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(kDriverAvatars.length + 1, (idx) {
                          final hasPhoto = (_avatarPhotoB64 != null && _avatarPhotoB64!.isNotEmpty) ||
                              (_avatarImagePath != null && File(_avatarImagePath!).existsSync());
                          if (idx == 0) {
                            return GestureDetector(
                              onTap: () async {
                                try {
                                  final picked = await ImagePicker().pickImage(
                                    source: ImageSource.gallery,
                                    maxWidth: 128,
                                    maxHeight: 128,
                                    imageQuality: 65,
                                  );
                                  if (picked != null && mounted) {
                                    final bytes = await File(picked.path).readAsBytes();
                                    if (!mounted) return;
                                    if (bytes.length > 88000) {
                                      if (ctx.mounted) {
                                        setSheetState(() => profileError = 'حجم تصویر انتخابی زیاد است؛ لطفاً تصویر دیگری انتخاب کنید');
                                      }
                                      return;
                                    }
                                    setState(() {
                                      _avatarImagePath = picked.path;
                                      _avatarPhotoB64 = base64Encode(bytes);
                                    });
                                    if (ctx.mounted) {
                                      setSheetState(() => profileError = null);
                                    }
                                    _savePrefs();
                                  }
                                } catch (_) {}
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: hasPhoto ? const Color(0xFFA78BFA) : Colors.transparent, width: 2),
                                ),
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: const Color(0xFF23232E),
                                    border: Border.all(color: const Color(0x66A78BFA), width: 1.2),
                                  ),
                                  child: const Icon(Icons.add_photo_alternate_rounded, size: 18, color: Color(0xFFA78BFA)),
                                ),
                              ),
                            );
                          }
                          final av = kDriverAvatars[idx - 1];
                          final sel = !hasPhoto && av.id == _selectedAvatarId;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedAvatarId = av.id;
                                _avatarImagePath = null;
                                _avatarPhotoB64 = null;
                              });
                              setSheetState(() {});
                              _savePrefs();
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: sel ? Colors.white : Colors.transparent, width: 2),
                              ),
                              child: _avatarCircle(av, 36),
                            ),
                          );
                        }),
                      ),
                    ),
                const SizedBox(height: 16),
                _neonSectionHeader('نام راننده (فقط حروف انگلیسی و عدد)'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _holoCard(
                        radius: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SizedBox(
                          height: 44,
                          child: TextField(
                            controller: _nameCtrl,
                            maxLength: 16,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]'))],
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              counterText: '',
                              hintText: 'مثلاً Racer123',
                              hintTextDirection: TextDirection.rtl,
                              hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: savingProfile
                          ? null
                          : () async {
                              final v = _nameCtrl.text.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').trim();
                              if (v.length < 3 || v.length > 16) {
                                setSheetState(() => profileError = 'نام راننده باید بین ۳ تا ۱۶ حرف یا عدد انگلیسی باشد');
                                return;
                              }
                              if (_authToken != null && _authToken!.isNotEmpty) {
                                setSheetState(() {
                                  savingProfile = true;
                                  profileError = null;
                                });
                                final res = await ApiService.syncProfile(
                                  token: _authToken!,
                                  username: v,
                                  avatarId: _selectedAvatarId,
                                  avatarPhoto: _avatarPhotoB64,
                                  selectedCar: _selectedCarId,
                                  selectedTrail: _selectedTrailId,
                                  medals: _medals,
                                  aliases: _myAliases.toList(),
                                );
                                if (!mounted) return;
                                if (!res.ok) {
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      savingProfile = false;
                                      profileError = res.message;
                                    });
                                  }
                                  return;
                                }
                                final confirmedName = res.user?.username ?? v;
                                setState(() {
                                  _playerName = confirmedName;
                                  _nameCtrl.text = confirmedName;
                                });
                                ApiService.clearUserCaches();
                                await _savePrefs(syncRemote: false);
                                _loadDailyTop(forceRefresh: true);
                                if (ctx.mounted) Navigator.pop(ctx);
                                return;
                              }
                              setState(() => _playerName = v);
                              _nameCtrl.text = v;
                              ApiService.clearUserCaches();
                              await _savePrefs(syncRemote: false);
                              _loadDailyTop(forceRefresh: true);
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFE879F9), Color(0xFFA855F7), Color(0xFF7C3AED)]),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0x88FFFFFF), width: 1),
                          boxShadow: const [BoxShadow(color: Color(0x55A855F7), blurRadius: 10)],
                        ),
                        child: savingProfile
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('ذخیره', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                      ),
                    ),
                  ],
                ),
                if (profileError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0x33FB7185),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0x88FB7185)),
                    ),
                    child: Text(
                      profileError!,
                      style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    _profileStatBox('مدال‌ها', '$_totalMedals', const Color(0xFFFBBF24), Icons.star_rounded),
                    const SizedBox(width: 8),
                    _profileStatBox('پیست‌های ثبت‌شده', '${_bestTimes.length} پیست', const Color(0xFF34D399), Icons.flag_rounded),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _podiumStatBox('اول', _trackBestRanks.values.where((r) => r == 1).length, const Color(0xFFFBBF24), '🥇'),
                    const SizedBox(width: 8),
                    _podiumStatBox('دوم', _trackBestRanks.values.where((r) => r == 2).length, const Color(0xFFE2E8F0), '🥈'),
                    const SizedBox(width: 8),
                    _podiumStatBox('سوم', _trackBestRanks.values.where((r) => r == 3).length, const Color(0xFFFB923C), '🥉'),
                  ],
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () {
                    _uiSound.playClick();
                    Navigator.pop(ctx);
                    _openTiersSheet();
                  },
                  child: Builder(
                    builder: (_) {
                      final tier = _driverTier(_totalMedals);
                      return _holoCard(
                        radius: 16,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        borderColors: [const Color(0xFFFDE047), tier.color, const Color(0xFF22D3EE), const Color(0xFFA855F7)],
                        child: Row(
                          children: [
                            Icon(Icons.military_tech_rounded, color: tier.color, size: 22),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'سطح فعلی: ${tier.title}',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                                  ),
                                  Text(
                                    tier.nextTitle != null
                                        ? '${tier.remainingToNext} مدال تا «${tier.nextTitle}» • مشاهده همه سطوح'
                                        : 'بالاترین سطح افتخار • مشاهده همه سطوح',
                                    style: const TextStyle(color: Color(0xFFD8B4FE), fontSize: 10, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_left_rounded, color: Color(0xFFE9D5FF), size: 20),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          Navigator.pop(ctx);
                          _syncGarageController();
                          setState(() => _tabIndex = 2);
                        },
                        child: _holoCard(
                          radius: 14,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          borderColors: const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.directions_car_rounded, size: 17, color: Color(0xFFE879F9)),
                              SizedBox(width: 6),
                              Text('تغییر ماشین', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() => _tabIndex = 3);
                          _loadLeaderboard(_lbTrackId);
                        },
                        child: _holoCard(
                          radius: 14,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          borderColors: const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFE879F9), Color(0xFFFDE047)],
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFFFDE047)),
                              SizedBox(width: 6),
                              Text('جدول رکوردها', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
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
                ),
              ),
                ),
              ),
            );
        },
      ),
    );
  }

  Widget _holoCard({
    double radius = 14,
    EdgeInsetsGeometry? padding,
    List<Color> borderColors = const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
    required Widget child,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            padding: padding,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF2B1055), Color(0xFF15082A)],
              ),
            ),
            child: child,
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: NeonGradientBorderPainter(
                  radius: radius,
                  strokeWidth: 1.3,
                  colors: borderColors,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileStatBox(
    String label,
    String value,
    Color color,
    IconData icon, {
    Color bgColor = const Color(0xFF1A1A1F),
    Color borderColor = const Color(0xFF2C2C2E),
    double radius = 14,
  }) {
    return Expanded(
      child: _holoCard(
        radius: radius,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        borderColors: [const Color(0xFFFDE047), color, const Color(0xFF22D3EE), const Color(0xFFA855F7)],
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(color: Color(0xFFD8B4FE), fontSize: 10, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _podiumStatBox(
    String label,
    int count,
    Color color,
    String emoji, {
    Color? bgColor,
    Color? borderColor,
    double radius = 14,
  }) {
    return Expanded(
      child: _holoCard(
        radius: radius,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        borderColors: [const Color(0xFFFDE047), color, const Color(0xFFE879F9), const Color(0xFFA855F7)],
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 5),
            Text(
              '$label: $count',
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _allHomeTrackIds(String todayId) => <String>{
        todayId,
        getWeeklyConfig().id,
        ...kAlwaysOnModes.map((m) => m.id),
        ...kCampaignStages.map((s) => s.id),
      }.toList();

  void _applyTrackTopsData(Map<String, TrackTopSummary> tops, List<String> allTrackIds, String todayId) {
    for (final id in allTrackIds) {
      final summary = tops[id];
      if (summary != null) {
        _trackTopEntries[id] = summary.top;
        if (id == todayId) _dailyTopEntry = summary.top;
        if (summary.myRank != null) {
          _trackBestRanks[id] = summary.myRank!;
          if (summary.myTimeMs != null) {
            final prev = _bestTimes[id];
            if (prev == null || summary.myTimeMs! < prev) {
              _bestTimes[id] = summary.myTimeMs!;
            }
          }
        } else {
          _trackBestRanks.remove(id);
        }
      } else {
        _trackTopEntries.remove(id);
        if (id == todayId) _dailyTopEntry = null;
        _trackBestRanks.remove(id);
      }
    }
  }

  void _applyTrackTops(Map<String, TrackTopSummary> tops, List<String> allTrackIds, String todayId) {
    setState(() {
      _applyTrackTopsData(tops, allTrackIds, todayId);
    });
  }

  Future<void> _loadStartupBundle() async {
    final todayId = getDailyConfig(0).id;
    final allTrackIds = _allHomeTrackIds(todayId);
    final res = await ApiService.getBootstrap(
      allTrackIds,
      myNames: {_playerName, ..._myAliases}.toList(),
      token: _authToken,
    );
    if (!mounted) return;
    if (res != null) {
      if (res.isPremium != null && res.isPremium != _isPremium) {
        setState(() {
          _isPremium = res.isPremium!;
          final curCarObj = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
          if (curCarObj.isPremiumOnly && !_isPremium) {
            _selectedCarId = kCarSkins.first.id;
            _syncGarageController();
          }
          final curTrailObj = kTrailSkins.firstWhere((t) => t.id == _selectedTrailId, orElse: () => kTrailSkins.first);
          if (curTrailObj.isPremiumOnly && !_isPremium) {
            _selectedTrailId = kTrailSkins.first.id;
          }
        });
        await _savePrefs(syncRemote: false);
      }
      await _applyAppConfigBundle(res.config, res.announcements);
      if (mounted) _applyTrackTops(res.tops, allTrackIds, todayId);
      return;
    }
    // Graceful fallback if bootstrap fails
    _loadAppConfig();
    _loadDailyTop();
  }

  Future<void> _loadDailyTop({bool forceRefresh = false}) async {
    if (forceRefresh) {
      await ApiService.syncPendingScores(token: _authToken, playerName: _playerName);
    }
    final todayId = getDailyConfig(0).id;
    final allTrackIds = _allHomeTrackIds(todayId);

    // Single batch request (prevents triggering server rate-limit/IP ban)
    final tops = await ApiService.getTrackTops(
      allTrackIds,
      myNames: {_playerName, ..._myAliases}.toList(),
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    if (tops != null) {
      _applyTrackTops(tops, allTrackIds, todayId);
      return;
    }

    // Fallback if backend hasn't been updated yet: fetch ONLY today's track (1 request, never 14)
    final res = await ApiService.getLeaderboard(todayId, forceRefresh: forceRefresh);
    if (!mounted || !res.ok) return;
    setState(() {
      if (res.entries.isNotEmpty) {
        final top = res.entries.first;
        _trackTopEntries[todayId] = top;
        _dailyTopEntry = top;
        final myIdx = res.entries.indexWhere((e) => _isMe(e.player));
        if (myIdx >= 0) {
          _trackBestRanks[todayId] = myIdx + 1;
        }
      } else {
        _trackTopEntries.remove(todayId);
        _dailyTopEntry = null;
        _trackBestRanks.remove(todayId);
      }
    });
  }

  Future<void> _loadLeaderboard(String trackId, {bool forceRefresh = false}) async {
    final reqGen = ++_lbReqGen;
    setState(() {
      _lbTrackId = trackId;
      _lbLoading = true;
      _lbError = false;
    });
    await ApiService.syncPendingScores(token: _authToken, playerName: _playerName);
    if (!mounted || reqGen != _lbReqGen || _lbTrackId != trackId) return;
    final res = await ApiService.getLeaderboard(trackId, forceRefresh: forceRefresh);
    if (!mounted || reqGen != _lbReqGen || _lbTrackId != trackId) return;
    setState(() {
      _lbEntries = res.entries;
      _lbError = !res.ok;
      _lbLoading = false;
    });
  }

  void _showRegisterPromptSheet({required String title, required String subtitle}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).padding.bottom + 24),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF211A38), Color(0xFF120E1E)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x88A78BFA), width: 1.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: const Color(0xFF4C1D95), borderRadius: BorderRadius.circular(99)),
              ),
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF6D28D9)]),
                  boxShadow: const [BoxShadow(color: Color(0x667C3AED), blurRadius: 16)],
                ),
                child: const Icon(Icons.verified_user_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, height: 1.5)),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        _openAuthSheet(initialMode: 1);
                      },
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF7C3AED)]),
                          borderRadius: BorderRadius.circular(14),
                          border: const Border(bottom: BorderSide(color: Color(0xFF4C1D95), width: 3.5)),
                          boxShadow: const [BoxShadow(color: Color(0x667C3AED), blurRadius: 14)],
                        ),
                        child: const Text('ساخت حساب / ورود', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.pop(ctx),
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A152C),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0x44A78BFA)),
                        ),
                        child: const Text('بعداً', style: TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w800, fontSize: 13)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startTrack(TrackConfig cfg) {
    _uiSound.playClick();
    if (!cfg.id.startsWith('daily_') && (_authToken == null || _authToken!.isEmpty)) {
      _showRegisterPromptSheet(
        title: 'حساب کاربری برای این پیست',
        subtitle: 'چالش روزانه برای همه آزاد است؛ برای شرکت در سایر پیست‌ها و ثبت رسمی رکوردها، یک حساب رایگان بسازید یا وارد شوید.',
      );
      return;
    }
    if (_isLaunchingRace) return;
    _isLaunchingRace = true;
    bool finishedThisRun = false;
    final car = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    final trail = kTrailSkins.firstWhere((t) => t.id == _selectedTrailId, orElse: () => kTrailSkins.first);
    Navigator.push(
      context,
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => RaceScreen(
          config: cfg,
          playerName: _playerName,
          avatarId: _selectedAvatarId,
          authToken: _authToken,
          aliases: _myAliases.toList(),
          carSkin: car,
          trailSkin: trail,
          personalBestMs: _bestTimes[cfg.id],
          precomputedTrack: _cachedBuildTrack(cfg),
          onFinish: (timeMs, medals) {
            finishedThisRun = true;
            bool medalsChanged = false;
            setState(() {
              final prev = _bestTimes[cfg.id];
              if (prev == null || timeMs < prev) _bestTimes[cfg.id] = timeMs;
              final prevM = _medals[cfg.id] ?? 0;
              if (medals > prevM) {
                _medals[cfg.id] = medals;
                medalsChanged = true;
              }
            });
            _savePrefs(syncRemote: medalsChanged);
          },
          onRank: (rank) {
            setState(() {
              final prevTr = _trackBestRanks[cfg.id];
              if (prevTr == null || rank < prevTr) _trackBestRanks[cfg.id] = rank;
              if (_bestRank == null || rank < _bestRank!) _bestRank = rank;
            });
            _savePrefs(syncRemote: false);
            _loadDailyTop(forceRefresh: true);
          },
        ),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: child,
          );
        },
      ),
    ).then((_) async {
      _isLaunchingRace = false;
      _loadDailyTop();
      if (finishedThisRun && (_authToken == null || _authToken!.isEmpty) && !_promptedAuthAfterRace && mounted) {
        _promptedAuthAfterRace = true;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('mr_prompted_auth', true);
        } catch (_) {}
        if (!mounted) return;
        _showRegisterPromptSheet(
          title: 'رکوردت ثبت شد!',
          subtitle: 'رکورد خفنی زدی ولی باید اکانتت رو بسازی تا اسمت تو جدول بمونه!',
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        textTheme: Theme.of(context).textTheme.apply(fontFamily: 'Peyda'),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
        backgroundColor: const Color(0xFF0A0812),
        body: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _bgCtrl,
                  builder: (_, _) => CustomPaint(painter: RacingBgPainter(_bgCtrl.value)),
                ),
              ),
            ),
            Column(
          children: [
            // Matching Midnight-Plum 3D Top App Header Dock (rounded bottom corners)
            Builder(
              builder: (context) {
                final isCompactHeader = MediaQuery.sizeOf(context).width < 390;
                return Container(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 8,
                left: isCompactHeader ? 10 : 14,
                right: isCompactHeader ? 10 : 14,
                bottom: 10,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0A0714), Color(0xFA1F1736)],
                ),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
                border: Border(bottom: BorderSide(color: Color(0x99C084FC), width: 1.5)),
                boxShadow: [
                  BoxShadow(color: Color(0x4A7C3AED), blurRadius: 24, offset: Offset(0, 5)),
                  BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 2)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Profile Pill with Lv & XP bar (Pro 3D Arcade Bevel)
                  Flexible(
                    child: GestureDetector(
                      onTap: () async {
                        _uiSound.playClick();
                        if (_authToken == null || _authToken!.isEmpty) {
                          final goAuth = await _showNeonConfirmDialog(
                            context,
                            icon: Icons.person_add_alt_1_rounded,
                            iconColor: const Color(0xFFFDE047),
                            title: 'نیاز به ثبت‌نام',
                            message: 'برای دسترسی به پروفایل، تغییر نام و ذخیرهٔ دائمی رکوردها ابتدا باید ثبت‌نام کنید.',
                            cancelLabel: 'انصراف',
                            confirmLabel: 'ثبت‌نام',
                            confirmBg: const Color(0xFF7C3AED),
                            confirmBorder: const Color(0xFFFDE047),
                            borderColors: const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                          );
                          if (goAuth == true && mounted) {
                            _openAuthSheet(initialMode: 1);
                          }
                          return;
                        }
                        _openProfileSheet();
                      },
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        color: const Color(0xFF4C1D95),
                        boxShadow: const [
                          BoxShadow(color: Color(0x70A855F7), blurRadius: 16, offset: Offset(0, 4)),
                          BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                        ],
                      ),
                      padding: const EdgeInsets.only(bottom: 4.5),
                      child: Container(
                        height: 41,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF53288E), Color(0xFF2E1752), Color(0xFF150B29)],
                          ),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: const Color(0xCCF3E8FF), width: 1.45),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: Stack(
                            children: [
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 17,
                                child: Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Color(0x3DFFFFFF), Colors.transparent],
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.fromLTRB(isCompactHeader ? 8 : 11, 2, isCompactHeader ? 4 : 5, 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _avatarCircle(_avatarFor(_playerName), isCompactHeader ? 26 : 30, borderColor: const Color(0xCCC4B5FD), allowCustomPhoto: true),
                                    SizedBox(width: isCompactHeader ? 6 : 8),
                                    Flexible(
                                      child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 96),
                                          child: Text(
                                            _playerName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: Colors.white, fontSize: isCompactHeader ? 11.2 : 12, fontWeight: FontWeight.w900, height: 1.05, shadows: const [Shadow(color: Colors.black54, blurRadius: 3)]),
                                          ),
                                        ),
                                        const SizedBox(height: 1.5),
                                        if (_authToken == null || _authToken!.isEmpty)
                                          GestureDetector(
                                            onTap: () {
                                              _uiSound.playClick();
                                              _openAuthSheet(initialMode: 1);
                                            },
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                              decoration: BoxDecoration(
                                                gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFD97706)]),
                                                borderRadius: BorderRadius.circular(99),
                                              ),
                                              child: const Text(
                                                'ثبت‌نام • ذخیره',
                                                style: TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900),
                                              ),
                                            ),
                                          )
                                        else
                                          Builder(
                                            builder: (_) {
                                              final tier = _driverTier(_totalMedals);
                                              return Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      tier.title,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(color: tier.color, fontSize: isCompactHeader ? 9.0 : 9.5, fontWeight: FontWeight.w900),
                                                    ),
                                                  ),
                                                  SizedBox(width: isCompactHeader ? 4 : 5),
                                                  Container(
                                                    width: isCompactHeader ? 26 : 40,
                                                    height: 4.5,
                                                    decoration: BoxDecoration(
                                                      color: const Color(0x44000000),
                                                      borderRadius: BorderRadius.circular(99),
                                                      border: Border.all(color: const Color(0x22FFFFFF), width: 0.5),
                                                    ),
                                                    child: FractionallySizedBox(
                                                      alignment: Alignment.centerRight,
                                                      widthFactor: tier.progress,
                                                      child: Container(
                                                        decoration: BoxDecoration(
                                                          gradient: LinearGradient(colors: [tier.color, const Color(0xFF7C3AED)]),
                                                          borderRadius: BorderRadius.circular(99),
                                                          boxShadow: [BoxShadow(color: tier.color.withValues(alpha: 0.55), blurRadius: 4)],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                      ],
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
                  ),
                  SizedBox(width: isCompactHeader ? 4 : 6),

                  // Daily Challenge Pill + Premium Crown + News Hub (Pro 3D Arcade Bevel)
                  Row(
                    children: [
                      _DailyChallengePill(
                        playedToday: _bestTimes[getDailyConfig(0).id] != null,
                        onTap: () {
                          _uiSound.playClick();
                          _startTrack(getDailyConfig(0));
                        },
                        onDayChanged: () {
                          if (!mounted) return;
                          setState(() => _lbTrackId = getDailyConfig(0).id);
                          _loadDailyTop(forceRefresh: true);
                          if (_tabIndex == 3) _loadLeaderboard(_lbTrackId);
                        },
                      ),
                      SizedBox(width: isCompactHeader ? 5 : 8),
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          _openPremiumModal();
                        },
                        child: Container(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF92400E),
                            boxShadow: [
                              BoxShadow(color: Color(0x88FBBF24), blurRadius: 18, offset: Offset(0, 4)),
                              BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                            ],
                          ),
                          padding: const EdgeInsets.only(bottom: 4.5),
                          child: Container(
                            width: 41,
                            height: 41,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFD97706)],
                              ),
                              border: Border.all(color: const Color(0xCCF3E8FF), width: 1.45),
                            ),
                            child: Icon(
                              _isPremium ? Icons.verified_rounded : Icons.workspace_premium_rounded,
                              color: const Color(0xFF2E1065),
                              size: 21,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: isCompactHeader ? 5 : 8),
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          _openNewsHubSheet();
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF4C1D95),
                                boxShadow: [
                                  BoxShadow(color: Color(0x88A855F7), blurRadius: 18, offset: Offset(0, 4)),
                                  BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                                ],
                              ),
                              padding: const EdgeInsets.only(bottom: 4.5),
                              child: Container(
                                width: 41,
                                height: 41,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0xFF53288E), Color(0xFF2E1752), Color(0xFF150B29)],
                                  ),
                                  border: Border.all(color: const Color(0xCCF3E8FF), width: 1.45),
                                ),
                                child: ClipOval(
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Positioned(
                                        top: 0,
                                        left: 0,
                                        right: 0,
                                        height: 17,
                                        child: Container(
                                          decoration: const BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [Color(0x3DFFFFFF), Colors.transparent],
                                            ),
                                          ),
                                        ),
                                      ),
                                      Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Transform.translate(
                                            offset: const Offset(0, 1),
                                            child: const Icon(Icons.grid_view_rounded, color: Colors.black45, size: 20),
                                          ),
                                          const Icon(Icons.grid_view_rounded, color: Colors.white, size: 20),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (_hasUnreadAnnouncements || _kAppVersionCode < _appConfig.latestVersionCode)
                              Positioned(
                                top: -1,
                                right: -1,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFB7185),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: const Color(0xFF0A0812), width: 1.8),
                                    boxShadow: const [BoxShadow(color: Color(0xAAFB7185), blurRadius: 8)],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
              },
            ),

            // Body Content with smooth tab transition
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_tabIndex),
                  child: switch (_tabIndex) {
                    0 => _buildDailyTab(),
                    1 => _buildHangoutTab(),
                    2 => _buildGarageTab(),
                    _ => _buildLeaderboardTab(),
                  },
                ),
              ),
            ),

            // Matching Midnight-Plum 3D Bottom Navigation Dock (scrubs smoothly with keyboard height)
            Builder(
              builder: (_) {
                final kbInset = MediaQuery.viewInsetsOf(context).bottom;
                final dockFactor = (1.0 - (kbInset / 90.0)).clamp(0.0, 1.0);
                return ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: dockFactor,
                    child: Opacity(
                      opacity: dockFactor,
                      child: IgnorePointer(
                        ignoring: dockFactor < 0.5,
                        child: Container(
                          padding: EdgeInsets.only(
                            top: 10,
                            left: 12,
                            right: 12,
                            bottom: MediaQuery.of(context).padding.bottom + 8,
                          ),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFA1F1736), Color(0xFF0A0714)],
                            ),
                            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                            border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.5)),
                            boxShadow: [
                              BoxShadow(color: Color(0x4A7C3AED), blurRadius: 24, offset: Offset(0, -5)),
                              BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, -2)),
                            ],
                          ),
                          child: Row(
                            children: [
                              _navTab(0, Icons.calendar_today_rounded, 'روزانه'),
                              const SizedBox(width: 7),
                              _navTab(1, Icons.forum_rounded, 'پاتوق'),
                              const SizedBox(width: 7),
                              _navTab(2, Icons.directions_car_rounded, 'گاراژ'),
                              const SizedBox(width: 7),
                              _navTab(3, Icons.emoji_events_rounded, 'رکوردها'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _navTab(int idx, IconData icon, String label) {
    final active = _tabIndex == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          _uiSound.playClick();
          if (idx == 2) _syncGarageController();
          setState(() => _tabIndex = idx);
          if (idx == 1) _loadHangoutFeed();
          if (idx == 3) _loadLeaderboard(_lbTrackId);
        },
        child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: active ? const Color(0xFF4C1D95) : const Color(0xFF160E28),
              boxShadow: active
                  ? const [
                      BoxShadow(color: Color(0x99A855F7), blurRadius: 20, offset: Offset(0, 4)),
                      BoxShadow(color: Color(0x44C084FC), blurRadius: 10, offset: Offset(0, 2)),
                      BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
                    ]
                  : const [
                      BoxShadow(color: Color(0x337C3AED), blurRadius: 10, offset: Offset(0, 3)),
                      BoxShadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 5)),
                    ],
            ),
            padding: EdgeInsets.only(bottom: active ? 4.5 : 3.5),
            child: Container(
              height: 49,
              decoration: BoxDecoration(
                gradient: active
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFC084FC), Color(0xFF9333EA), Color(0xFF5B21B6)],
                      )
                    : const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF352259), Color(0xFF1E1338), Color(0xFF110A22)],
                      ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active ? const Color(0xCCF3E8FF) : const Color(0x66A78BFA),
                  width: active ? 1.45 : 1.15,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 16,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              active ? const Color(0x44FFFFFF) : const Color(0x16FFFFFF),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedScale(
                          scale: active ? 1.08 : 1.0,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutBack,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (active)
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      colors: [Color(0x55FFFFFF), Colors.transparent],
                                    ),
                                  ),
                                ),
                              Icon(
                                icon,
                                size: 19,
                                color: active ? Colors.white : const Color(0xFFC4B5FD),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: active ? Colors.white : const Color(0xFFCBD5E1),
                            shadows: active ? const [Shadow(color: Colors.black54, blurRadius: 3)] : null,
                          ),
                        ),
                      ],
                    ),
                    if (active)
                      Positioned(
                        bottom: 2.5,
                        child: Container(
                          width: 20,
                          height: 2.5,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3E8FF),
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: const [BoxShadow(color: Colors.white, blurRadius: 6)],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ),
    );
  }

  Widget _buildDailyTab() {
    final todayCfg = getDailyConfig(0);
    const modes = kAlwaysOnModes;
    final topTimeStr = _dailyTopEntry != null ? formatTime(_dailyTopEntry!.timeMs) : '--:--.--';
    final dailyRank = _trackBestRanks[todayCfg.id];
    final rankStr = dailyRank != null ? '#$dailyRank' : '#--';

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final useTrackSlider = h < 595;
        final isTinyH = h < 430;
        final heroH = (h * 0.315).clamp(useTrackSlider ? 152.0 : 170.0, 214.0);
        final gridBody = Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Column(
            children: [
              for (int r = 0; r < modes.length; r += 2) ...[
                if (r > 0) const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _suggestedTrackCard(
                          modes[r],
                          _cachedBuildTrack(modes[r]),
                          _bestTimes[modes[r].id],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: (r + 1 < modes.length)
                            ? _suggestedTrackCard(
                                modes[r + 1],
                                _cachedBuildTrack(modes[r + 1]),
                                _bestTimes[modes[r + 1].id],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
        final sliderPageCount = (modes.length / 2).ceil();
        final sliderBody = ClipRect(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _trackSliderCtrl,
                    clipBehavior: Clip.none,
                    physics: const BouncingScrollPhysics(),
                  itemCount: sliderPageCount,
                  onPageChanged: (i) {
                    if (_trackSliderIdx != i) {
                      setState(() => _trackSliderIdx = i);
                    }
                  },
                  itemBuilder: (_, pageIdx) {
                    final first = pageIdx * 2;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _suggestedTrackCard(
                              modes[first],
                              _cachedBuildTrack(modes[first]),
                              _bestTimes[modes[first].id],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: (first + 1 < modes.length)
                                ? _suggestedTrackCard(
                                    modes[first + 1],
                                    _cachedBuildTrack(modes[first + 1]),
                                    _bestTimes[modes[first + 1].id],
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < sliderPageCount; i++)
                    GestureDetector(
                      onTap: () => _trackSliderCtrl.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 3.5),
                        width: _trackSliderIdx == i ? 22 : 7,
                        height: 5.5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: _trackSliderIdx == i
                              ? const LinearGradient(colors: [Color(0xFFC084FC), Color(0xFF22D3EE)])
                              : null,
                          color: _trackSliderIdx == i ? null : const Color(0x44C4B5FD),
                          boxShadow: _trackSliderIdx == i
                              ? const [BoxShadow(color: Color(0x88C084FC), blurRadius: 6)]
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        );
        final bodyChildren = <Widget>[
          // Hero Neon Supercar Showcase
          SizedBox(
            height: heroH,
            child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset('assets/images/hero_night.jpg', fit: BoxFit.cover),
              ),
              Positioned.fill(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xCC0A0812),
                        Color(0x220A0812),
                        Color(0xEE0A0812),
                      ],
                      stops: [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
              // Title & tagline (Top-Right in RTL)
              Positioned(
                top: 8,
                right: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: const TextSpan(
                        children: [
                          TextSpan(
                            text: 'Apex ',
                            style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
                          ),
                          TextSpan(
                            text: 'Rush',
                            style: TextStyle(color: Color(0xFFC084FC), fontSize: 28, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<int>(
                      initialData: 0,
                      stream: Stream.periodic(const Duration(seconds: 5), (i) => i + 1),
                      builder: (context, snap) {
                        const taglines = [
                          'مسابقه بده • رکورد بزن • پیشرفت کن',
                          'آینه‌تو تنظیم کن؛ شاید پیدام کنی.',
                          'یه پیچ تا فراموش کردنت فاصله دارم.',
                          'آخرین چیزی که می‌بینی، چراغ عقب منه.',
                          'تایم منو بزن، بعد بیا از سرعت حرف بزن.',
                          'صدای اگزوزم از خط پایان هم رد شده.',
                        ];
                        final idx = (snap.data ?? 0) % taglines.length;
                        return ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.62),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 450),
                            switchInCurve: Curves.easeOut,
                            switchOutCurve: Curves.easeIn,
                            layoutBuilder: (cur, prev) => Stack(
                              alignment: AlignmentDirectional.centerStart,
                              children: [...prev, ?cur],
                            ),
                            child: Text(
                              taglines[idx],
                              key: ValueKey(idx),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xBBE2E8F0), fontSize: 10.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              // Floating Record & Rank Pills (Left in RTL)
              Positioned(
                left: 14,
                bottom: 22,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _heroRecordHolderPill(topTimeStr, _dailyTopEntry),
                    const SizedBox(height: 6),
                    _heroStatPill('رتبه چالش روزانه', rankStr, Icons.bar_chart_rounded, const Color(0xFFC084FC)),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Skewed Parallelogram 3D Glowing CTA Button
        Transform.translate(
          offset: const Offset(0, -14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.skewX(-0.22),
              child: _Press3DCard(
                lipColor: const Color(0xFF3B0764),
                accentColor: const Color(0xFFA855F7),
                radius: 16,
                glowAlpha: 0.80,
                onTap: () => _startTrack(todayCfg),
                child: Container(
                  height: 50,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFC084FC), Color(0xFF9333EA), Color(0xFF5B21B6)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xCCF3E8FF), width: 1.45),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 18,
                                child: Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Color(0x44FFFFFF), Colors.transparent],
                                    ),
                                  ),
                                ),
                              ),
                              Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.skewX(0.22),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.sports_score_rounded, color: Colors.white, size: 23),
                                    SizedBox(width: 8),
                                    Text('شروع مسابقه', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17.5, shadows: [Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2))])),
                                    SizedBox(width: 6),
                                    Icon(Icons.chevron_right_rounded, color: Colors.white, size: 23),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),

        // 3 Quick-Action Glass Cards Row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: StreamBuilder<int>(
                  stream: Stream.periodic(const Duration(seconds: 30), (i) => i),
                  builder: (_, _) => _quickActionCard(
                    icon: Icons.calendar_month_rounded,
                    iconColor: const Color(0xFF818CF8),
                    title: 'چالش روزانه',
                    subtitle: _dailyRemainingLabel(),
                    subtitleIcon: Icons.timer_outlined,
                    onTap: () => _startTrack(todayCfg),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StreamBuilder<int>(
                  stream: Stream.periodic(const Duration(seconds: 30), (i) => i),
                  builder: (_, _) => _quickActionCard(
                    icon: Icons.emoji_events_rounded,
                    iconColor: const Color(0xFFFBBF24),
                    title: 'چالش هفتگی',
                    subtitle: _weeklyRemainingLabel(),
                    subtitleIcon: Icons.timer_outlined,
                    onTap: () => _startTrack(getWeeklyConfig()),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quickActionCard(
                  icon: Icons.flag_rounded,
                  iconColor: const Color(0xFFA855F7),
                  title: 'مراحل کمپین',
                  subtitle: '${kCampaignStages.length} پیست مسابقه‌ای',
                  subtitleIcon: Icons.route_rounded,
                  onTap: _openCampaignSheet,
                ),
              ),
            ],
          ),
        ),

        // Faded Neon Divider between Quick Actions & Tracks
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          child: Container(
            height: 1.5,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  Color(0x55A78BFA),
                  Color(0xAAC084FC),
                  Color(0x55A78BFA),
                  Colors.transparent,
                ],
                stops: [0.0, 0.22, 0.5, 0.78, 1.0],
              ),
            ),
          ),
        ),

        // 2x2 Track Cards Grid on tall screens; sleek horizontal slider on compact-height screens
        if (useTrackSlider)
          if (isTinyH)
            SizedBox(height: 148, child: sliderBody)
          else
            Expanded(child: sliderBody)
        else
          Expanded(child: gridBody),
        ];
        return isTinyH
            ? SingleChildScrollView(child: Column(children: bodyChildren))
            : Column(children: bodyChildren);
      },
    );
  }

  Widget _heroRecordHolderPill(String timeStr, LeaderboardEntry? entry) {
    final holderName = entry?.player ?? 'رکورددار امروز';
    final holderAv = entry != null ? _avatarFor(entry.player, entry.avatarId) : kDriverAvatars.first;
    const accent = Color(0xFFFBBF24);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: Color.lerp(accent, const Color(0xFF0A0812), 0.78),
        boxShadow: const [
          BoxShadow(color: Color(0x2AFBBF24), blurRadius: 10, offset: Offset(0, 3)),
          BoxShadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 5)),
        ],
      ),
      padding: const EdgeInsets.only(bottom: 3.5),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(const Color(0xE0231B36), accent, 0.10)!,
              const Color(0xE0130F21),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x77FBBF24), width: 1.1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _avatarCircle(holderAv, 24, borderColor: accent, allowCustomPhoto: entry != null && _isMe(entry.player), photoBase64: entry?.avatarPhoto),
            const SizedBox(width: 7),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.emoji_events_rounded, color: accent, size: 11),
                    const SizedBox(width: 3),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 88),
                      child: Text(
                        holderName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 9.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                Text(
                  timeStr,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroStatPill(String label, String value, IconData icon, Color color) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        color: Color.lerp(color, const Color(0xFF0A0812), 0.78),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 3)),
          const BoxShadow(color: Colors.black87, blurRadius: 7, offset: Offset(0, 4)),
        ],
      ),
      padding: const EdgeInsets.only(bottom: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(const Color(0xE0231B36), color, 0.10)!,
              const Color(0xE0130F21),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.48), width: 1.1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 15),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5, fontWeight: FontWeight.w700)),
                Text(
                  value,
                  style: TextStyle(
                    color: color == const Color(0xFFFBBF24) ? Colors.white : color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatRemainingDuration(Duration diff) {
    if (diff.isNegative) return 'در حال نوسازی...';
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final mins = diff.inMinutes % 60;
    if (days > 0) return '$days روز و $hours ساعت';
    if (hours > 0) return '$hours ساعت و $mins دقیقه';
    if (mins > 0) return '$mins دقیقه مانده';
    return 'کمتر از ۱ دقیقه';
  }

  String _dailyRemainingLabel() {
    final now = tehranNow();
    final nextMidnight = DateTime.utc(now.year, now.month, now.day + 1);
    return _formatRemainingDuration(nextMidnight.difference(now));
  }

  String _weeklyRemainingLabel() {
    final now = tehranNow();
    final today = DateTime.utc(now.year, now.month, now.day);
    final diffDays = today.difference(DateTime.utc(2026, 1, 1)).inDays;
    final weekIdx = diffDays < 0 ? 0 : (diffDays ~/ 7);
    final nextReset = DateTime.utc(2026, 1, 1).add(Duration(days: (weekIdx + 1) * 7));
    return _formatRemainingDuration(nextReset.difference(now));
  }

  Widget _quickActionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    IconData? subtitleIcon,
    String? badge,
    required VoidCallback onTap,
  }) {
    return _QuickActionArcadeCard(
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      subtitleIcon: subtitleIcon,
      badge: badge,
      pulseAnim: _bgCtrl,
      onTap: onTap,
    );
  }

  Widget _trackTopPill(String label, Color col, {IconData? icon}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xB80E091C),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: col.withValues(alpha: 0.42), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                Icon(icon, size: 11, color: col)
              else
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: col,
                    boxShadow: [BoxShadow(color: col.withValues(alpha: 0.7), blurRadius: 4)],
                  ),
                ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _floatingMinimap(BuiltTrack built, Color envCol) {
    return Container(
      width: 54,
      height: 38,
      padding: const EdgeInsets.all(4),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [Color(0x55080512), Color(0x22080512), Colors.transparent],
          stops: [0.0, 0.65, 1.0],
        ),
      ),
      child: AnimatedBuilder(
        animation: _bgCtrl,
        builder: (_, _) => CustomPaint(
          painter: TrackPreviewPainter(built, strokeColor: envCol, tracePhase: _bgCtrl.value),
        ),
      ),
    );
  }

  Widget _suggestedTrackCard(TrackConfig cfg, BuiltTrack built, int? bestMs) {
    const envCol = Color(0xFFA855F7);
    final topEntry = _trackTopEntries[cfg.id];
    final cardAccent = envCol;
    final lipCol = Color.lerp(cardAccent, const Color(0xFF0A0812), 0.56)!;
    final imgAsset = cfg.id.startsWith('weekly')
        ? 'assets/images/track_weekly.jpg'
        : (cfg.id == 'drift_arena'
            ? 'assets/images/track_drift.jpg'
            : (cfg.id == 'always_gp'
                ? 'assets/images/track_gp.jpg'
                : (cfg.id == 'always_turbo' ? 'assets/images/track_turbo.jpg' : 'assets/images/track_neon.jpg')));
    return _Press3DCard(
      lipColor: lipCol,
      accentColor: cardAccent,
      radius: 20,
      onTap: () => _startTrack(cfg),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardAccent.withValues(alpha: 0.78), width: 1.45),
        ),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(16.5),
            child: Stack(
              children: [
                Positioned.fill(
                  child: cfg.id == 'drift_arena'
                      ? Image.asset(
                          imgAsset,
                          fit: BoxFit.cover,
                          color: const Color(0x997C3AED),
                          colorBlendMode: BlendMode.color,
                        )
                      : Image.asset(imgAsset, fit: BoxFit.cover),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x662D1654), Color(0x2E180B30), Color(0xF50B0814)],
                        stops: [0.0, 0.38, 1.0],
                      ),
                    ),
                  ),
                ),
                // Top glossy 3D highlight rim
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 22,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x45E9D5FF), Colors.transparent],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: _floatingMinimap(built, const Color(0xFFC084FC).withValues(alpha: 0.78)),
                ),
                if (!cfg.id.startsWith('daily_') && (_authToken == null || _authToken!.isEmpty))
                  Positioned(
                    top: 8,
                    left: 8,
                    child: _trackTopPill('نیاز به حساب', const Color(0xFFA855F7), icon: Icons.lock_outline_rounded),
                  )
                else
                  Positioned(
                    top: 9,
                    left: 9,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: Colors.white.withValues(alpha: 0.12),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 15,
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(9, 24, 9, 8),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Color(0xF50B0714),
                          Color(0xCC0B0714),
                          Color(0x550B0714),
                          Colors.transparent,
                        ],
                        stops: [0.0, 0.46, 0.78, 1.0],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          cfg.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Global Best Record Pill
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0x1FFBBF24),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.emoji_events_rounded, size: 10, color: Color(0xFFFBBF24)),
                                  const SizedBox(width: 3),
                                  Text(
                                    topEntry != null ? formatTime(topEntry.timeMs) : '--:--.--',
                                    style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 9, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()]),
                                  ),
                                ],
                              ),
                            ),
                            // User Best Record Pill
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                              decoration: BoxDecoration(
                                color: bestMs != null ? const Color(0x2234D399) : const Color(0x14FFFFFF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_rounded, size: 10, color: bestMs != null ? const Color(0xFF34D399) : const Color(0xFF94A3B8)),
                                  const SizedBox(width: 2.5),
                                  Text(
                                    bestMs != null ? formatTime(bestMs) : '--:--.--',
                                    style: TextStyle(
                                      color: bestMs != null ? const Color(0xFF34D399) : const Color(0xFFCBD5E1),
                                      fontSize: 9,
                                      fontWeight: FontWeight.w900,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ),
    );
  }

  void _openCampaignSheet() {
    _uiSound.playClick();
    final pageCtrl = PageController(viewportFraction: 0.76);
    int curIdx = 0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final st = kCampaignStages[curIdx];
          final idxStr = (curIdx + 1).toString().padLeft(2, '0');
          final totalStr = kCampaignStages.length.toString().padLeft(2, '0');

          return Directionality(
            textDirection: TextDirection.rtl,
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.58,
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).padding.bottom + 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF21143B), Color(0xFF100A1E)],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.5)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.flag_rounded, color: Color(0xFFC084FC), size: 20),
                        const SizedBox(width: 8),
                        const Text(
                          'مراحل کمپین',
                          style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(width: 10),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text.rich(
                            TextSpan(
                              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                              children: [
                                TextSpan(
                                  text: idxStr,
                                  style: const TextStyle(color: Color(0xFFC084FC), fontSize: 15, fontWeight: FontWeight.w900),
                                ),
                                TextSpan(
                                  text: ' / $totalStr',
                                  style: const TextStyle(color: Color(0x77C4B5FD), fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            Navigator.pop(ctx);
                            final pool = [...kAlwaysOnModes, ...kCampaignStages];
                            _startTrack(pool[Random().nextInt(pool.length)]);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0x66160E29),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0x55A855F7)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shuffle_rounded, color: Color(0xFFD8B4FE), size: 15),
                                SizedBox(width: 5),
                                Text('پیست تصادفی', style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 11, fontWeight: FontWeight.w800)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: pageCtrl,
                      itemCount: kCampaignStages.length,
                      physics: const BouncingScrollPhysics(),
                      onPageChanged: (i) {
                        _uiSound.playClick();
                        setSheetState(() => curIdx = i);
                      },
                      itemBuilder: (_, i) {
                        final stage = kCampaignStages[i];
                        final built = _cachedBuildTrack(stage);
                        return AnimatedBuilder(
                          animation: pageCtrl,
                          builder: (context, child) {
                            double pageOffset = (i - curIdx).toDouble();
                            if (pageCtrl.position.haveDimensions) {
                              pageOffset = (pageCtrl.page ?? curIdx.toDouble()) - i;
                            }
                            final dist = pageOffset.abs().clamp(0.0, 1.0);
                            final scale = 1.0 - dist * 0.12;
                            final opacity = 1.0 - dist * 0.42;
                            return Transform.scale(
                              scale: scale,
                              child: Opacity(opacity: opacity, child: child),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                            child: _stageCard(
                              stage,
                              built,
                              _bestTimes[stage.id],
                              true,
                              onTap: () {
                                Navigator.pop(ctx);
                                _startTrack(stage);
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(kCampaignStages.length, (i) {
                      final active = i == curIdx;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: active ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: active ? const Color(0xFFC084FC) : const Color(0x44C4B5FD),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _startTrack(st);
                        },
                        icon: const Icon(Icons.sports_score_rounded, size: 19),
                        label: Text(
                          'شروع «${st.title}»',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), pageCtrl.dispose);
    });
  }

  Future<void> _loadHangoutFeed({bool silent = false, bool incremental = true}) async {
    if (_hangoutFetchInFlight) {
      if (silent) _pendingHangoutRefresh = true;
      return;
    }
    _hangoutFetchInFlight = true;
    try {
      if (!silent) {
        setState(() {
          _hangoutLoading = true;
          _hangoutError = false;
        });
      }
      int sinceId = 0;
      if (incremental && _hangoutItems.isNotEmpty) {
        for (final item in _hangoutItems) {
          if (item.id > sinceId) sinceId = item.id;
        }
      }
      final res = await ApiService.getHangoutFeed(sinceId: sinceId);
      if (!mounted) return;
      setState(() {
        _hangoutLoading = false;
        if (res != null) {
          final pendingOptimistic = _hangoutItems
              .where((old) => old.id < 0 && _hangoutInFlightOptimisticIds.contains(old.id))
              .toList();
          if (sinceId > 0) {
            final merged = <int, HangoutItem>{
              for (final old in _hangoutItems)
                if (old.id > 0) old.id: old,
            };
            for (final item in res.items) {
              merged[item.id] = item;
            }
            final sorted = merged.values.toList()
              ..sort((a, b) => b.id.compareTo(a.id));
            final trimmed = sorted.length > 50 ? sorted.sublist(0, 50) : sorted;
            _hangoutItems = [...pendingOptimistic, ...trimmed];
            _hangoutAvatars = {..._hangoutAvatars, ...res.avatars};
          } else {
            _hangoutItems = [...pendingOptimistic, ...res.items];
            _hangoutAvatars = res.avatars;
          }
          final activeIds = _hangoutItems.map((e) => e.id).toSet();
          _hangoutItemKeys.removeWhere((id, _) => !activeIds.contains(id));
          _hangoutError = false;
        } else if (!silent) {
          _hangoutError = true;
        }
      });
    } finally {
      _hangoutFetchInFlight = false;
      if (_pendingHangoutRefresh && mounted) {
        _pendingHangoutRefresh = false;
        unawaited(_loadHangoutFeed(silent: true));
      }
    }
  }

  Future<void> _sendHangoutMessage({int msgCode = 0, String? text}) async {
    if (_authToken == null || _authToken!.isEmpty) {
      _openAuthSheet(initialMode: 1);
      return;
    }
    if (_hangoutSending) return;
    final cleanText = text?.trim() ?? '';
    if (cleanText.isEmpty && msgCode <= 0) return;

    if (_editingHangoutItem != null) {
      final editing = _editingHangoutItem!;
      if (cleanText.isEmpty) return;
      _uiSound.playClick();
      _hangoutCtrl.clear();
      final oldItems = List<HangoutItem>.from(_hangoutItems);
      setState(() {
        _hangoutSending = true;
        _editingHangoutItem = null;
        _hangoutItems = _hangoutItems
            .map((x) => x.id == editing.id
                ? HangoutItem(
                    id: x.id,
                    player: x.player,
                    kind: x.kind,
                    msgCode: 0,
                    message: cleanText,
                    replyTo: x.replyTo,
                    replyToId: x.replyToId,
                    replySnippet: x.replySnippet,
                    meta: x.meta,
                    ts: x.ts,
                    driverTier: x.driverTier,
                    avatarId: x.avatarId,
                    isPremium: x.isPremium,
                    isEdited: true,
                  )
                : x)
            .toList();
      });
      final ok = await ApiService.editHangoutMessage(
        id: editing.id,
        player: _playerName,
        token: _authToken ?? '',
        message: cleanText,
      );
      if (!mounted) return;
      setState(() => _hangoutSending = false);
      if (ok) {
        _loadHangoutFeed(silent: true, incremental: false);
      } else {
        setState(() => _hangoutItems = oldItems);
        _showFloatingSnack('ویرایش پیام ناموفق بود', bg: const Color(0xFF9F1239));
      }
      return;
    }

    final now = DateTime.now();
    final cooldownSec = _isPremium ? 2 : 5;
    if (_lastHangoutPostAt != null && now.difference(_lastHangoutPostAt!).inSeconds < cooldownSec) {
      final rem = cooldownSec - now.difference(_lastHangoutPostAt!).inSeconds;
      _showFloatingSnack('لطفاً $rem ثانیه صبر کنید');
      return;
    }
    _uiSound.playClick();
    final replyTarget = _replyToTarget;
    if (cleanText.isNotEmpty) _hangoutCtrl.clear();
    final optimistic = HangoutItem(
      id: -DateTime.now().millisecondsSinceEpoch,
      player: _playerName,
      kind: 'chat',
      msgCode: msgCode,
      message: cleanText.isNotEmpty ? cleanText : null,
      replyTo: replyTarget?.player,
      replyToId: replyTarget?.id,
      replySnippet: replyTarget?.snippet,
      meta: null,
      ts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      driverTier: _driverTier(_totalMedals).title,
      avatarId: _selectedAvatarId,
    );
    _hangoutInFlightOptimisticIds.add(optimistic.id);
    final sendingToken = _authToken;
    setState(() {
      _hangoutSending = true;
      _replyToTarget = null;
      _hangoutItems = [optimistic, ..._hangoutItems];
    });
    final res = await ApiService.postHangoutMessage(
      player: _playerName,
      token: sendingToken ?? '',
      msgCode: msgCode,
      message: cleanText.isNotEmpty ? cleanText : null,
      replyTo: replyTarget?.player,
      replyToId: replyTarget?.id,
      replySnippet: replyTarget?.snippet,
    );
    _hangoutInFlightOptimisticIds.remove(optimistic.id);
    if (!mounted) return;
    setState(() => _hangoutSending = false);
    if (res.ok) {
      _lastHangoutPostAt = DateTime.now();
      if (res.id != null && res.id! > 0) {
        setState(() {
          final idx = _hangoutItems.indexWhere((x) => x.id == optimistic.id);
          if (idx >= 0) {
            final cur = _hangoutItems[idx];
            _hangoutItems[idx] = HangoutItem(
              id: res.id!,
              player: cur.player,
              kind: cur.kind,
              msgCode: cur.msgCode,
              message: cur.message,
              replyTo: cur.replyTo,
              replyToId: cur.replyToId,
              replySnippet: cur.replySnippet,
              meta: cur.meta,
              ts: cur.ts,
              driverTier: cur.driverTier,
              avatarId: cur.avatarId,
              isEdited: cur.isEdited,
              isPremium: cur.isPremium,
            );
          }
        });
      }
      _loadHangoutFeed(silent: true);
    } else {
      setState(() => _hangoutItems.removeWhere((x) => x.id == optimistic.id));
      if (cleanText.isNotEmpty && _authToken == sendingToken && _hangoutCtrl.text.isEmpty) {
        _hangoutCtrl.text = cleanText;
      }
      if (res.error == 'device_banned' || res.error == 'account_banned') {
        _showBanCountdownDialog(
          message: res.message ?? 'شما به دلیل نقض قوانین از چت محروم شده‌اید.',
          remainingSeconds: res.remainingSeconds ?? 0,
          isDeviceBan: res.error == 'device_banned',
        );
      } else {
        _showFloatingSnack(
          res.error == 'cooldown'
              ? 'هر ${_isPremium ? 2 : 5} ثانیه یک پیام می‌توانید بفرستید'
              : res.error == 'unauthorized'
                  ? 'نشست شما منقضی شده؛ یک بار خارج و دوباره وارد حساب شوید'
                  : 'ارسال پیام ناموفق بود (${res.error ?? "خطا"})',
          bg: res.error == 'cooldown' ? const Color(0xFF4C1D95) : const Color(0xFF9F1239),
        );
      }
    }
  }

  void _showBanCountdownDialog({
    required String message,
    required int remainingSeconds,
    required bool isDeviceBan,
  }) {
    int rem = remainingSeconds;
    Timer? ticker;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          ticker ??= (rem > 0
              ? Timer.periodic(const Duration(seconds: 1), (t) {
                  if (!ctx.mounted) {
                    t.cancel();
                    return;
                  }
                  if (rem > 0) {
                    setDlgState(() => rem--);
                  } else {
                    t.cancel();
                  }
                })
              : null);
          String fmt(int s) {
            if (s <= 0) return '00:00:00';
            final d = s ~/ 86400;
            final h = ((s % 86400) ~/ 3600).toString().padLeft(2, '0');
            final m = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
            final sec = (s % 60).toString().padLeft(2, '0');
            return d > 0 ? '$d روز  $h:$m:$sec' : '$h:$m:$sec';
          }
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(horizontal: 26),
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
                                colors: [const Color(0xFFFBBF24).withValues(alpha: 0.30), const Color(0xFFFBBF24).withValues(alpha: 0.08)],
                              ),
                              border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.7), width: 1.5),
                              boxShadow: [BoxShadow(color: const Color(0xFFFBBF24).withValues(alpha: 0.32), blurRadius: 16)],
                            ),
                            child: Icon(
                              isDeviceBan ? Icons.phonelink_lock_rounded : Icons.timer_off_rounded,
                              color: const Color(0xFFFBBF24),
                              size: 27,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            isDeviceBan ? 'محرومیت دستگاه از چت' : 'شما از چت محروم شده‌اید',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            message,
                            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, height: 1.6),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B0814),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  remainingSeconds > 0 ? 'زمان باقی‌مانده تا رفع محرومیت' : 'نوع محرومیت',
                                  style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  remainingSeconds > 0 ? fmt(rem) : '⛔ دائمی',
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    color: Color(0xFFFBBF24),
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 44,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Color(0xCCFBBF24), width: 1.25),
                                backgroundColor: const Color(0x33F59E0B),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () {
                                ticker?.cancel();
                                Navigator.of(ctx).pop();
                              },
                              child: const Center(
                                child: Text('متوجه شدم', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                              ),
                            ),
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
                            colors: const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFFB7185), Color(0xFFA855F7)],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => ticker?.cancel());
  }

  String _hangoutBodyText(HangoutItem item) {
    final customMsg = item.message?.trim() ?? '';
    if (customMsg.isNotEmpty) return customMsg;
    final preset = _kHangoutPresets.firstWhere(
      (p) => p.code == item.msgCode,
      orElse: () => _kHangoutPresets.first,
    );
    return '${preset.emoji} ${preset.text}';
  }

  void _setReplyTarget(HangoutItem item) {
    if (_authToken == null || _authToken!.trim().isEmpty) {
      _showRegisterPromptSheet(
        title: 'پاسخ در پاتوق',
        subtitle: 'برای ارسال پیام و پاسخ به دیگران ابتدا وارد حساب کاربری شوید.',
      );
      return;
    }
    final raw = _hangoutBodyText(item).replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = raw.runes;
    final snippet = runes.length > 70 ? '${String.fromCharCodes(runes.take(70))}...' : raw;
    setState(() {
      _editingHangoutItem = null;
      _replyToTarget = (id: item.id, player: item.player, snippet: snippet);
    });
    _hangoutFocus.requestFocus();
  }

  Future<void> _jumpToHangoutMessage(int? targetId) async {
    if (targetId == null || targetId <= 0) {
      _showFloatingSnack('پیام اصلی در دسترس نیست');
      return;
    }
    final idx = _hangoutItems.indexWhere((x) => x.id == targetId);
    if (idx < 0) {
      _showFloatingSnack('پیام اصلی حذف شده یا قدیمی‌تر از ۵۰ پیام اخیر است');
      return;
    }
    _uiSound.playClick();
    final key = _hangoutItemKeys[targetId];
    if (key?.currentContext != null) {
      await Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
    } else if (_hangoutScrollCtrl.hasClients) {
      final maxExt = _hangoutScrollCtrl.position.maxScrollExtent;
      final est = (idx * 86.0).clamp(0.0, maxExt);
      await _hangoutScrollCtrl.animateTo(est, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _hangoutItemKeys[targetId]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, alignment: 0.5);
        }
      });
    }
    if (!mounted) return;
    setState(() => _highlightedHangoutId = targetId);
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && _highlightedHangoutId == targetId) {
        setState(() => _highlightedHangoutId = null);
      }
    });
  }

  Future<void> _deleteHangoutItem(HangoutItem item) async {
    if (item.id <= 0) return;
    _uiSound.playClick();
    final oldItems = List<HangoutItem>.from(_hangoutItems);
    setState(() {
      _hangoutItems.removeWhere((x) => x.id == item.id);
      if (_editingHangoutItem?.id == item.id) {
        _editingHangoutItem = null;
        _hangoutCtrl.clear();
      }
    });
    final ok = await ApiService.deleteHangoutMessage(
      id: item.id,
      player: _playerName,
      token: _authToken ?? '',
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _hangoutItems = oldItems);
      _showFloatingSnack('حذف پیام ناموفق بود', bg: const Color(0xFF9F1239));
    }
  }

  bool get _isAdmin => (_authToken?.isNotEmpty ?? false) && _isAdminFlag;

  void _openHangoutMessageActions(HangoutItem item, bool isMe, String bodyText) {
    if (item.kind != 'chat') return;
    _uiSound.playClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).padding.bottom + 14),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF21143B), Color(0xFF100A1E)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.reply_rounded, color: Color(0xFFC084FC)),
                title: Text('پاسخ به ${item.player}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                onTap: () {
                  Navigator.pop(ctx);
                  _setReplyTarget(item);
                },
              ),
              if (isMe && item.id > 0) ...[
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.edit_rounded, color: Color(0xFF38BDF8)),
                  title: const Text('ویرایش پیام', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _replyToTarget = null;
                      _editingHangoutItem = item;
                      _hangoutCtrl.text = bodyText;
                      _hangoutCtrl.selection = TextSelection.fromPosition(TextPosition(offset: bodyText.length));
                    });
                    _hangoutFocus.requestFocus();
                  },
                ),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFB7185)),
                  title: const Text('حذف پیام', style: TextStyle(color: Color(0xFFFB7185), fontWeight: FontWeight.w800, fontSize: 13.5)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final ok = await _showNeonConfirmDialog(
                      context,
                      icon: Icons.delete_outline_rounded,
                      iconColor: const Color(0xFFFB7185),
                      title: 'حذف پیام؟',
                      message: 'این پیام به‌صورت کامل برای همهٔ کاربران حذف می‌شود.',
                      confirmLabel: 'حذف پیام',
                    );
                    if (ok == true) _deleteHangoutItem(item);
                  },
                ),
              ],
              if (_isAdmin && !isMe) ...[
                const Divider(color: Color(0x33C084FC), height: 18),
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('🛡️ ابزار مدیریت ادمین', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
                if (item.id > 0)
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: const Icon(Icons.delete_sweep_rounded, color: Color(0xFFFB7185)),
                    title: const Text('حذف پیام کاربر (ادمین)', style: TextStyle(color: Color(0xFFFB7185), fontWeight: FontWeight.w800, fontSize: 13.5)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _adminDeleteHangout(item);
                    },
                  ),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.timer_off_rounded, color: Color(0xFFFBBF24)),
                  title: Text('محرومیت از چت (${item.player})', style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w800, fontSize: 13.5)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAdminModerationDialog(targetPlayer: item.player, isDeviceBan: false);
                  },
                ),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.phonelink_lock_rounded, color: Color(0xFFEF4444)),
                  title: Text('بن ریشه‌ای دستگاه (${item.player})', style: const TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.w800, fontSize: 13.5)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAdminModerationDialog(targetPlayer: item.player, isDeviceBan: true);
                  },
                ),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.lock_open_rounded, color: Color(0xFF34D399)),
                  title: Text('رفع محرومیت (${item.player})', style: const TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.w800, fontSize: 13.5)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res = await ApiService.adminUnbanUser(token: _authToken ?? '', targetPlayer: item.player);
                    if (!mounted) return;
                    _showFloatingSnack(res.message, bg: res.ok ? const Color(0xFF065F46) : const Color(0xFF9F1239));
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _adminDeleteHangout(HangoutItem item) async {
    final oldItems = List<HangoutItem>.from(_hangoutItems);
    setState(() => _hangoutItems.removeWhere((x) => x.id == item.id));
    final res = await ApiService.adminDeleteHangout(token: _authToken ?? '', id: item.id);
    if (!mounted) return;
    if (!res.ok) setState(() => _hangoutItems = oldItems);
    _showFloatingSnack(res.message, bg: res.ok ? const Color(0xFF4C1D95) : const Color(0xFF9F1239));
  }

  void _showAdminModerationDialog({required String targetPlayer, required bool isDeviceBan}) {
    int selectedHours = 24;
    final reasonCtrl = TextEditingController(text: isDeviceBan ? 'نقض قوانین پاتوق / تقلب' : 'فحاشی و بی‌احترامی در پاتوق');
    const durations = <(int hours, String label)>[
      (1, '۱ ساعت'),
      (6, '۶ ساعت'),
      (24, '۲۴ ساعت'),
      (72, '۳ روز'),
      (168, '۷ روز'),
      (0, '⛔ دائمی'),
    ];
    const reasons = ['فحاشی و بی‌احترامی در پاتوق', 'اسپم و تبلیغات', 'تقلب در ثبت رکورد'];
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 22),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF251146), Color(0xFF130926), Color(0xFF0A0516)],
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (isDeviceBan ? const Color(0xFFEF4444) : const Color(0xFFFBBF24)).withValues(alpha: 0.16),
                                border: Border.all(
                                  color: (isDeviceBan ? const Color(0xFFEF4444) : const Color(0xFFFBBF24)).withValues(alpha: 0.7),
                                  width: 1.3,
                                ),
                              ),
                              child: Icon(
                                isDeviceBan ? Icons.phonelink_lock_rounded : Icons.gavel_rounded,
                                color: isDeviceBan ? const Color(0xFFFB7185) : const Color(0xFFFBBF24),
                                size: 24,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isDeviceBan ? 'بن ریشه‌ای دستگاه: $targetPlayer' : 'محرومیت از چت: $targetPlayer',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 12),
                          const Text('مدت محرومیت:', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: durations.map((d) {
                              final active = selectedHours == d.$1;
                              return ChoiceChip(
                                label: Text(d.$2, style: TextStyle(color: active ? Colors.white : const Color(0xFFDDD6FE), fontSize: 11.5, fontWeight: FontWeight.w700)),
                                selected: active,
                                selectedColor: isDeviceBan ? const Color(0xFFB91C1C) : const Color(0xFF7C3AED),
                                backgroundColor: const Color(0xFF0B0814),
                                onSelected: (_) => setDlgState(() => selectedHours = d.$1),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          const Text('دلیل:', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: reasons.map((r) => ActionChip(
                              label: Text(r, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11)),
                              backgroundColor: const Color(0xFF1F1438),
                              onPressed: () => setDlgState(() => reasonCtrl.text = r),
                            )).toList(),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: reasonCtrl,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: const Color(0xFF0B0814),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                              hintText: 'دلیل محرومیت...',
                              hintStyle: const TextStyle(color: Color(0xFF64748B)),
                            ),
                          ),
                          const SizedBox(height: 16),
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
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Center(child: Text('انصراف', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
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
                                      side: BorderSide(color: isDeviceBan ? const Color(0xCCFB7185) : const Color(0xCCFBBF24), width: 1.25),
                                      backgroundColor: isDeviceBan ? const Color(0xFFDC2626) : const Color(0xFF7C3AED),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                                      padding: EdgeInsets.zero,
                                    ),
                                    onPressed: () async {
                                      final reason = reasonCtrl.text.trim().isEmpty ? 'نقض قوانین' : reasonCtrl.text.trim();
                                      Navigator.pop(ctx);
                                      final res = isDeviceBan
                                          ? await ApiService.adminBanDevice(token: _authToken ?? '', targetPlayer: targetPlayer, durationHours: selectedHours, reason: reason)
                                          : await ApiService.adminBanUser(token: _authToken ?? '', targetPlayer: targetPlayer, durationHours: selectedHours, reason: reason);
                                      if (!mounted) return;
                                      _showFloatingSnack(res.message, bg: res.ok ? const Color(0xFF4C1D95) : const Color(0xFF9F1239));
                                    },
                                    child: const Center(child: Text('اعمال محرومیت', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: NeonGradientBorderPainter(
                          radius: 24,
                          strokeWidth: 1.7,
                          colors: isDeviceBan
                              ? const [Color(0xFFFB7185), Color(0xFFEF4444), Color(0xFFF59E0B), Color(0xFFA855F7)]
                              : const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFE879F9), Color(0xFF7C3AED)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), reasonCtrl.dispose);
    });
  }

  void _showFloatingSnack(String message, {Color bg = const Color(0xFF4C1D95)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0x66C084FC)),
          ),
          backgroundColor: bg,
          content: Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
            ),
          ),
        ),
      );
  }

  String _formatHangoutTime(int ts) {
    if (ts <= 0) return 'الان';
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ts * 1000));
    if (diff.inSeconds < 60) return 'لحظاتی پیش';
    if (diff.inMinutes < 60) return '${diff.inMinutes} دقیقه پیش';
    if (diff.inHours < 24) return '${diff.inHours} ساعت پیش';
    return '${diff.inDays} روز پیش';
  }

  TrackConfig? _trackConfigForId(String trackId) {
    final today = getDailyConfig(0);
    if (trackId == today.id || trackId.startsWith('daily_')) return today;
    final weekly = getWeeklyConfig();
    if (trackId == weekly.id || trackId.startsWith('weekly_')) return weekly;
    for (final m in [...kAlwaysOnModes, ...kCampaignStages]) {
      if (m.id == trackId) return m;
    }
    return null;
  }

  String _trackTitleForId(String trackId) {
    if (trackId.startsWith('daily_')) return 'چالش روزانه';
    if (trackId.startsWith('weekly_')) return 'چالش هفتگی';
    for (final m in [...kAlwaysOnModes, ...kCampaignStages]) {
      if (m.id == trackId) return m.title;
    }
    return trackId;
  }

  void _openHangoutPlayerProfile(HangoutItem item) {
    _uiSound.playClick();
    final isMe = _isMe(item.player);
    final av = _avatarFor(item.player, item.avatarId);
    final rivalFuture = isMe ? null : ApiService.getPlayerProfile(item.player);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 20),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF21143B), Color(0xFF100A1E)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.5)),
          ),
          child: SingleChildScrollView(
            child: FutureBuilder(
            future: rivalFuture,
            builder: (context, snap) {
              final stats = snap.data;
              final tierTitle = isMe
                  ? _driverTier(_totalMedals).title
                  : (stats?.driverTier ?? item.driverTier);
              final medalsCount = isMe ? _totalMedals : (stats?.totalMedals ?? 0);
              final firsts = isMe ? _trackBestRanks.values.where((r) => r == 1).length : (stats?.firsts ?? 0);
              final seconds = isMe ? _trackBestRanks.values.where((r) => r == 2).length : (stats?.seconds ?? 0);
              final thirds = isMe ? _trackBestRanks.values.where((r) => r == 3).length : (stats?.thirds ?? 0);
              final photoB64 = stats?.avatarPhoto ?? _hangoutAvatars[item.player.trim().toLowerCase()];
              final tierCol = _kDriverTiers.firstWhere((t) => t.title == tierTitle, orElse: () => _kDriverTiers.first).color;
              final loadingStats = !isMe && snap.connectionState == ConnectionState.waiting;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _avatarCircle(av, 54, borderColor: tierCol, allowCustomPhoto: isMe, photoBase64: photoB64),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isMe ? _playerName : item.player,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: tierCol.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: tierCol.withValues(alpha: 0.55), width: 0.9),
                              ),
                              child: Text(tierTitle, style: TextStyle(color: tierCol, fontSize: 10, fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (loadingStats)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFA855F7))),
                    )
                  else ...[
                    Row(
                      children: [
                        _profileStatBox(
                          'سطح راننده',
                          tierTitle,
                          tierCol,
                          Icons.military_tech_rounded,
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                        const SizedBox(width: 8),
                        _profileStatBox(
                          'کل مدال‌ها',
                          '$medalsCount',
                          const Color(0xFFFBBF24),
                          Icons.star_rounded,
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _podiumStatBox('اول', firsts, const Color(0xFFFBBF24), '🥇', bgColor: const Color(0x66160E29), borderColor: const Color(0x44A855F7), radius: 14),
                        const SizedBox(width: 8),
                        _podiumStatBox('دوم', seconds, const Color(0xFFE2E8F0), '🥈', bgColor: const Color(0x66160E29), borderColor: const Color(0x44A855F7), radius: 14),
                        const SizedBox(width: 8),
                        _podiumStatBox('سوم', thirds, const Color(0xFFFB923C), '🥉', bgColor: const Color(0x66160E29), borderColor: const Color(0x44A855F7), radius: 14),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
          ),
        ),
      ),
    );
  }

  Future<void> _applyAppConfigBundle(AppRemoteConfig config, List<AppAnnouncement> announcements) async {
    final prefs = await SharedPreferences.getInstance();
    final lastSeenId = prefs.getInt('mr_last_seen_ann_id') ?? 0;
    final maxId = announcements.isEmpty
        ? 0
        : announcements.map((a) => a.id).reduce((a, b) => a > b ? a : b);
    if (!mounted) return;
    setState(() {
      _appConfig = config;
      _announcements = announcements;
      _hasUnreadAnnouncements = maxId > lastSeenId;
    });
    if (_kAppVersionCode < config.minVersionCode && !_showingForceUpdate) {
      _showingForceUpdate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showUpdateDialog(force: true);
      });
    } else if (_kAppVersionCode < config.latestVersionCode && !_promptedOptionalUpdate) {
      _promptedOptionalUpdate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showUpdateDialog(force: false);
      });
    }
  }

  Future<void> _loadAppConfig() async {
    final res = await ApiService.getAppConfig();
    if (!mounted || res == null) return;
    await _applyAppConfigBundle(res.config, res.announcements);
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      final ok = await _kLinkChannel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
      if (!ok && mounted) {
        _showFloatingSnack('باز کردن لینک ممکن نشد: \u2066$url\u2069');
      }
    } catch (_) {}
  }

  void _showUpdateDialog({required bool force}) {
    final cfg = _appConfig;
    final rawMsg = cfg.updateMessage.trim();
    final msg = rawMsg.isNotEmpty
        ? rawMsg.replaceAll('و پیست‌های تازه ', '').replaceAll('پیست‌های تازه و ', '').replaceAll('پیست‌های تازه', 'امکانات تازه')
        : 'برای تجربه بهتر، رفع باگ‌ها و دسترسی به امکانات تازه، بازی را به آخرین نسخه به‌روزرسانی کنید.';
    showDialog(
      context: context,
      barrierDismissible: !force,
      builder: (ctx) => PopScope(
        canPop: !force,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 22),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                boxShadow: const [
                  BoxShadow(color: Color(0x66E879F9), blurRadius: 28, offset: Offset(0, 6)),
                  BoxShadow(color: Colors.black87, blurRadius: 22, offset: Offset(0, 12)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF28114D), Color(0xFF130926), Color(0xFF0A0516)],
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // 3D Glowing App Logo Orb
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 88,
                                height: 88,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFFE879F9).withValues(alpha: 0.45),
                                      const Color(0xFFFDE047).withValues(alpha: 0.18),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 66,
                                height: 66,
                                padding: const EdgeInsets.all(2.2),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE)],
                                  ),
                                  boxShadow: [
                                    BoxShadow(color: Color(0xAAE879F9), blurRadius: 18),
                                    BoxShadow(color: Color(0x66FBBF24), blurRadius: 12),
                                  ],
                                ),
                                child: ClipOval(
                                  child: Image.asset('assets/images/app_logo.jpg', fit: BoxFit.cover),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [Color(0xFFFDE047), Colors.white, Color(0xFFE9D5FF)],
                            ).createShader(bounds),
                            child: const Text(
                              'نسخه جدید Apex Rush آماده است!',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white, fontSize: 17.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: Stack(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(colors: [Color(0xFF2E1259), Color(0xFF170A2E)]),
                                  ),
                                  child: Text(
                                    'نسخه جدید: v${cfg.latestVersionName}  •  نسخه فعلی: v$_kAppVersionName',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Color(0xFFF5D0FE), fontSize: 11, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: NeonGradientBorderPainter(
                                        radius: 99,
                                        strokeWidth: 1.35,
                                        colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          _neonSectionHeader('تغییرات و بهبودها'),
                          const SizedBox(height: 10),
                          Text(
                            msg,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.55),
                          ),
                          const SizedBox(height: 18),
                          // Centered 3D Glowing CTA Button
                          GestureDetector(
                            onTap: () => _openExternalUrl(cfg.updateUrl),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.only(bottom: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4C1D95),
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: const [
                                  BoxShadow(color: Color(0x88E879F9), blurRadius: 18, offset: Offset(0, 4)),
                                  BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
                                ],
                              ),
                              child: Container(
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFFE879F9), Color(0xFFA855F7), Color(0xFF7C3AED)]),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: const Color(0xAAFFFFFF), width: 1.2),
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.download_rounded, color: Colors.white, size: 20),
                                    SizedBox(width: 8),
                                    Text('به‌روزرسانی به آخرین نسخه', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!force) ...[
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('بعداً یادآوری کن', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ],
                      ),
                      ),
                    ),
                    const Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: NeonGradientBorderPainter(
                            radius: 28,
                            strokeWidth: 1.6,
                            colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                          ),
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
    ).whenComplete(() {
      if (force) _showingForceUpdate = false;
    });
  }

  Future<void> _openPremiumModal() async {
    bool busy = false;
    String? feedback;
    bool feedbackOk = false;
    final premCars = kCarSkins.where((c) => c.isPremiumOnly).toList();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              boxShadow: [
                BoxShadow(color: Color(0x30E879F9), blurRadius: 18, offset: Offset(0, -2)),
                BoxShadow(color: Color(0x1EFBBF24), blurRadius: 14, offset: Offset(0, -1)),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xA62A1356), Color(0xBD120826), Color(0xCC070312)],
                    ),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                    border: Border.fromBorderSide(BorderSide(color: Color(0x77F0ABFC), width: 1.4)),
                  ),
                  child: Stack(
                    children: [
                      const Positioned(
                        top: -40,
                        right: -25,
                        child: IgnorePointer(
                          child: SizedBox(
                            width: 240,
                            height: 240,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [Color(0x52FBBF24), Color(0x18F59E0B), Colors.transparent],
                                  stops: [0.0, 0.55, 1.0],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Positioned(
                        top: 120,
                        left: -40,
                        child: IgnorePointer(
                          child: SizedBox(
                            width: 260,
                            height: 260,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [Color(0x54E879F9), Color(0x20A855F7), Colors.transparent],
                                  stops: [0.0, 0.55, 1.0],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Positioned(
                        bottom: -30,
                        right: 40,
                        child: IgnorePointer(
                          child: SizedBox(
                            width: 220,
                            height: 220,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [Color(0x3822D3EE), Colors.transparent],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 18),
                        child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 46, height: 4.5, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: const [
                        BoxShadow(color: Color(0x66E879F9), blurRadius: 26, offset: Offset(0, 6)),
                        BoxShadow(color: Color(0x44FBBF24), blurRadius: 18, offset: Offset(0, -2)),
                        BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, 10)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(26),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Image.asset(
                              'assets/images/premium_hero_banner.jpg',
                              fit: BoxFit.cover,
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    stops: const [0.0, 0.38, 1.0],
                                    colors: [
                                      const Color(0xFF120826).withValues(alpha: 0.28),
                                      const Color(0xFF120826).withValues(alpha: 0.62),
                                      const Color(0xFF120826).withValues(alpha: 0.78),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    textDirection: TextDirection.rtl,
                                    children: [
                                      const Text(
                                        'حساب پریمیوم ',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 18.5,
                                          fontWeight: FontWeight.w900,
                                          shadows: [
                                            Shadow(color: Colors.black87, blurRadius: 10),
                                            Shadow(color: Color(0xCCE879F9), blurRadius: 14),
                                          ],
                                        ),
                                      ),
                                      ShaderMask(
                                        shaderCallback: (bounds) => const LinearGradient(
                                          colors: [Color(0xFFFDE047), Color(0xFFF5D0FE), Color(0xFF67E8F9)],
                                        ).createShader(bounds),
                                        child: const Text(
                                          'Apex Rush',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 19.5,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.3,
                                            shadows: [Shadow(color: Colors.black87, blurRadius: 10)],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  width: 82,
                                  height: 2,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(2),
                                    gradient: const LinearGradient(
                                      colors: [Colors.transparent, Color(0xFFE879F9), Color(0xFFFDE047), Colors.transparent],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _isPremium
                                      ? 'حساب پریمیوم شما فعال است و به همه امکانات دسترسی دارید!'
                                      : 'با یک خرید، تمام ماشین‌های افسانه‌ای و امتیازات ویژه را برای همیشه باز کن!',
                                  style: TextStyle(
                                    color: _isPremium ? const Color(0xFF34D399) : const Color(0xFFF5D0FE),
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w700,
                                    height: 1.5,
                                    shadows: const [Shadow(color: Colors.black, blurRadius: 10)],
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                          // Top glossy specular highlight
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 28,
                            child: IgnorePointer(
                              child: Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0x36FFFFFF), Colors.transparent],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Holographic gradient border
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: NeonGradientBorderPainter(
                                  radius: 26,
                                  strokeWidth: 1.8,
                                  colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFFBBF24)],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Center(
                    child: Text(
                      'پیش‌نمایش ۵ خودروی انحصاری پریمیوم',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFF0ABFC), fontSize: 12, fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 8.0;
                      final cardW = ((constraints.maxWidth - gap * 2) / 3).floorToDouble();
                      const cardH = 108.0;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: cardW * 3 + gap * 2,
                            height: cardH + 14,
                            child: ListView.separated(
                              clipBehavior: Clip.hardEdge,
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              scrollDirection: Axis.horizontal,
                              itemCount: premCars.length,
                              separatorBuilder: (_, _) => const SizedBox(width: gap),
                              itemBuilder: (_, idx) {
                                final c = premCars[idx];
                                final isAnim = c.isPremiumOnly;
                                return Container(
                                  width: cardW,
                                  height: cardH,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(20),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3)),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(20),
                                    child: Stack(
                                      children: [
                                        Container(
                                          width: cardW,
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [c.color.withValues(alpha: 0.26), const Color(0x4D2A1554), const Color(0x730D061C)],
                                            ),
                                          ),
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                child: Stack(
                                                  clipBehavior: Clip.none,
                                                  alignment: Alignment.center,
                                                  children: [
                                                    if (isAnim)
                                                      Positioned(
                                                        bottom: -2,
                                                        left: 2,
                                                        right: 2,
                                                        height: 24,
                                                        child: AnimatedBuilder(
                                                          animation: _bgCtrl,
                                                          builder: (_, _) => CustomPaint(
                                                            painter: _RgbUnderglowPainter(_bgCtrl.value),
                                                          ),
                                                        ),
                                                      ),
                                                    c.isoAsset != null
                                                        ? Image.asset(c.isoAsset!, fit: BoxFit.contain)
                                                        : Transform.rotate(
                                                            angle: -pi / 2,
                                                            child: CustomPaint(size: const Size(34, 52), painter: SingleCarPainter(c, animPhase: 0.2)),
                                                          ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(c.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 9.8, fontWeight: FontWeight.w900)),
                                              if (isAnim)
                                                const Text('✨ نور RGB', style: TextStyle(color: Color(0xFFFDE047), fontSize: 8.5, fontWeight: FontWeight.w900)),
                                            ],
                                          ),
                                        ),
                                        Positioned(
                                          top: 0,
                                          left: 0,
                                          right: 0,
                                          height: 18,
                                          child: IgnorePointer(
                                            child: Container(
                                              decoration: const BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [Color(0x2EFFFFFF), Colors.transparent],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              painter: NeonGradientBorderPainter(
                                                radius: 20,
                                                strokeWidth: 1.45,
                                                colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: cardW * 3 + gap * 2,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (int i = 0; i < 3; i++) ...[
                                  if (i > 0) const SizedBox(width: gap),
                                  Builder(
                                    builder: (_) {
                                      final p = const [
                                        ('🏎️', '۵ خودروی ویژه', 'با نور RGB', false),
                                        ('', 'تیک و کادر بنفش', 'پاتوق و جدول', true),
                                        ('🚫', 'حذف کامل تبلیغات', 'بازی بدون وقفه', false),
                                      ][i];
                                      return Container(
                                        width: cardW,
                                        height: cardH,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(20),
                                          boxShadow: const [
                                            BoxShadow(color: Color(0x33E879F9), blurRadius: 12, offset: Offset(0, 3)),
                                            BoxShadow(color: Colors.black54, blurRadius: 9, offset: Offset(0, 4)),
                                          ],
                                        ),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(20),
                                          child: Stack(
                                            children: [
                                              Container(
                                                width: cardW,
                                                height: cardH,
                                                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                                                decoration: const BoxDecoration(
                                                  gradient: LinearGradient(
                                                    begin: Alignment.topLeft,
                                                    end: Alignment.bottomRight,
                                                    colors: [Color(0x4D5B21B6), Color(0x3D24104A), Color(0x660D061C)],
                                                  ),
                                                ),
                                                child: Column(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                  if (p.$4)
                                                    Container(
                                                      padding: const EdgeInsets.all(2),
                                                      decoration: const BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        boxShadow: [BoxShadow(color: Color(0xAAE879F9), blurRadius: 10)],
                                                      ),
                                                      child: const Icon(Icons.verified_rounded, color: Color(0xFFE879F9), size: 22),
                                                    )
                                                  else
                                                    Text(p.$1, style: const TextStyle(fontSize: 18)),
                                                  const SizedBox(height: 4),
                                                  FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(p.$2, textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(p.$3, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 9.2, fontWeight: FontWeight.w700)),
                                                ],
                                              ),
                                            ),
                                            Positioned(
                                              top: 0,
                                              left: 0,
                                              right: 0,
                                              height: 16,
                                              child: IgnorePointer(
                                                child: Container(
                                                  decoration: const BoxDecoration(
                                                    gradient: LinearGradient(
                                                      begin: Alignment.topCenter,
                                                      end: Alignment.bottomCenter,
                                                      colors: [Color(0x2BFFFFFF), Colors.transparent],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const Positioned.fill(
                                              child: IgnorePointer(
                                                child: CustomPaint(
                                                  painter: NeonGradientBorderPainter(
                                                    radius: 20,
                                                    strokeWidth: 1.45,
                                                    colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                          ),
                        ],
                      );
                    },
                  ),
                if (feedback != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: (feedbackOk ? const Color(0xFF34D399) : const Color(0xFFEF4444)).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: (feedbackOk ? const Color(0xFF34D399) : const Color(0xFFEF4444)).withValues(alpha: 0.5)),
                    ),
                    child: Text(feedback!, style: TextStyle(color: feedbackOk ? const Color(0xFF6EE7B7) : const Color(0xFFFCA5A5), fontSize: 12, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
                  ),
                ],
                const SizedBox(height: 16),
                if (!_isPremium && (_authToken == null || _authToken!.trim().isEmpty)) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.55)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.lock_person_rounded, color: Color(0xFFFDE047), size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'کاربر مهمان امکان خرید ندارد! برای حفظ همیشگی خرید روی اکانت و بازیابی پس از حذف بازی، ابتدا وارد حساب خود شوید.',
                            style: TextStyle(color: Color(0xFFFEF3C7), fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.45),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      _openAuthSheet();
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(bottom: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF78350F),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(color: Color(0x66FBBF24), blurRadius: 18, offset: Offset(0, 5)),
                          BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 7)),
                        ],
                      ),
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xCCFFFFFF), width: 1.2),
                        ),
                        child: const Text('🔐 ورود / ثبت‌نام برای خرید پریمیوم', style: TextStyle(color: Color(0xFF2E1065), fontSize: 14.5, fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                ] else if (!_isPremium) ...[
                  GestureDetector(
                    onTap: _premiumSheetBusy
                        ? null
                        : () async {
                            _premiumSheetBusy = true;
                            setSheet(() {
                              busy = true;
                              feedback = null;
                            });
                            try {
                              final res = await ApiService.purchasePremium(
                                token: _authToken ?? '',
                                payload: _playerName,
                              );
                              if (res.ok && res.isPremium && mounted) {
                                setState(() => _isPremium = true);
                                await _savePrefs();
                              }
                              if (!ctx.mounted) return;
                              setSheet(() {
                                busy = false;
                                feedbackOk = res.ok;
                                feedback = res.message;
                              });
                            } finally {
                              _premiumSheetBusy = false;
                            }
                          },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(bottom: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4C1D95),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(color: Color(0x88E879F9), blurRadius: 20, offset: Offset(0, 5)),
                          BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 7)),
                        ],
                      ),
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFE879F9), Color(0xFFA855F7), Color(0xFF7C3AED)]),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xAAFFFFFF), width: 1.2),
                        ),
                        child: busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : Text('👑 خرید پریمیوم از $_storeLabel • ۱۴۹,۰۰۰ تومان', style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _premiumSheetBusy
                        ? null
                        : () async {
                            _premiumSheetBusy = true;
                            setSheet(() {
                              busy = true;
                              feedback = null;
                            });
                            try {
                              final res = await ApiService.restoreBazaarPurchases(token: _authToken ?? '');
                              if (res.ok && res.isPremium && mounted) {
                                setState(() => _isPremium = true);
                                await _savePrefs();
                              }
                              if (!ctx.mounted) return;
                              setSheet(() {
                                busy = false;
                                feedbackOk = res.ok && res.isPremium;
                                feedback = res.message;
                              });
                            } finally {
                              _premiumSheetBusy = false;
                            }
                          },
                    child: const Text('قبلاً خریده‌ام (بازیابی خرید)', style: TextStyle(color: Color(0xFFC4B5FD), fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('👑 پریمیوم فعال است', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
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
        ),
      ),
    );
  }

  Future<void> _openNewsHubSheet() async {
    if (_newsSheetOpen) return;
    _newsSheetOpen = true;
    try {
      if (!mounted) return;
      final refreshFuture = _loadAppConfig().then((_) async {
        if (_announcements.isNotEmpty) {
          final maxId = _announcements.map((a) => a.id).reduce((a, b) => a > b ? a : b);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('mr_last_seen_ann_id', maxId);
          if (mounted) setState(() => _hasUnreadAnnouncements = false);
        }
      });
      await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FutureBuilder<void>(
        future: refreshFuture,
        builder: (ctx, _) {
        final cfg = _appConfig;
        final hasUpdate = _kAppVersionCode < cfg.latestVersionCode;
        return Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.84),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1F0C3B), Color(0xFF0E071B), Color(0xFF07040F)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: Color(0xAAF0ABFC), width: 1.8)),
            boxShadow: [BoxShadow(color: Color(0x55A855F7), blurRadius: 28, offset: Offset(0, -4))],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 44, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
                  const SizedBox(height: 12),
                  // Holographic Hero Header Card (matching Premium Modal)
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(color: Color(0x55E879F9), blurRadius: 24, offset: Offset(0, 4)),
                        BoxShadow(color: Color(0x33FBBF24), blurRadius: 14, offset: Offset(0, -2)),
                        BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 8)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Stack(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topRight,
                                end: Alignment.bottomLeft,
                                colors: [Color(0xFF4C1D95), Color(0xFF26104E), Color(0xFF120826)],
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF7C3AED)],
                                    ),
                                    border: Border.all(color: Colors.white70, width: 1.6),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0xAAE879F9), blurRadius: 14),
                                      BoxShadow(color: Color(0x66FBBF24), blurRadius: 10),
                                    ],
                                  ),
                                  child: const Icon(Icons.info_outline_rounded, color: Colors.white, size: 24),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      ShaderMask(
                                        shaderCallback: (bounds) => const LinearGradient(
                                          colors: [Color(0xFFFDE047), Colors.white, Color(0xFFE9D5FF)],
                                        ).createShader(bounds),
                                        child: const Text(
                                          'مرکز اخبار و ارتباط با ما',
                                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'اطلاعیه‌های رسمی، پشتیبانی و قوانین Apex Rush',
                                        style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 10.5, fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                                    borderRadius: BorderRadius.circular(99),
                                    boxShadow: const [BoxShadow(color: Color(0x66FBBF24), blurRadius: 10)],
                                  ),
                                  child: const Text('v$_kAppVersionName', style: TextStyle(color: Color(0xFF2E1065), fontSize: 10.5, fontWeight: FontWeight.w900)),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 20,
                            child: IgnorePointer(
                              child: Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0x30FFFFFF), Colors.transparent],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: NeonGradientBorderPainter(
                                  radius: 24,
                                  strokeWidth: 1.6,
                                  colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Update Status Card
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                      colors: [Color(0xFF2E1259), Color(0xFF170A2E)],
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        hasUpdate ? Icons.system_update_rounded : Icons.check_circle_rounded,
                                        color: hasUpdate ? const Color(0xFFFBBF24) : const Color(0xFF34D399),
                                        size: 21,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          hasUpdate
                                              ? 'نسخه جدید v${cfg.latestVersionName} آماده دانلود است!'
                                              : 'شما از آخرین نسخه بازی استفاده می‌کنید',
                                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      if (hasUpdate)
                                        GestureDetector(
                                          onTap: () => _openExternalUrl(cfg.updateUrl),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(colors: [Color(0xFFFBBF24), Color(0xFFD97706)]),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: const Text('دانلود', style: TextStyle(color: Color(0xFF1A102E), fontSize: 11, fontWeight: FontWeight.w900)),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: NeonGradientBorderPainter(
                                        radius: 16,
                                        strokeWidth: 1.3,
                                        colors: hasUpdate
                                            ? const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFE879F9), Color(0xFFFB7185)]
                                            : const [Color(0xFF34D399), Color(0xFF22D3EE), Color(0xFFA855F7), Color(0xFF34D399)],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 14),
                      _neonSectionHeader('اطلاعیه‌های مدیر'),
                      const SizedBox(height: 10),
                      if (_announcements.isEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Stack(
                            children: [
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topRight,
                                    end: Alignment.bottomLeft,
                                    colors: [Color(0xFF2B1055), Color(0xFF15082A)],
                                  ),
                                ),
                                child: const Text(
                                  'هنوز اطلاعیه جدیدی ثبت نشده است.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                              const Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    painter: NeonGradientBorderPainter(
                                      radius: 16,
                                      strokeWidth: 1.3,
                                      colors: [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final ann in _announcements)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Stack(
                                children: [
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topRight,
                                        end: Alignment.bottomLeft,
                                        colors: [Color(0xFF2E1259), Color(0xFF16092B)],
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (ann.isPinned) ...[
                                              const Icon(Icons.push_pin_rounded, color: Color(0xFFFBBF24), size: 13),
                                              const SizedBox(width: 4),
                                            ],
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0x33A855F7),
                                                borderRadius: BorderRadius.circular(99),
                                                border: Border.all(color: const Color(0x55C084FC)),
                                              ),
                                              child: Text(ann.badge, style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 9.5, fontWeight: FontWeight.w900)),
                                            ),
                                            const Spacer(),
                                            Text(_formatHangoutTime(ann.ts), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5, fontWeight: FontWeight.w600)),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(ann.title, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
                                        const SizedBox(height: 4),
                                        Text(ann.body, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11.8, fontWeight: FontWeight.w600, height: 1.4)),
                                      ],
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: NeonGradientBorderPainter(
                                          radius: 16,
                                          strokeWidth: 1.35,
                                          colors: ann.isPinned
                                              ? const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFE879F9), Color(0xFFFDE047)]
                                              : const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      const SizedBox(height: 12),
                      _neonSectionHeader('ارتباط و پشتیبانی'),
                      const SizedBox(height: 10),
                      if (cfg.telegramChannel.trim().isNotEmpty) ...[
                        _socialLinkTile(
                          icon: Icons.campaign_rounded,
                          color: const Color(0xFF38BDF8),
                          title: 'کانال تلگرام Apex Rush',
                          subtitle: 'اخبار و مسابقات رسمی',
                          onTap: () => _openExternalUrl(cfg.telegramChannel),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (cfg.telegramGroup.trim().isNotEmpty) ...[
                        _socialLinkTile(
                          icon: Icons.groups_rounded,
                          color: const Color(0xFFA855F7),
                          title: 'گروه راننده‌ها',
                          subtitle: 'کل‌کل و گفتگو',
                          onTap: () => _openExternalUrl(cfg.telegramGroup),
                        ),
                        const SizedBox(height: 8),
                      ],
                      _socialLinkTile(
                        icon: Icons.support_agent_rounded,
                        color: const Color(0xFF34D399),
                        title: 'پشتیبانی و گزارش باگ',
                        subtitle: '@Ho33einXD • ارتباط مستقیم با مدیر',
                        onTap: () => _openExternalUrl(cfg.supportTelegram),
                      ),
                      const SizedBox(height: 12),
                      _neonSectionHeader('قوانین و مقررات'),
                      const SizedBox(height: 10),
                      _socialLinkTile(
                        icon: Icons.gavel_rounded,
                        color: const Color(0xFFFBBF24),
                        title: 'قوانین، مقررات و حریم خصوصی',
                        subtitle: 'مقررات مسابقه، چت پاتوق و امنیت حساب Apex Rush',
                        onTap: _openRulesSheet,
                      ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
        },
      ),
    );
    } finally {
      _newsSheetOpen = false;
    }
  }

  void _openRulesSheet() {
    const rules = [
      ('۱- احترام متقابل در پاتوق', 'ارسال هرگونه پیام توهین‌آمیز، فحاشی، تمسخر سایر راننده‌ها یا محتوای خلاف اخلاق و قوانین رسمی کشور ممنوع است.'),
      ('۲- حریم شخصی کاربران', 'ایجاد مزاحمت برای دیگران و انتشار شماره تماس، آی‌دی شخصی پیام‌رسان‌ها یا اطلاعات خصوصی افراد در چت پاتوق مجاز نیست.'),
      ('۳- ممنوعیت تبلیغات و اسپم', 'هرگونه تبلیغات کانال، ربات، فروش اکانت یا ارسال پیام‌های تکراری و تحریک‌آمیز (اسپم) بدون هماهنگی با مدیریت ممنوع است.'),
      ('۴- رقابت سالم و ضدتقلب', 'استفاده از ابزار تقلب، دستکاری رکوردها، ساخت اکانت‌های متعدد برای دستکاری جدول رتبه‌بندی یا جعل هویت کاربران و مدیران منجر به مسدودسازی دائمی دستگاه می‌شود.'),
      ('۵- حفظ فضای دوستانه بازی', 'ارسال محتوای سیاسی، تفرقه‌افکنانه یا بحث‌های تنش‌زا که فضای دوستانه مسابقه و پاتوق را برهم بزند مطلقاً ممنوع است.'),
      ('۶- محدودیت در صورت تخلف', 'مدیریت Apex Rush این حق را دارد در صورت نقض قوانین، با تذکر یا بدون تذکر قبلی، دسترسی حساب یا دستگاه را به‌صورت موقت یا دائمی محدود کند.'),
    ];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.80),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1F0C3B), Color(0xFF0E071B), Color(0xFF07040F)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: Color(0xAAFDE047), width: 1.6)),
            boxShadow: [BoxShadow(color: Color(0x55A855F7), blurRadius: 28, offset: Offset(0, -4))],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 44, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                          borderRadius: BorderRadius.circular(13),
                          boxShadow: const [BoxShadow(color: Color(0x66FBBF24), blurRadius: 12)],
                        ),
                        child: const Icon(Icons.gavel_rounded, color: Color(0xFF2E1065), size: 20),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('قوانین و حریم خصوصی Apex Rush', style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w900)),
                            Text('مقررات رقابت عادلانه و چت پاتوق', style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 10.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0x22FBBF24),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0x66FBBF24)),
                            ),
                            child: const Text(
                              'شما مسئول تمام پیام‌ها و فعالیت‌های خود در چت پاتوق و مسابقات Apex Rush هستید. رعایت قوانین زیر برای حفظ فضای سالم و دوستانه الزامی است:',
                              style: TextStyle(color: Color(0xFFFEF3C7), fontSize: 11.8, fontWeight: FontWeight.w700, height: 1.5),
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (final r in rules)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topRight,
                                  end: Alignment.bottomLeft,
                                  colors: [Color(0xFF2B1055), Color(0xFF15082A)],
                                ),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0x55C084FC)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.$1, style: const TextStyle(color: Color(0xFFFDE047), fontSize: 12.2, fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 4),
                                  Text(r.$2, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.45)),
                                ],
                              ),
                            ),
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: const Color(0x2234D399),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0x6634D399)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.verified_user_rounded, color: Color(0xFF34D399), size: 17),
                                    SizedBox(width: 6),
                                    Text('حریم خصوصی و امنیت حساب', style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 13, fontWeight: FontWeight.w900)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '• به‌جز آدرس ایمیل (جهت ورود، بازیابی اکانت و حفظ خرید پریمیوم) و شناسه فنی دستگاه برای جلوگیری از تقلب، هیچ اطلاعات محرمانه‌ای از شما دریافت نمی‌شود.\n'
                                  '• پرداخت‌های حساب پریمیوم به‌طور کامل از طریق درگاه رسمی $_storeLabel انجام می‌شود و اطلاعات بانکی شما در سرورهای Apex Rush ذخیره نمی‌گردد.\n'
                                  '• داده‌های کاربران به‌صورت امن نگهداری شده، برای تبلیغات استفاده نمی‌شود و در اختیار هیچ شخص یا سازمانی قرار نخواهد گرفت.',
                                  style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11.4, fontWeight: FontWeight.w600, height: 1.55),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => Navigator.pop(ctx),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4C1D95),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [BoxShadow(color: Color(0x66A855F7), blurRadius: 14, offset: Offset(0, 4))],
                      ),
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFE879F9), Color(0xFFA855F7), Color(0xFF7C3AED)]),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x99FFFFFF), width: 1.1),
                        ),
                        child: const Text('متوجه شدم', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _neonSectionHeader(String title) {
    return Row(
      textDirection: TextDirection.ltr,
      children: [
        Expanded(
          child: Container(
            height: 1.5,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Colors.transparent, Color(0xFFE879F9), Color(0xFFFDE047)],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            title,
            style: const TextStyle(
              color: Color(0xFFF5D0FE),
              fontSize: 12,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: Color(0x88E879F9), blurRadius: 8)],
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 1.5,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerRight,
                end: Alignment.centerLeft,
                colors: [Colors.transparent, Color(0xFFE879F9), Color(0xFFFDE047)],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _socialLinkTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        _uiSound.playClick();
        onTap();
      },
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.22), blurRadius: 12, offset: const Offset(0, 3)),
            const BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF2B1055), Color(0xFF15082A)],
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: color.withValues(alpha: 0.55)),
                        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10)],
                      ),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w900)),
                          Text(subtitle, style: const TextStyle(color: Color(0xFFD8B4FE), fontSize: 10.2, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    const Icon(Icons.open_in_new_rounded, color: Color(0xFFE9D5FF), size: 17),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: NeonGradientBorderPainter(
                      radius: 16,
                      strokeWidth: 1.3,
                      colors: [const Color(0xFFFDE047), color, const Color(0xFF22D3EE), const Color(0xFFA855F7)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHangoutTab() {
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(
            color: const Color(0x77160E29),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x44A855F7)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0x55A855F7), Color(0x334C1D95)]),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: const Color(0x55C084FC)),
                ),
                child: const Icon(Icons.forum_rounded, color: Color(0xFFE9D5FF), size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('پاتوق راننده‌ها', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
                        const SizedBox(width: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0x2234D399),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: const Color(0x5534D399)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(radius: 2.8, backgroundColor: Color(0xFF34D399)),
                              SizedBox(width: 4),
                              Text('زنده', style: TextStyle(color: Color(0xFF34D399), fontSize: 8.8, fontWeight: FontWeight.w900)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Text('گفت‌وگوی آزاد و رکوردهای زنده پیست‌ها', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  _uiSound.playClick();
                  _loadHangoutFeed(incremental: false);
                },
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0x551A102E),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0x38A855F7)),
                  ),
                  child: Center(
                    child: _hangoutLoading
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: Color(0xFFC084FC)))
                        : const Icon(Icons.refresh_rounded, color: Color(0xFFD8B4FE), size: 17),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              _hangoutLoading && _hangoutItems.isEmpty
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFA855F7)))
                  : _hangoutError && _hangoutItems.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.wifi_off_rounded, color: Color(0xFF94A3B8), size: 34),
                              const SizedBox(height: 8),
                              const Text('اتصال به پاتوق برقرار نشد', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 10),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED), foregroundColor: Colors.white),
                                onPressed: _loadHangoutFeed,
                                child: const Text('تلاش مجدد'),
                              ),
                            ],
                          ),
                        )
                      : _hangoutItems.isEmpty
                          ? const Center(
                              child: Text(
                                'هنوز پیامی ثبت نشده! اولین پیام رو بفرست 🏁',
                                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                            )
                          : NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
                                  final showDown = n.metrics.pixels > 160;
                                  if (showDown != _hangoutShowScrollDown) {
                                    setState(() => _hangoutShowScrollDown = showDown);
                                  }
                                }
                                return false;
                              },
                              child: RefreshIndicator(
                                color: const Color(0xFFC084FC),
                                backgroundColor: const Color(0xFF1A102E),
                                onRefresh: () => _loadHangoutFeed(incremental: false),
                                child: ListView.builder(
                                  controller: _hangoutScrollCtrl,
                                  reverse: true,
                                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                                  itemCount: _hangoutItems.length,
                                  itemBuilder: (_, i) {
                                    final item = _hangoutItems[i];
                                    final itemKey = item.id > 0 ? _hangoutItemKeys.putIfAbsent(item.id, () => GlobalKey()) : null;
                                    final isHighlighted = item.id > 0 && _highlightedHangoutId == item.id;
                                    final isMe = _isMe(item.player);
                                    final isReplyToMe = !isMe && item.replyTo != null && _isMe(item.replyTo!);
                                    final tierCol = _kDriverTiers
                                        .firstWhere((t) => t.title == item.driverTier, orElse: () => _kDriverTiers.first)
                                        .color;
                              if (item.kind == 'record') {
                                final parts = (item.meta ?? '').split('|');
                                final trackId = parts.isNotEmpty ? parts[0] : '';
                                final trackName = trackId.isNotEmpty ? _trackTitleForId(trackId) : 'پیست';
                                final trackCfg = trackId.isNotEmpty ? _trackConfigForId(trackId) : null;
                                final ms = parts.length > 1 ? int.tryParse(parts[1]) : null;
                                final timeStr = ms != null ? formatTime(ms) : '';
                                return Center(
                                  child: GestureDetector(
                                    onTap: () => _openHangoutPlayerProfile(item),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(vertical: 6),
                                      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(colors: [Color(0x33FBBF24), Color(0x287C3AED)]),
                                        borderRadius: BorderRadius.circular(99),
                                        border: Border.all(color: const Color(0x55FBBF24)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Text('🏆', style: TextStyle(fontSize: 14)),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              '${item.player} تاج «$trackName» را${timeStr.isNotEmpty ? ' با $timeStr' : ''} گرفت',
                                              style: const TextStyle(color: Color(0xFFFEF3C7), fontSize: 11, fontWeight: FontWeight.w800),
                                            ),
                                          ),
                                          if (trackCfg != null) ...[
                                            const SizedBox(width: 8),
                                            GestureDetector(
                                              onTap: () => _startTrack(trackCfg),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                                decoration: BoxDecoration(
                                                  gradient: const LinearGradient(colors: [Color(0xFFFBBF24), Color(0xFFD97706)]),
                                                  borderRadius: BorderRadius.circular(99),
                                                  boxShadow: const [BoxShadow(color: Color(0x44FBBF24), blurRadius: 8)],
                                                ),
                                                child: const Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.sports_score_rounded, color: Color(0xFF1A102E), size: 12),
                                                    SizedBox(width: 3),
                                                    Text('رقابت', style: TextStyle(color: Color(0xFF1A102E), fontSize: 10, fontWeight: FontWeight.w900)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final bodyText = _hangoutBodyText(item);
                              final fallbackReplied = (item.replySnippet == null || item.replySnippet!.trim().isEmpty) && item.replyToId != null
                                  ? _hangoutItems.where((x) => x.id == item.replyToId).map(_hangoutBodyText).firstOrNull
                                  : null;
                              final replyPreview = (item.replySnippet != null && item.replySnippet!.trim().isNotEmpty)
                                  ? item.replySnippet!.trim()
                                  : fallbackReplied;

                              final bubbleRadius = BorderRadius.only(
                                topLeft: const Radius.circular(18),
                                topRight: const Radius.circular(18),
                                bottomLeft: Radius.circular(isMe ? 18 : 5),
                                bottomRight: Radius.circular(isMe ? 5 : 18),
                              );
                              final showPremGradBorder = !isHighlighted && (item.isPremium || (isMe && _isPremium));
                              final bubble = GestureDetector(
                                onLongPress: () => _openHangoutMessageActions(item, isMe, bodyText),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
                                  child: Stack(
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 260),
                                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
                                        decoration: BoxDecoration(
                                          gradient: (item.isPremium || (isMe && _isPremium))
                                              ? LinearGradient(
                                                  begin: Alignment.topRight,
                                                  end: Alignment.bottomLeft,
                                                  colors: isMe
                                                      ? const [Color(0xCC7C3AED), Color(0xBB4C1D95), Color(0xDD1E1B4B)]
                                                      : const [Color(0xAA4C1D95), Color(0xBB2E1065), Color(0xCC130A26)],
                                                )
                                              : isMe
                                                  ? const LinearGradient(
                                                      begin: Alignment.topRight,
                                                      end: Alignment.bottomLeft,
                                                      colors: [Color(0xAA6D28D9), Color(0x883B0764)],
                                                    )
                                                  : null,
                                          color: (isMe || item.isPremium || (isMe && _isPremium)) ? null : const Color(0x8818102C),
                                          borderRadius: bubbleRadius,
                                          border: showPremGradBorder
                                              ? null
                                              : Border.all(
                                                  color: isHighlighted
                                                      ? const Color(0xFFFDE047)
                                                      : isReplyToMe
                                                          ? const Color(0x99FBBF24)
                                                          : (isMe ? const Color(0x66C084FC) : const Color(0x30A855F7)),
                                                  width: isHighlighted ? 2.0 : (isReplyToMe ? 1.2 : 0.9),
                                                ),
                                          boxShadow: isHighlighted
                                              ? const [BoxShadow(color: Color(0x66FBBF24), blurRadius: 16)]
                                              : isReplyToMe
                                                  ? const [BoxShadow(color: Color(0x28FBBF24), blurRadius: 10)]
                                                  : null,
                                        ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (!isMe)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 4),
                                            child: GestureDetector(
                                              onTap: () => _openHangoutPlayerProfile(item),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      item.player,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: item.isPremium ? const Color(0xFFF0ABFC) : tierCol,
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w900,
                                                      ),
                                                    ),
                                                  ),
                                                  if (item.isPremium) ...[
                                                    const SizedBox(width: 4),
                                                    Tooltip(
                                                      message: 'حساب پریمیوم',
                                                      child: Container(
                                                        padding: const EdgeInsets.all(1.5),
                                                        decoration: const BoxDecoration(
                                                          shape: BoxShape.circle,
                                                          boxShadow: [BoxShadow(color: Color(0xAAE879F9), blurRadius: 10)],
                                                        ),
                                                        child: const Icon(
                                                          Icons.verified_rounded,
                                                          color: Color(0xFFE879F9),
                                                          size: 14.5,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    '• ${item.driverTier}',
                                                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5, fontWeight: FontWeight.w700),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        if (item.replyTo != null && item.replyTo!.trim().isNotEmpty)
                                          GestureDetector(
                                            onTap: () => _jumpToHangoutMessage(item.replyToId),
                                            child: Container(
                                              margin: const EdgeInsets.only(bottom: 5),
                                              padding: const EdgeInsets.fromLTRB(8, 3.5, 8, 3.5),
                                              decoration: BoxDecoration(
                                                color: isReplyToMe ? const Color(0x22FBBF24) : const Color(0x20FFFFFF),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border(
                                                  right: BorderSide(
                                                    color: isReplyToMe ? const Color(0xFFFBBF24) : const Color(0xFFC084FC),
                                                    width: 2.2,
                                                  ),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    isReplyToMe ? 'پاسخ به شما' : item.replyTo!,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: isReplyToMe ? const Color(0xFFFDE68A) : const Color(0xFFD8B4FE),
                                                      fontSize: 9.5,
                                                      fontWeight: FontWeight.w900,
                                                      height: 1.15,
                                                    ),
                                                  ),
                                                  if (replyPreview != null && replyPreview.isNotEmpty) ...[
                                                    const SizedBox(height: 1),
                                                    Text(
                                                      replyPreview,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 9.5, fontWeight: FontWeight.w600, height: 1.2),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        Text(
                                          bodyText,
                                          style: const TextStyle(color: Color(0xFFF8FAFC), fontSize: 13, fontWeight: FontWeight.w600, height: 1.38),
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              item.isEdited ? '${_formatHangoutTime(item.ts)} • ویرایش‌شده' : _formatHangoutTime(item.ts),
                                              style: TextStyle(
                                                color: isMe ? const Color(0xFFD8B4FE) : const Color(0xFF94A3B8),
                                                fontSize: 9,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            GestureDetector(
                                              onTap: () {
                                                _uiSound.playClick();
                                                _setReplyTarget(item);
                                              },
                                              child: const Icon(Icons.reply_rounded, color: Color(0xFFC4B5FD), size: 14),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                      if (showPremGradBorder)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: AnimatedBuilder(
                                              animation: _bgCtrl,
                                              builder: (_, _) => CustomPaint(
                                                painter: NeonGradientBorderPainter(
                                                  radius: 18,
                                                  borderRadius: bubbleRadius,
                                                  strokeWidth: 1.65,
                                                  phase: _bgCtrl.value,
                                                  colors: const [Color(0xFFFDE047), Color(0xFFE879F9), Color(0xFF22D3EE), Color(0xFFA855F7)],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );

                              return Padding(
                                key: itemKey,
                                padding: const EdgeInsets.only(bottom: 8),
                                child: isMe
                                    ? Align(alignment: AlignmentDirectional.centerStart, child: bubble)
                                    : Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          bubble,
                                          const SizedBox(width: 7),
                                          GestureDetector(
                                            onTap: () => _openHangoutPlayerProfile(item),
                                            child: _avatarCircle(
                                              _avatarFor(item.player, item.avatarId),
                                              30,
                                              borderColor: tierCol,
                                              allowCustomPhoto: _isMe(item.player),
                                              photoBase64: _hangoutAvatars[item.player.trim().toLowerCase()],
                                            ),
                                          ),
                                        ],
                                      ),
                              );
                            },
                          ),
                        ),
                      ),
              if (_hangoutShowScrollDown)
                Positioned(
                  left: 14,
                  bottom: 12,
                  child: GestureDetector(
                    onTap: () {
                      _uiSound.playClick();
                      if (_hangoutScrollCtrl.hasClients) {
                        _hangoutScrollCtrl.animateTo(
                          0,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xEE4C1D95), Color(0xEE241347)]),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0x99C084FC), width: 1.1),
                        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 3))],
                      ),
                      child: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 22),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: (_authToken == null || _authToken!.isEmpty)
              ? GestureDetector(
                  onTap: () {
                    _uiSound.playClick();
                    _openAuthSheet(initialMode: 1);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xEE261844), Color(0xEE140C26)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0x66A855F7)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline_rounded, color: Color(0xFFC084FC), size: 17),
                        SizedBox(width: 8),
                        Text(
                          'برای ارسال پیام در پاتوق ثبت‌نام یا وارد شوید',
                          style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_editingHangoutItem != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0x440284C7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0x6638BDF8)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.edit_rounded, color: Color(0xFF7DD3FC), size: 15),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'در حال ویرایش پیام...',
                          style: TextStyle(color: Color(0xFFE0F2FE), fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          _hangoutCtrl.clear();
                          setState(() => _editingHangoutItem = null);
                        },
                        child: const Icon(Icons.close_rounded, color: Color(0xFFBAE6FD), size: 16),
                      ),
                    ],
                  ),
                )
              else if (_replyToTarget != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0x553B0764),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0x55C084FC)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.reply_rounded, color: Color(0xFFD8B4FE), size: 15),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'پاسخ به ${_replyToTarget!.player}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 11, fontWeight: FontWeight.w900),
                            ),
                            if (_replyToTarget!.snippet.isNotEmpty)
                              Text(
                                _replyToTarget!.snippet,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10, fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _replyToTarget = null),
                        child: const Icon(Icons.close_rounded, color: Color(0xFFC4B5FD), size: 16),
                      ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xEE22163E), Color(0xEE130C24)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0x66A855F7), width: 1.1),
                  boxShadow: const [
                    BoxShadow(color: Color(0x337C3AED), blurRadius: 14, offset: Offset(0, 3)),
                    BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 4)),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded, color: Color(0x99C084FC), size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _hangoutCtrl,
                        focusNode: _hangoutFocus,
                        maxLength: 160,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (val) => _sendHangoutMessage(text: val),
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                        decoration: const InputDecoration(
                          hintText: 'پیام خودت را بنویس...',
                          hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.2),
                          counterText: '',
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _sendHangoutMessage(text: _hangoutCtrl.text),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: const Color(0xFF2E1065),
                          boxShadow: const [
                            BoxShadow(color: Color(0x557C3AED), blurRadius: 10, offset: Offset(0, 2)),
                          ],
                        ),
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Container(
                          width: 42,
                          height: 36,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF9333EA), Color(0xFF6D28D9), Color(0xFF4C1D95)],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0x88D8B4FE), width: 1.0),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: 12,
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [Color(0x24FFFFFF), Colors.transparent],
                                      ),
                                    ),
                                  ),
                                ),
                                Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Transform.translate(
                                      offset: const Offset(0, 1),
                                      child: Icon(
                                        _editingHangoutItem != null ? Icons.check_rounded : Icons.send_rounded,
                                        color: Colors.black38,
                                        size: 17,
                                      ),
                                    ),
                                    Icon(
                                      _editingHangoutItem != null ? Icons.check_rounded : Icons.send_rounded,
                                      color: _hangoutSending ? const Color(0x99F3E8FF) : const Color(0xFFF3E8FF),
                                      size: 17,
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
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stageCard(TrackConfig cfg, BuiltTrack built, int? bestMs, bool unlocked, {VoidCallback? onTap}) {
    const envCol = Color(0xFFA855F7);
    final topEntry = _trackTopEntries[cfg.id];
    final isFirst = _trackBestRanks[cfg.id] == 1 || (topEntry != null && _isMe(topEntry.player));
    final cardAccent = envCol;
    final envLabel = cfg.env == 'dirt' ? 'نئون بنفش' : (cfg.env == 'track' ? 'پیست' : 'خیابانی');
    final lipCol = Color.lerp(cardAccent, const Color(0xFF0A0812), 0.56)!;
    const streetImgs = ['assets/images/camp_street_rain.jpg', 'assets/images/track_neon.jpg', 'assets/images/track_gp.jpg'];
    const dirtImgs = ['assets/images/track_drift.jpg', 'assets/images/hero_car.jpg'];
    const trackImgs = ['assets/images/track_weekly.jpg', 'assets/images/track_gp.jpg', 'assets/images/track_neon.jpg'];
    final pool = cfg.env == 'dirt' ? dirtImgs : (cfg.env == 'track' ? trackImgs : streetImgs);
    final imgAsset = pool[cfg.seed % pool.length];
    return GestureDetector(
      onTap: unlocked ? (onTap ?? () => _startTrack(cfg)) : null,
      child: Opacity(
        opacity: unlocked ? 1.0 : 0.45,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            color: unlocked ? lipCol : const Color(0xFF141418),
            boxShadow: [
              if (unlocked) ...[
                BoxShadow(color: cardAccent.withValues(alpha: 0.36), blurRadius: 20, offset: const Offset(0, 5)),
                BoxShadow(color: cardAccent.withValues(alpha: 0.20), blurRadius: 10, offset: const Offset(0, 2)),
              ],
              const BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 7)),
            ],
          ),
          padding: const EdgeInsets.only(bottom: 5),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: unlocked ? cardAccent.withValues(alpha: 0.78) : const Color(0xFF2C2C2E),
                width: 1.45,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.asset(imgAsset, fit: BoxFit.cover),
                  ),
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x662D1654), Color(0x30180B30), Color(0xF20B0814)],
                          stops: [0.0, 0.42, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 22,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x45E9D5FF), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  // Borderless floating neon minimap
                  Positioned(
                    top: 6,
                    right: 6,
                    child: _floatingMinimap(built, envCol),
                  ),
                  // Clean top-left environment + rank badges
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _trackTopPill(envLabel, envCol),
                        if (!cfg.id.startsWith('daily_') && (_authToken == null || _authToken!.isEmpty)) ...[
                          const SizedBox(width: 4),
                          _trackTopPill('نیاز به حساب', const Color(0xFFA855F7), icon: Icons.lock_outline_rounded),
                        ] else if (isFirst) ...[
                          const SizedBox(width: 4),
                          _trackTopPill('نفر اول', const Color(0xFFA855F7), icon: Icons.emoji_events_rounded),
                        ],
                      ],
                    ),
                  ),
                  // Bottom telemetry footer (smooth upward fade)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(9, 22, 9, 7),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Color(0xF50B0714),
                            Color(0xCC0B0714),
                            Color(0x550B0714),
                            Colors.transparent,
                          ],
                          stops: [0.0, 0.46, 0.78, 1.0],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            cfg.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.emoji_events_rounded, size: 10, color: Color(0xFFFBBF24)),
                                  const SizedBox(width: 2),
                                  Text(
                                    topEntry != null ? formatTime(topEntry.timeMs) : '--:--.--',
                                    style: const TextStyle(
                                      color: Color(0xFFFDE68A),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 9,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_rounded, size: 10, color: bestMs != null ? const Color(0xFF34D399) : const Color(0xFF94A3B8)),
                                  const SizedBox(width: 2),
                                  Text(
                                    bestMs != null ? formatTime(bestMs) : '--:--.--',
                                    style: TextStyle(
                                      color: bestMs != null ? const Color(0xFF34D399) : const Color(0xFFCBD5E1),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 9,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showCarLockedDialog(CarSkin sk, int meds) async {
    if (sk.isPremiumOnly && !_isPremium) {
      final goPremium = await _showNeonConfirmDialog(
        context,
        icon: Icons.workspace_premium_rounded,
        iconColor: const Color(0xFFFDE047),
        title: 'خودروی ویژهٔ پریمیوم',
        message: 'برای استفاده و مسابقه با «${sk.name}» و تمامی خودروهای F1، باید ابتدا حساب پریمیوم تهیه کنید.',
        confirmLabel: 'خرید پریمیوم',
        confirmBg: const Color(0xFF7C3AED),
        confirmBorder: const Color(0xFFFDE047),
        borderColors: const [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFE879F9), Color(0xFF7C3AED)],
      );
      if (goPremium == true && mounted) {
        await _openPremiumModal();
      }
      return;
    }
    await _showNeonConfirmDialog(
      context,
      icon: Icons.lock_rounded,
      iconColor: const Color(0xFFC084FC),
      title: 'خودرو قفل است',
      message: 'برای آزاد شدن «${sk.name}» به ${sk.reqMedals} مدال نیاز دارید (مدال فعلی شما: $meds).',
      confirmLabel: 'متوجه شدم',
      cancelLabel: null,
      confirmBg: const Color(0xFF6D28D9),
      confirmBorder: const Color(0xFFC084FC),
    );
  }

  Future<void> _selectAndScrollGarageCar(int index) async {
    if (index < 0 || index >= kCarSkins.length) return;
    final sk = kCarSkins[index];
    _uiSound.playClick();
    setState(() => _garagePageIdx = index);
    if ((!sk.isPremiumOnly || _isPremium) && _totalMedals >= sk.reqMedals) {
      setState(() => _selectedCarId = sk.id);
      _savePrefs();
    } else {
      unawaited(_showCarLockedDialog(sk, _totalMedals));
    }
    _garageAnimating = true;
    try {
      if (_garagePageCtrl.hasClients) {
        await _garagePageCtrl.animateToPage(
          index,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _garagePageIdx = index;
      }
    } finally {
      _garageAnimating = false;
    }
  }

  Widget _buildGarageTab() {
    final meds = _totalMedals;
    final curIdx = _garagePageIdx.clamp(0, kCarSkins.length - 1);
    final curCar = kCarSkins[curIdx];
    final idxStr = (curIdx + 1).toString().padLeft(2, '0');
    final totalStr = kCarSkins.length.toString().padLeft(2, '0');

    return Column(
      children: [
        // Top Header: Custom Neon Speed Icon + Title + Minimal Telemetry Counter
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Row(
                children: [
                  Icon(Icons.speed_rounded, color: Color(0xFFA855F7), size: 20),
                  SizedBox(width: 7),
                  Text(
                    'نمایشگاه خودرو',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ],
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                    children: [
                      TextSpan(
                        text: idxStr,
                        style: const TextStyle(
                          color: Color(0xFFC084FC),
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          shadows: [Shadow(color: Color(0x88A855F7), blurRadius: 10)],
                        ),
                      ),
                      TextSpan(
                        text: ' / $totalStr',
                        style: const TextStyle(
                          color: Color(0x77C4B5FD),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Main Horizontal Showroom Carousel (PageView)
        Expanded(
          child: PageView.builder(
            controller: _garagePageCtrl,
            itemCount: kCarSkins.length,
            physics: const BouncingScrollPhysics(),
            onPageChanged: (i) {
              if (_garageAnimating) return;
              _uiSound.playClick();
              final sk = kCarSkins[i];
              final canUse = (!sk.isPremiumOnly || _isPremium) && meds >= sk.reqMedals;
              bool shouldSave = false;
              setState(() {
                _garagePageIdx = i;
                if (canUse && _selectedCarId != sk.id) {
                  _selectedCarId = sk.id;
                  shouldSave = true;
                }
              });
              if (shouldSave) _savePrefs();
            },
            itemBuilder: (_, i) {
              final sk = kCarSkins[i];
              final unlocked = (!sk.isPremiumOnly || _isPremium) && meds >= sk.reqMedals;
              final selected = _selectedCarId == sk.id;
              final isHyper = sk.id == 'cyber_phantom' || sk.id == 'azure_viper' || sk.id.startsWith('f1_');
              final speedVal = sk.id == 'cyber_phantom' || sk.id == 'f1_gold' || sk.id == 'f1_obsidian' || sk.id == 'f1_galaxy'
                  ? 0.96
                  : (sk.id == 'azure_viper' || sk.id == 'f1_crimson' ? 0.92 : 0.85);
              final ctrlVal = sk.id == 'f1_cobalt' || sk.id == 'azure_viper' || sk.id == 'f1_obsidian' ? 0.95 : 0.88;
              final driftVal = sk.id == 'f1_violet' || sk.id == 'f1_amber' || sk.id == 'f1_galaxy' ? 0.96 : 0.87;

              return AnimatedBuilder(
                animation: _garagePageCtrl,
                builder: (context, child) {
                  double pageOffset = (i - curIdx).toDouble();
                  if (_garagePageCtrl.position.haveDimensions) {
                    pageOffset = (_garagePageCtrl.page ?? curIdx.toDouble()) - i;
                  }
                  final dist = pageOffset.abs().clamp(0.0, 1.0);
                  final scale = 1.0 - dist * 0.13;
                  final opacity = 1.0 - dist * 0.44;
                  return Transform.scale(
                    scale: scale,
                    child: Opacity(opacity: opacity, child: child),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: GestureDetector(
                    onTap: !unlocked
                        ? () {
                            _uiSound.playClick();
                            _showCarLockedDialog(sk, meds);
                          }
                        : null,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          if (selected)
                            BoxShadow(color: sk.color.withValues(alpha: 0.40), blurRadius: 26, offset: const Offset(0, 6))
                          else
                            const BoxShadow(color: Color(0x337C3AED), blurRadius: 16, offset: Offset(0, 4)),
                          const BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 10)),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(const Color(0x703A2468), sk.color.withValues(alpha: 0.48), 0.32)!,
                                  const Color(0x55140C28),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Stack(
                              children: [
                                // Showroom background shafts & perspective floor
                                Positioned.fill(
                                  child: Opacity(
                                    opacity: selected ? 0.95 : 0.50,
                                    child: CustomPaint(painter: ShowroomBgPainter(sk.color)),
                                  ),
                                ),
                                // Pulsing spotlight behind the showcase car
                                Positioned.fill(
                                  child: Center(
                                    child: AnimatedBuilder(
                                      animation: _bgCtrl,
                                      builder: (_, _) {
                                        final pulse = 0.5 + 0.5 * sin(_bgCtrl.value * 2 * pi);
                                        return Transform.scale(
                                          scale: 0.94 + pulse * 0.14,
                                          child: Container(
                                            width: 220,
                                            height: 160,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: RadialGradient(
                                                colors: [
                                                  sk.color.withValues(alpha: selected ? 0.42 : 0.22),
                                                  Colors.transparent,
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                // Top glossy highlight
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: 26,
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [Color(0x36FFFFFF), Colors.transparent],
                                      ),
                                    ),
                                  ),
                                ),
                                // Top Header inside Card: Class Badge + Name + Active Pill
                                Positioned(
                                  top: 14,
                                  left: 14,
                                  right: 14,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: sk.color.withValues(alpha: 0.22),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(color: sk.color.withValues(alpha: 0.78)),
                                              ),
                                              child: Text(
                                                isHyper ? 'S+' : 'A+',
                                                style: TextStyle(
                                                  color: Color.lerp(sk.color, Colors.white, 0.5),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                sk.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      if (selected)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(colors: [Color(0xFF34D399), Color(0xFF059669)]),
                                            borderRadius: BorderRadius.circular(99),
                                            boxShadow: const [BoxShadow(color: Color(0x6610B981), blurRadius: 8)],
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.check_rounded, size: 12, color: Colors.white),
                                              SizedBox(width: 3),
                                              Text('فعال', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900)),
                                            ],
                                          ),
                                        )
                                      else if (sk.isPremiumOnly && !_isPremium)
                                        GestureDetector(
                                          onTap: _openPremiumModal,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                                              borderRadius: BorderRadius.circular(99),
                                              boxShadow: const [BoxShadow(color: Color(0x66FBBF24), blurRadius: 10)],
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.lock_rounded, size: 11, color: Color(0xFF2E1065)),
                                                SizedBox(width: 3),
                                                Text('پریمیوم', style: TextStyle(color: Color(0xFF2E1065), fontSize: 9.5, fontWeight: FontWeight.w900)),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                // Giant Showcase Car in Center
                                Positioned(
                                  top: 48,
                                  bottom: 84,
                                  left: 14,
                                  right: 14,
                                  child: ClipRect(
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        // Ground contact shadow
                                        Positioned(
                                          bottom: 14,
                                          child: Container(
                                            width: 165,
                                            height: 22,
                                            decoration: const BoxDecoration(
                                              shape: BoxShape.circle,
                                              boxShadow: [BoxShadow(color: Color(0xAA000000), blurRadius: 22, spreadRadius: 4)],
                                            ),
                                          ),
                                        ),
                                        KeyedSubtree(
                                          key: ValueKey(sk.id),
                                          child: sk.isoAsset != null
                                              ? Transform.scale(
                                                  scale: 0.96,
                                                  child: Image.asset(sk.isoAsset!, fit: BoxFit.contain),
                                                )
                                              : SizedBox(
                                                  width: 110,
                                                  height: 175,
                                                  child: AnimatedBuilder(
                                                    animation: _bgCtrl,
                                                    builder: (_, _) => Transform.rotate(
                                                      angle: -pi / 2 + 0.04 * sin(_bgCtrl.value * 2 * pi),
                                                      child: Transform.scale(
                                                        scale: 1.85,
                                                        child: CustomPaint(
                                                          painter: SingleCarPainter(sk, animPhase: _bgCtrl.value),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                        ),
                                        if (!unlocked)
                                          Positioned(
                                            bottom: 8,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xDD120B22),
                                                borderRadius: BorderRadius.circular(99),
                                                border: Border.all(color: const Color(0xCCFBBF24), width: 1.3),
                                                boxShadow: const [BoxShadow(color: Color(0x66FBBF24), blurRadius: 14)],
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.lock_rounded, color: Color(0xFFFDE047), size: 14),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    sk.isPremiumOnly && !_isPremium
                                                        ? 'قفل • نیاز به حساب پریمیوم'
                                                        : 'قفل • نیاز به ${sk.reqMedals} مدال',
                                                    style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 10.5, fontWeight: FontWeight.w900),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                // Smooth Faded Bottom Specs & Description
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(14, 22, 14, 14),
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: [
                                          Color(0xEE0B0714),
                                          Color(0xAA0B0714),
                                          Colors.transparent,
                                        ],
                                        stops: [0.0, 0.62, 1.0],
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          sk.desc,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Color(0xFFD4D4D8), fontSize: 10.5, fontWeight: FontWeight.w600),
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            _miniSpecBar('سرعت', speedVal, sk.color),
                                            const SizedBox(width: 10),
                                            _miniSpecBar('کنترل', ctrlVal, const Color(0xFF38BDF8)),
                                            const SizedBox(width: 10),
                                            _miniSpecBar('دریفت', driftVal, const Color(0xFFC084FC)),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                // Neon Gradient Border
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: NeonGradientBorderPainter(
                                        radius: 26,
                                        strokeWidth: selected ? 2.0 : 1.25,
                                        colors: selected
                                            ? [
                                                const Color(0xFFF3E8FF),
                                                sk.color,
                                                const Color(0xFF6D28D9),
                                                const Color(0xFFC084FC),
                                              ]
                                            : [
                                                const Color(0x77E9D5FF),
                                                sk.color.withValues(alpha: 0.45),
                                                const Color(0x334C1D95),
                                                const Color(0x55A78BFA),
                                              ],
                                      ),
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
                ),
              );
            },
          ),
        ),

        // Sleek Tappable Showroom Dot Indicator
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(kCarSkins.length, (i) {
              final sel = _garagePageIdx == i;
              return GestureDetector(
                onTap: () => _selectAndScrollGarageCar(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: sel ? 24 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: sel ? const Color(0xFFA855F7) : const Color(0x44C4B5FD),
                    boxShadow: sel
                        ? const [BoxShadow(color: Color(0x88A855F7), blurRadius: 8)]
                        : null,
                  ),
                ),
              );
            }),
          ),
        ),

        // Bottom Race CTA with Current Car
        Builder(
          builder: (_) {
            final curUnlocked = (!curCar.isPremiumOnly || _isPremium) && meds >= curCar.reqMedals;
            final isPremLocked = curCar.isPremiumOnly && !_isPremium;
            return Padding(
              padding: const EdgeInsets.fromLTRB(32, 4, 32, 16),
              child: GestureDetector(
                onTap: () {
                  if (curUnlocked) {
                    _startTrack(getDailyConfig(0));
                  } else {
                    _uiSound.playClick();
                    _showCarLockedDialog(curCar, meds);
                  }
                },
                child: isPremLocked
                    ? AnimatedBuilder(
                        animation: _bgCtrl,
                        builder: (_, _) {
                          final t = _bgCtrl.value;
                          final h1 = (t * 360.0) % 360.0;
                          final h2 = (h1 + 95.0) % 360.0;
                          final h3 = (h1 + 195.0) % 360.0;
                          final h4 = (h1 + 290.0) % 360.0;
                          final c1 = HSVColor.fromAHSV(1.0, h1, 0.88, 1.0).toColor();
                          final c2 = HSVColor.fromAHSV(1.0, h2, 0.88, 1.0).toColor();
                          final c3 = HSVColor.fromAHSV(1.0, h3, 0.88, 1.0).toColor();
                          final c4 = HSVColor.fromAHSV(1.0, h4, 0.88, 1.0).toColor();
                          final shift = sin(t * 2 * pi);
                          return Container(
                            height: 46,
                            padding: const EdgeInsets.all(1.8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              gradient: LinearGradient(
                                begin: Alignment(-1.0 + shift * 0.5, -1.0),
                                end: Alignment(1.0 - shift * 0.5, 1.0),
                                colors: [c1, c2, c3, c4],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: c1.withValues(alpha: 0.42),
                                  blurRadius: 16,
                                  offset: const Offset(-2, 3),
                                ),
                                BoxShadow(
                                  color: c3.withValues(alpha: 0.36),
                                  blurRadius: 16,
                                  offset: const Offset(2, 3),
                                ),
                              ],
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(13.2),
                                gradient: LinearGradient(
                                  begin: Alignment(-0.9 + shift * 0.6, -1.0),
                                  end: Alignment(0.9 - shift * 0.6, 1.0),
                                  colors: [
                                    Color.lerp(const Color(0xFF120A24), c1, 0.24)!,
                                    const Color(0xFF0E081C),
                                    Color.lerp(const Color(0xFF120A24), c3, 0.24)!,
                                  ],
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.workspace_premium_rounded,
                                    color: Color.lerp(Colors.white, c2, 0.35),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'مسابقه با ${curCar.name} (پریمیوم)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    : Container(
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: curUnlocked
                                ? [
                                    Color.lerp(const Color(0xFFA855F7), curCar.color, 0.25)!,
                                    const Color(0xFF6D28D9),
                                  ]
                                : const [Color(0xFF334155), Color(0xFF1E293B)],
                          ),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: curUnlocked ? const Color(0x88E9D5FF) : const Color(0x6694A3B8),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: curUnlocked ? const Color(0x667C3AED) : const Color(0x33000000),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              curUnlocked ? Icons.sports_score_rounded : Icons.lock_rounded,
                              color: curUnlocked ? Colors.white : const Color(0xFFCBD5E1),
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              curUnlocked ? 'مسابقه با ${curCar.name}' : 'قفل • نیاز به ${curCar.reqMedals} مدال',
                              style: TextStyle(
                                color: curUnlocked ? Colors.white : const Color(0xFFE2E8F0),
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _miniSpecBar(String label, double val, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2.5),
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0x44000000),
              borderRadius: BorderRadius.circular(99),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerRight,
              widthFactor: val.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: 5)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeaderboardTab() {
    final options = [
      getDailyConfig(0),
      getWeeklyConfig(),
      ...kAlwaysOnModes,
      ...kCampaignStages,
    ];
    final currentTrack = options.firstWhere((t) => t.id == _lbTrackId, orElse: () => options.first);
    final builtTrack = _cachedBuildTrack(currentTrack);
    const envCol = Color(0xFFA855F7);
    final envLabel = currentTrack.env == 'dirt' ? 'نئون بنفش' : (currentTrack.env == 'track' ? 'پیست' : 'خیابانی');
    final myIdx = _lbEntries.indexWhere((e) => _isMe(e.player));
    final int? myRank = myIdx != -1 ? (myIdx + 1) : _trackBestRanks[currentTrack.id];
    final int? myTimeMs = myIdx != -1 ? _lbEntries[myIdx].timeMs : _bestTimes[currentTrack.id];
    final int top100Count = _lbEntries.length.clamp(0, 100);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(14, 8, 14, (!_lbLoading && _lbEntries.length > 3) ? 0 : 24),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
        // Header: Glassmorphic Track Picker + Refresh Button
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () {
                  _uiSound.playClick();
                  _openTrackPickerSheet(options);
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(const Color(0x662B1E4A), envCol.withValues(alpha: 0.25), 0.25)!,
                            const Color(0x55120B22),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: NeonGradientBorderPainter(
                                radius: 18,
                                strokeWidth: 1.35,
                                colors: [
                                  const Color(0x99E9D5FF),
                                  envCol.withValues(alpha: 0.65),
                                  const Color(0x444C1D95),
                                  const Color(0x88A78BFA),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xAA0B0914),
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(color: envCol.withValues(alpha: 0.45), width: 1.1),
                                  ),
                                  child: CustomPaint(painter: TrackPreviewPainter(builtTrack, strokeColor: envCol)),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        currentTrack.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(shape: BoxShape.circle, color: envCol),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            envLabel,
                                            style: TextStyle(color: envCol, fontSize: 10.5, fontWeight: FontWeight.w800),
                                          ),
                                          if (_lbEntries.isNotEmpty) ...[
                                            const Text(' • ', style: TextStyle(color: Color(0x66FFFFFF), fontSize: 10)),
                                            Text(
                                              '${_lbEntries.length} رکورد',
                                              style: const TextStyle(color: Color(0xAAC4B5FD), fontSize: 10.5, fontWeight: FontWeight.w700),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0x22A78BFA),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: const Icon(Icons.keyboard_arrow_down_rounded, color: Color(0xFFD8B4FE), size: 20),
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
            ),
            const SizedBox(width: 9),
            GestureDetector(
              onTap: () {
                _uiSound.playClick();
                _loadLeaderboard(_lbTrackId, forceRefresh: true);
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    width: 54,
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0x662B1E4A), Color(0x55120B22)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: NeonGradientBorderPainter(
                              radius: 18,
                              strokeWidth: 1.35,
                              colors: const [
                                Color(0x88E9D5FF),
                                Color(0x55A78BFA),
                                Color(0x334C1D95),
                                Color(0x77C084FC),
                              ],
                            ),
                          ),
                        ),
                        const Icon(Icons.refresh_rounded, color: Color(0xFFD8B4FE), size: 22),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Guest Auth Banner (Glassmorphic)
        if (_authToken == null || _authToken!.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0x663B2563), Color(0x44160F29)],
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: CustomPaint(
                          painter: NeonGradientBorderPainter(
                            radius: 18,
                            strokeWidth: 1.25,
                            colors: [
                              Color(0xAAFBBF24),
                              Color(0x88A78BFA),
                              Color(0x446D28D9),
                              Color(0x88F59E0B),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: const Color(0x28FBBF24),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0x66FBBF24)),
                              ),
                              child: const Icon(Icons.verified_user_rounded, color: Color(0xFFFBBF24), size: 19),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'برای ثبت رسمی رکوردها و حضور در لیگ، حساب بسازید',
                                style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () {
                                _uiSound.playClick();
                                _openAuthSheet(initialMode: 1);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF7C3AED)]),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0x66E9D5FF)),
                                ),
                                child: const Text('ثبت‌نام', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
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

        if (_lbLoading)
          const Center(child: Padding(padding: EdgeInsets.all(36), child: CircularProgressIndicator(color: Color(0xFFA855F7))))
        else if (_lbError && _lbEntries.isEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0x482B1E4A), Color(0x33120B22)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0x55FB7185), width: 1.2),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.wifi_off_rounded, color: Color(0xFFFB7185), size: 38),
                    const SizedBox(height: 10),
                    const Text(
                      'اتصال اینترنت برقرار نیست',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'لطفاً اینترنت خود را بررسی کنید و در صورت فعال بودن ابزار تغییر آی‌پی یا پروکسی، آن را خاموش کرده و دوباره تلاش کنید.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w600, fontSize: 11.5),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      ),
                      onPressed: () {
                        _uiSound.playClick();
                        _loadLeaderboard(_lbTrackId);
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('تلاش مجدد', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                    ),
                  ],
                ),
              ),
            ),
          )
        else if (_lbEntries.isEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0x482B1E4A), Color(0x33120B22)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0x44A78BFA), width: 1.2),
                ),
                child: Column(
                  children: const [
                    Icon(Icons.emoji_events_outlined, color: Color(0xFFA78BFA), size: 38),
                    SizedBox(height: 10),
                    Text(
                      'پیست هنوز دست‌نخورده‌ست؛ اولین نفر باش که اسمشو اینجا حک می‌کنه!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFD4D4D8), fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 8,
                right: 16,
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x44FBBF24), Color(0x00FBBF24)]),
                  ),
                ),
              ),
              Positioned(
                top: 60,
                left: 14,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x557C3AED), Color(0x007C3AED)]),
                  ),
                ),
              ),
              Column(
                children: [
                  // Top-3 Podium Showcase
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: _lbEntries.length >= 2
                              ? GestureDetector(
                                  onTap: () => _openRivalProfileSheet(_lbEntries[1], 2, currentTrack),
                                  child: _podiumCard(_lbEntries[1], 2, const Color(0xFFE2E8F0), '🥈', 142),
                                )
                              : const SizedBox(),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openRivalProfileSheet(_lbEntries[0], 1, currentTrack),
                            child: _podiumCard(_lbEntries[0], 1, const Color(0xFFFBBF24), '👑', 162),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _lbEntries.length >= 3
                              ? GestureDetector(
                                  onTap: () => _openRivalProfileSheet(_lbEntries[2], 3, currentTrack),
                                  child: _podiumCard(_lbEntries[2], 3, const Color(0xFFFB923C), '🥉', 132),
                                )
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),

                  // My Current Rank Pill (works for Top 100 and also ranks > 100 like #760)
                  if (myRank != null && myTimeMs != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(15),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0x557C3AED), Color(0x332E1065)],
                              ),
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Stack(
                              children: [
                                const Positioned.fill(
                                  child: CustomPaint(
                                    painter: NeonGradientBorderPainter(
                                      radius: 15,
                                      strokeWidth: 1.2,
                                      colors: [
                                        Color(0xAAE9D5FF),
                                        Color(0x88A855F7),
                                        Color(0x446D28D9),
                                        Color(0x88C084FC),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                                  child: Row(
                                    children: [
                                      Icon(
                                        myRank == 1 ? Icons.workspace_premium_rounded : Icons.speed_rounded,
                                        color: myRank == 1 ? const Color(0xFFFBBF24) : const Color(0xFFD8B4FE),
                                        size: 19,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          myRank == 1
                                              ? 'شما صدرنشین این پیست هستید!'
                                              : 'رتبه فعلی شما در این پیست: #$myRank',
                                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0x2834D399),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: const Color(0x5534D399)),
                                        ),
                                        child: Text(
                                          formatTime(myTimeMs),
                                          style: const TextStyle(
                                            color: Color(0xFF34D399),
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11,
                                            fontFeatures: [FontFeature.tabularFigures()],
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

                ],
              ),
            ],
          ),
              ],
            ),
          ),
        ),
        if (!_lbLoading && top100Count > 3)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            sliver: SliverList.builder(
              itemCount: top100Count - 3,
              itemBuilder: (_, idx) => _buildLeaderboardRow(idx + 3, _lbEntries[idx + 3], currentTrack),
            ),
          ),
      ],
    );
  }

  void _openRivalProfileSheet(LeaderboardEntry e, int rank, TrackConfig track) {
    _uiSound.playClick();
    final isMe = _isMe(e.player);
    final av = _avatarFor(e.player, e.avatarId);
    final car = kCarSkins.firstWhere((c) => c.id == e.car, orElse: () => kCarSkins.first);
    final myBest = _bestTimes[track.id];
    final rankColor = rank == 1
        ? const Color(0xFFFBBF24)
        : (rank == 2 ? const Color(0xFFE2E8F0) : (rank == 3 ? const Color(0xFFFB923C) : const Color(0xFFA855F7)));
    String? diffText;
    Color diffColor = const Color(0xFF94A3B8);
    if (!isMe && myBest != null) {
      final diffMs = myBest - e.timeMs;
      if (diffMs > 0) {
        diffText = '${(diffMs / 1000).toStringAsFixed(2)}s سریع‌تر از شما';
        diffColor = const Color(0xFFFB7185);
      } else if (diffMs < 0) {
        diffText = '${(-diffMs / 1000).toStringAsFixed(2)}s کندتر از شما';
        diffColor = const Color(0xFF34D399);
      } else {
        diffText = 'هم‌زمان با رکورد شما';
        diffColor = const Color(0xFFC084FC);
      }
    }

    final rivalFuture = isMe ? null : ApiService.getPlayerProfile(e.player);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 20),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF21143B), Color(0xFF100A1E)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(top: BorderSide(color: Color(0x99C084FC), width: 1.5)),
          ),
          child: SingleChildScrollView(
            child: FutureBuilder(
            future: rivalFuture,
            builder: (context, snap) {
              final stats = snap.data;
              final tierTitle = isMe
                  ? _driverTier(_totalMedals).title
                  : (stats?.driverTier ?? 'راننده پیست');
              final medalsCount = isMe ? _totalMedals : (stats?.totalMedals ?? 0);
              final firsts = isMe
                  ? _trackBestRanks.values.where((r) => r == 1).length
                  : (stats?.firsts ?? 0);
              final seconds = isMe
                  ? _trackBestRanks.values.where((r) => r == 2).length
                  : (stats?.seconds ?? 0);
              final thirds = isMe
                  ? _trackBestRanks.values.where((r) => r == 3).length
                  : (stats?.thirds ?? 0);
              final tierCol = _kDriverTiers
                  .firstWhere((t) => t.title == tierTitle, orElse: () => _kDriverTiers.first)
                  .color;
              final loadingStats = !isMe && snap.connectionState == ConnectionState.waiting;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _avatarCircle(
                        av,
                        58,
                        borderColor: rankColor,
                        allowCustomPhoto: isMe,
                        photoBase64: e.avatarPhoto,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    isMe ? _playerName : e.player,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                if (e.isPremium || (isMe && _isPremium)) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    padding: const EdgeInsets.all(1.5),
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      boxShadow: [BoxShadow(color: Color(0xAAE879F9), blurRadius: 10)],
                                    ),
                                    child: const Icon(Icons.verified_rounded, color: Color(0xFFE879F9), size: 15.5),
                                  ),
                                ],
                  if (isMe) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0x33A855F7),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0x66C084FC)),
                                    ),
                                    child: const Text('شما', style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 9.5, fontWeight: FontWeight.w900)),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: tierCol.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: tierCol.withValues(alpha: 0.55), width: 0.9),
                                  ),
                                  child: Text(
                                    tierTitle,
                                    style: TextStyle(color: tierCol, fontSize: 9.5, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 10.5, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: rankColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: rankColor.withValues(alpha: 0.72), width: 1.2),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            '#$rank',
                            style: TextStyle(
                              color: rankColor,
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0x66160E29),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0x44A855F7)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text('زمان ثبت‌شده', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 3),
                                Text(
                                  formatTime(e.timeMs),
                                  style: const TextStyle(
                                    color: Color(0xFF34D399),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                if (diffText != null) ...[
                                  const SizedBox(height: 2),
                                  Text(diffText, style: TextStyle(color: diffColor, fontSize: 9.5, fontWeight: FontWeight.w800)),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0x66160E29),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0x44A855F7)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text('خودروی مسابقه', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(shape: BoxShape.circle, color: car.color),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        car.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  rank == 1 ? 'دارنده شبح پیست' : 'ثبت‌شده در جدول',
                                  style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (loadingStats)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFA855F7)),
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        _profileStatBox(
                          'سطح راننده',
                          tierTitle,
                          tierCol,
                          Icons.military_tech_rounded,
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                        const SizedBox(width: 8),
                        _profileStatBox(
                          'کل مدال‌ها',
                          '$medalsCount',
                          const Color(0xFFFBBF24),
                          Icons.star_rounded,
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _podiumStatBox(
                          'اول',
                          firsts,
                          const Color(0xFFFBBF24),
                          '🥇',
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                        const SizedBox(width: 8),
                        _podiumStatBox(
                          'دوم',
                          seconds,
                          const Color(0xFFE2E8F0),
                          '🥈',
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                        const SizedBox(width: 8),
                        _podiumStatBox(
                          'سوم',
                          thirds,
                          const Color(0xFFFB923C),
                          '🥉',
                          bgColor: const Color(0x66160E29),
                          borderColor: const Color(0x44A855F7),
                          radius: 14,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _startTrack(track);
                      },
                      icon: const Icon(Icons.sports_score_rounded, size: 19),
                      label: Text(
                        isMe ? 'تکرار مسابقه در این پیست' : 'رقابت در این پیست',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                      ),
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

  Widget _buildLeaderboardRow(int i, LeaderboardEntry r, TrackConfig track) {
    final isMe = _isMe(r.player);
    return GestureDetector(
      onTap: () => _openRivalProfileSheet(r, i + 1, track),
      child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isMe
              ? const [Color(0x704C1D95), Color(0x551E1038)]
              : const [Color(0x5524193E), Color(0x40120B22)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isMe ? const Color(0xCCA855F7) : const Color(0x38A78BFA),
          width: isMe ? 1.4 : 1.0,
        ),
        boxShadow: [
          if (isMe)
            const BoxShadow(color: Color(0x38A855F7), blurRadius: 12, offset: Offset(0, 3)),
          const BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isMe
                      ? const [Color(0x55A855F7), Color(0x336D28D9)]
                      : const [Color(0x22FFFFFF), Color(0x0DFFFFFF)],
                ),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: isMe ? const Color(0x99C084FC) : const Color(0x28FFFFFF)),
              ),
              child: Text(
                '#${i + 1}',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: isMe ? const Color(0xFFE9D5FF) : const Color(0xFFA1A1AA),
                  fontWeight: FontWeight.w900,
                  fontSize: 11.5,
                ),
              ),
            ),
            const SizedBox(width: 9),
            _avatarCircle(
              _avatarFor(r.player, r.avatarId),
              34,
              borderColor: isMe ? const Color(0xFFA855F7) : const Color(0x44FFFFFF),
              allowCustomPhoto: isMe,
              photoBase64: r.avatarPhoto,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      isMe ? _playerName : r.player,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isMe ? const Color(0xFFE9D5FF) : Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (r.isPremium) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.verified_rounded, color: Color(0xFFFBBF24), size: 14),
                  ],
                  if (isMe) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0x33A855F7),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0x66C084FC)),
                      ),
                      child: const Text(
                        'شما',
                        style: TextStyle(color: Color(0xFFE9D5FF), fontSize: 9.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0x2034D399),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0x4434D399)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timer_outlined, color: Color(0xFF34D399), size: 12),
                  const SizedBox(width: 4),
                  Text(
                    formatTime(r.timeMs),
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
  void _openTrackPickerSheet(List<TrackConfig> tracks) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Theme(
        data: Theme.of(context).copyWith(
          textTheme: Theme.of(context).textTheme.apply(fontFamily: 'Peyda'),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.72),
                padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).padding.bottom + 20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xEE1F1635), Color(0xF50F0B1A)],
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border(top: BorderSide(color: Color(0x66C084FC), width: 1.2)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(color: const Color(0x66A78BFA), borderRadius: BorderRadius.circular(99)),
                    ),
                    const Text('انتخاب پیست جدول رکوردها', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: tracks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final cfg = tracks[i];
                          final built = _cachedBuildTrack(cfg);
                          final sel = cfg.id == _lbTrackId;
                          final envCol = cfg.env == 'dirt'
                              ? const Color(0xFFFBBF24)
                              : (cfg.env == 'track' ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
                          final envLabel = cfg.env == 'dirt' ? 'نئون بنفش' : (cfg.env == 'track' ? 'پیست' : 'خیابانی');
                          return GestureDetector(
                            onTap: () {
                              _uiSound.playClick();
                              Navigator.pop(ctx);
                              _loadLeaderboard(cfg.id);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(15),
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: sel
                                        ? const [Color(0x557C3AED), Color(0x332E1065)]
                                        : const [Color(0x4424193E), Color(0x28120B22)],
                                  ),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: NeonGradientBorderPainter(
                                          radius: 15,
                                          strokeWidth: sel ? 1.4 : 1.0,
                                          colors: sel
                                              ? [const Color(0xCCE9D5FF), envCol, const Color(0x666D28D9), const Color(0xAAC084FC)]
                                              : const [Color(0x44E9D5FF), Color(0x22A78BFA), Color(0x144C1D95), Color(0x30A78BFA)],
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xAA0B0914),
                                              borderRadius: BorderRadius.circular(11),
                                              border: Border.all(color: envCol.withValues(alpha: 0.45)),
                                            ),
                                            child: AnimatedBuilder(
        animation: _bgCtrl,
        builder: (_, _) => CustomPaint(
          painter: TrackPreviewPainter(built, strokeColor: envCol, tracePhase: _bgCtrl.value),
        ),
      ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(cfg.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                                                const SizedBox(height: 2),
                                                Text(envLabel, style: TextStyle(color: envCol, fontWeight: FontWeight.w700, fontSize: 10.5)),
                                              ],
                                            ),
                                          ),
                                          if (sel) const Icon(Icons.check_circle_rounded, color: Color(0xFFC084FC), size: 20),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _podiumCard(LeaderboardEntry e, int rank, Color color, String badge, double height) {
    final isMe = _isMe(e.player);
    final av = _avatarFor(e.player, e.avatarId);
    final isFirst = rank == 1;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: isFirst ? 0.34 : 0.18),
            blurRadius: isFirst ? 20 : 12,
            offset: const Offset(0, 4),
          ),
          const BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            constraints: BoxConstraints(minHeight: height),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(const Color(0x662B1E4A), color.withValues(alpha: isFirst ? 0.42 : 0.28), isFirst ? 0.34 : 0.22)!,
                  const Color(0x44120B22),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Stack(
              children: [
                if (isFirst)
                  Positioned(
                    top: -18,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                // Subtle F1-style English ordinal watermark in card background
                Positioned(
                  top: 4,
                  right: 8,
                  child: IgnorePointer(
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        rank == 1 ? '1ST' : (rank == 2 ? '2ND' : '3RD'),
                        style: TextStyle(
                          color: color.withValues(alpha: isFirst ? 0.14 : 0.10),
                          fontSize: isFirst ? 32 : 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.2,
                          height: 1.0,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: NeonGradientBorderPainter(
                      radius: 20,
                      strokeWidth: isFirst ? 1.65 : 1.25,
                      colors: [
                        Colors.white.withValues(alpha: isFirst ? 0.85 : 0.60),
                        color.withValues(alpha: isFirst ? 0.95 : 0.72),
                        const Color(0x554C1D95),
                        color.withValues(alpha: isFirst ? 0.75 : 0.45),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomCenter,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: _avatarCircle(
                                av,
                                isFirst ? 48 : 40,
                                borderColor: color.withValues(alpha: isFirst ? 0.92 : 0.72),
                                allowCustomPhoto: isMe,
                                photoBase64: e.avatarPhoto,
                              ),
                            ),
                            Container(
                              width: isFirst ? 25 : 22,
                              height: isFirst ? 25 : 22,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF140C24),
                                boxShadow: [
                                  BoxShadow(
                                    color: color.withValues(alpha: isFirst ? 0.65 : 0.38),
                                    blurRadius: isFirst ? 11 : 7,
                                    offset: const Offset(0, 2),
                                  ),
                                  const BoxShadow(color: Colors.black87, blurRadius: 5, offset: Offset(0, 3)),
                                ],
                              ),
                              padding: const EdgeInsets.all(2),
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color.lerp(color, Colors.black, 0.45),
                                ),
                                padding: const EdgeInsets.only(bottom: 2.2),
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color.lerp(color, Colors.white, 0.68)!,
                                        color,
                                        Color.lerp(color, Colors.black, 0.22)!,
                                      ],
                                      stops: const [0.0, 0.48, 1.0],
                                    ),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.78), width: 1.0),
                                  ),
                                  child: Text(
                                    '$rank',
                                    style: TextStyle(
                                      color: const Color(0xFF140C24),
                                      fontWeight: FontWeight.w900,
                                      fontSize: isFirst ? 11.5 : 10.5,
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                isMe ? _playerName : e.player,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: isMe ? const Color(0xFFE9D5FF) : Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: isFirst ? 12 : 11,
                                ),
                              ),
                            ),
                            if (e.isPremium) ...[
                              const SizedBox(width: 3),
                              const Icon(Icons.verified_rounded, color: Color(0xFFFBBF24), size: 12),
                            ],
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0x660B0914),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: color.withValues(alpha: 0.48), width: 0.9),
                          ),
                          child: Text(
                            formatTime(e.timeMs),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w900,
                              fontSize: isFirst ? 10.5 : 9.8,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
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
}

class _DailyChallengePill extends StatefulWidget {
  final bool playedToday;
  final VoidCallback onTap;
  final VoidCallback? onDayChanged;

  const _DailyChallengePill({
    required this.playedToday,
    required this.onTap,
    this.onDayChanged,
  });

  @override
  State<_DailyChallengePill> createState() => _DailyChallengePillState();
}

class _DailyChallengePillState extends State<_DailyChallengePill> {
  Timer? _timer;
  late Duration _remaining;
  late int _lastDay;

  @override
  void initState() {
    super.initState();
    _lastDay = tehranNow().day;
    _remaining = _calcRemaining();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = tehranNow();
      if (now.day != _lastDay) {
        _lastDay = now.day;
        widget.onDayChanged?.call();
      }
      setState(() => _remaining = _calcRemaining());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Duration _calcRemaining() {
    final now = tehranNow();
    final nextMidnight = DateTime.utc(now.year, now.month, now.day + 1);
    final diff = nextMidnight.difference(now);
    return diff.isNegative ? Duration.zero : diff;
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.playedToday;
    const bevelColor = Color(0xFF4C1D95);
    const borderColor = Color(0xCCF3E8FF);
    const glowColor = Color(0x70A855F7);
    final accentColor = done ? const Color(0xFF34D399) : const Color(0xFFFBBF24);
    final progress = (_remaining.inSeconds / 86400.0).clamp(0.0, 1.0);
    final h = _remaining.inHours.toString().padLeft(2, '0');
    final m = (_remaining.inMinutes % 60).toString().padLeft(2, '0');
    final s = (_remaining.inSeconds % 60).toString().padLeft(2, '0');

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: bevelColor,
          boxShadow: const [
            BoxShadow(color: glowColor, blurRadius: 16, offset: Offset(0, 4)),
            BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 6)),
          ],
        ),
        padding: const EdgeInsets.only(bottom: 4.5),
        child: Container(
          height: 41,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF53288E), Color(0xFF2E1752), Color(0xFF150B29)],
            ),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: borderColor, width: 1.45),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 17,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x3DFFFFFF), Colors.transparent],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 2, 7, 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: CustomPaint(
                          painter: TimerRingPainter(progress: progress, color: accentColor),
                          child: Center(
                            child: Icon(
                              done ? Icons.check_rounded : Icons.bolt_rounded,
                              color: accentColor,
                              size: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: accentColor,
                                  boxShadow: [BoxShadow(color: accentColor.withValues(alpha: 0.8), blurRadius: 5)],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                done ? 'چالش بعدی' : 'پایان چالش',
                                style: const TextStyle(
                                  color: Color(0xFFD8B4FE),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 8.8,
                                  height: 1.05,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text.rich(
                              TextSpan(
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11.5,
                                  height: 1.1,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                  shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
                                ),
                                children: [
                                  TextSpan(text: h),
                                  TextSpan(text: ':', style: TextStyle(color: accentColor)),
                                  TextSpan(text: m),
                                  TextSpan(text: ':', style: TextStyle(color: accentColor)),
                                  TextSpan(text: s),
                                ],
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
    );
  }
}

class _RgbUnderglowPainter extends CustomPainter {
  final double phase;
  const _RgbUnderglowPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    final p = 0.5 + 0.5 * sin(phase * 2 * pi);
    final baseHue = (phase * 360) % 360;
    final c1 = HSVColor.fromAHSV(1.0, baseHue, 0.95, 1.0).toColor();
    final c2 = HSVColor.fromAHSV(1.0, (baseHue + 90) % 360, 0.95, 1.0).toColor();
    final c3 = HSVColor.fromAHSV(1.0, (baseHue + 180) % 360, 0.95, 1.0).toColor();
    final c4 = HSVColor.fromAHSV(1.0, (baseHue + 270) % 360, 0.95, 1.0).toColor();

    final rect = Rect.fromLTWH(1, 2, size.width - 2, size.height - 4);
    canvas.drawOval(
      rect,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(phase * 2 * pi),
          colors: [
            c1.withValues(alpha: 0.46 + 0.14 * p),
            c2.withValues(alpha: 0.46 + 0.14 * p),
            c3.withValues(alpha: 0.46 + 0.14 * p),
            c4.withValues(alpha: 0.46 + 0.14 * p),
            c1.withValues(alpha: 0.46 + 0.14 * p),
          ],
        ).createShader(rect)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );

    final innerRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: (size.width - 6) * 0.72,
      height: (size.height - 4) * 0.56,
    );
    canvas.drawOval(
      innerRect,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(phase * 2 * pi),
          colors: [
            c1.withValues(alpha: 0.62 + 0.12 * p),
            c2.withValues(alpha: 0.62 + 0.12 * p),
            c3.withValues(alpha: 0.62 + 0.12 * p),
            c4.withValues(alpha: 0.62 + 0.12 * p),
            c1.withValues(alpha: 0.62 + 0.12 * p),
          ],
        ).createShader(innerRect)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  @override
  bool shouldRepaint(covariant _RgbUnderglowPainter oldDelegate) => oldDelegate.phase != phase;
}

class _Press3DCard extends StatefulWidget {
  final Color lipColor;
  final Color accentColor;
  final double radius;
  final double glowAlpha;
  final VoidCallback onTap;
  final Widget child;

  const _Press3DCard({
    required this.lipColor,
    required this.accentColor,
    required this.radius,
    this.glowAlpha = 0.36,
    required this.onTap,
    required this.child,
  });

  @override
  State<_Press3DCard> createState() => _Press3DCardState();
}

class _Press3DCardState extends State<_Press3DCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.968 : 1.0,
        duration: const Duration(milliseconds: 95),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 95),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(top: _pressed ? 3.5 : 0.0, bottom: _pressed ? 1.5 : 5.0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            color: widget.lipColor,
            boxShadow: [
              BoxShadow(
                color: widget.accentColor.withValues(alpha: _pressed ? widget.glowAlpha * 0.55 : widget.glowAlpha),
                blurRadius: _pressed ? 14 : 24,
                offset: Offset(0, _pressed ? 2 : 5),
              ),
              BoxShadow(
                color: widget.accentColor.withValues(alpha: 0.20),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
              BoxShadow(
                color: Colors.black87,
                blurRadius: _pressed ? 7 : 14,
                offset: Offset(0, _pressed ? 3 : 7),
              ),
            ],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _QuickActionArcadeCard extends StatefulWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final IconData? subtitleIcon;
  final String? badge;
  final Animation<double> pulseAnim;
  final VoidCallback onTap;

  const _QuickActionArcadeCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.subtitleIcon,
    this.badge,
    required this.pulseAnim,
    required this.onTap,
  });

  @override
  State<_QuickActionArcadeCard> createState() => _QuickActionArcadeCardState();
}

class _QuickActionArcadeCardState extends State<_QuickActionArcadeCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final iconColor = widget.iconColor;
    final lipColor = Color.lerp(iconColor, const Color(0xFF0A0812), 0.56)!;
    final topGloss = Color.lerp(Colors.white, iconColor, 0.35)!.withValues(alpha: 0.28);
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.968 : 1.0,
        duration: const Duration(milliseconds: 95),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 95),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(top: _pressed ? 3.5 : 0.0, bottom: _pressed ? 1.5 : 5.0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            color: lipColor,
            boxShadow: [
              BoxShadow(
                color: iconColor.withValues(alpha: _pressed ? 0.22 : 0.38),
                blurRadius: _pressed ? 12 : 22,
                offset: Offset(0, _pressed ? 2 : 5),
              ),
              BoxShadow(
                color: iconColor.withValues(alpha: 0.22),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
              BoxShadow(
                color: Colors.black87,
                blurRadius: _pressed ? 7 : 14,
                offset: Offset(0, _pressed ? 3 : 7),
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(const Color(0xFF231C3D), iconColor, 0.25)!,
                  Color.lerp(const Color(0xFF171026), iconColor, 0.09)!,
                  const Color(0xFF0E0B1A),
                ],
              ),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: iconColor.withValues(alpha: _pressed ? 0.95 : 0.78),
                width: 1.45,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  // Top glossy 3D highlight rim
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 22,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [topGloss, Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  // Soft pulsing ambient glow behind the icon
                  Positioned(
                    top: -12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: AnimatedBuilder(
                        animation: widget.pulseAnim,
                        builder: (_, _) {
                          final pulse = 0.5 + 0.5 * sin(widget.pulseAnim.value * 2 * pi);
                          return Transform.scale(
                            scale: 0.94 + 0.12 * pulse,
                            child: Container(
                              width: 78,
                              height: 52,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [iconColor.withValues(alpha: 0.34 + 0.14 * pulse), Colors.transparent],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              // 3D Embossed Glowing Icon Orb
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color.lerp(iconColor, Colors.white, 0.22)!,
                                      iconColor,
                                      Color.lerp(iconColor, Colors.black, 0.42)!,
                                    ],
                                  ),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.65), width: 1.4),
                                  boxShadow: [
                                    BoxShadow(color: iconColor.withValues(alpha: 0.50), blurRadius: 14, offset: Offset.zero),
                                    const BoxShadow(color: Colors.black54, blurRadius: 5, offset: Offset(0, 1.5)),
                                  ],
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Transform.translate(
                                      offset: const Offset(0, 1.5),
                                      child: Icon(widget.icon, color: Colors.black45, size: 21),
                                    ),
                                    Icon(widget.icon, color: Colors.white, size: 21),
                                  ],
                                ),
                              ),
                              if (widget.badge != null)
                                Positioned(
                                  top: -1,
                                  right: -2,
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: const Color(0xFFEF4444),
                                      border: Border.all(color: Colors.white, width: 1.2),
                                      boxShadow: const [BoxShadow(color: Color(0x99EF4444), blurRadius: 6)],
                                    ),
                                    child: Text(widget.badge!, style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900)),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.subtitleIcon != null) ...[
                                Icon(widget.subtitleIcon, size: 11.5, color: iconColor.withValues(alpha: 0.9)),
                                const SizedBox(width: 3),
                              ],
                              Flexible(
                                child: Text(
                                  widget.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Bottom glowing accent bar
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: iconColor.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: [BoxShadow(color: iconColor.withValues(alpha: 0.7), blurRadius: 6)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


