import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'dart:ui';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/game_data.dart';
import '../services/api_service.dart';
import '../services/sound_service.dart';
import '../engine/track_builder.dart';
import '../engine/race_painter.dart';
import 'race_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _bgCtrl;
  final SoundService _uiSound = SoundService();
  int _tabIndex = 0; // 0: Daily, 1: Campaign, 2: Garage, 3: Leaderboard
  String _playerName = 'راننده_${100 + Random().nextInt(899)}';
  String _selectedCarId = 'crimson';
  String _selectedTrailId = 'smoke';
  String _selectedAvatarId = 'helmet';
  String? _avatarImagePath;
  final Set<String> _myAliases = {};
  final Map<String, int> _bestTimes = {};
  final Map<String, int> _medals = {};
  final Map<String, int> _trackBestRanks = {};
  int? _bestRank;

  String? _dailyTopRecordText;
  LeaderboardEntry? _dailyTopEntry;
  String _lbTrackId = '';
  List<LeaderboardEntry> _lbEntries = [];
  bool _lbLoading = false;
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _bgCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
    _uiSound.init();
    _lbTrackId = getDailyConfig(0).id;
    _loadPrefs();
    _loadDailyTop();
  }

  @override
  void dispose() {
    _bgCtrl.dispose();
    _uiSound.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      setState(() {
        final savedName = prefs.getString('mr_name');
        if (savedName != null && savedName.isNotEmpty) {
          _playerName = savedName;
        } else {
          prefs.setString('mr_name', _playerName);
        }
        _selectedCarId = prefs.getString('mr_car') ?? 'crimson';
        _selectedTrailId = prefs.getString('mr_trail') ?? 'smoke';
        _selectedAvatarId = prefs.getString('mr_avatar') ?? 'helmet';
        _avatarImagePath = prefs.getString('mr_avatar_path');
        _myAliases.addAll(prefs.getStringList('mr_aliases') ?? const []);
        _myAliases.add(_playerName);
        _bestRank = prefs.getInt('mr_best_rank');
        _nameCtrl.text = _playerName;
        for (final st in kCampaignStages) {
          final bt = prefs.getInt('mr_bt_${st.id}');
          final md = prefs.getInt('mr_md_${st.id}');
          final rk = prefs.getInt('mr_rk_${st.id}');
          if (bt != null) _bestTimes[st.id] = bt;
          if (md != null) _medals[st.id] = md;
          if (rk != null) _trackBestRanks[st.id] = rk;
        }
        for (int d = 0; d <= 6; d++) {
          final cfg = getDailyConfig(d);
          final bt = prefs.getInt('mr_bt_${cfg.id}');
          final rk = prefs.getInt('mr_rk_${cfg.id}');
          if (bt != null) _bestTimes[cfg.id] = bt;
          if (rk != null) _trackBestRanks[cfg.id] = rk;
        }
        for (final cfg in [getWeeklyConfig(), ...kAlwaysOnModes]) {
          final bt = prefs.getInt('mr_bt_${cfg.id}');
          final rk = prefs.getInt('mr_rk_${cfg.id}');
          if (bt != null) _bestTimes[cfg.id] = bt;
          if (rk != null) _trackBestRanks[cfg.id] = rk;
        }
      });
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mr_name', _playerName);
      await prefs.setString('mr_car', _selectedCarId);
      await prefs.setString('mr_trail', _selectedTrailId);
      await prefs.setString('mr_avatar', _selectedAvatarId);
      if (_avatarImagePath != null) {
        await prefs.setString('mr_avatar_path', _avatarImagePath!);
      } else {
        await prefs.remove('mr_avatar_path');
      }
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
    } catch (_) {}
  }

  int get _totalMedals => _medals.values.fold(0, (a, b) => a + b);

  bool _isMe(String player) => player == _playerName || _myAliases.contains(player);

  DriverAvatar _avatarFor(String player) {
    if (_isMe(player)) {
      return kDriverAvatars.firstWhere((a) => a.id == _selectedAvatarId, orElse: () => kDriverAvatars.first);
    }
    return kDriverAvatars[hashString(player) % kDriverAvatars.length];
  }

  Widget _avatarCircle(DriverAvatar av, double size, {Color? borderColor, bool allowCustomPhoto = false}) {
    final hasPhoto = allowCustomPhoto && _avatarImagePath != null && File(_avatarImagePath!).existsSync();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: hasPhoto ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [av.c1, av.c2]),
        border: Border.all(color: borderColor ?? const Color(0x66FFFFFF), width: 1.2),
        boxShadow: [BoxShadow(color: av.c1.withValues(alpha: 0.4), blurRadius: 8)],
      ),
      child: hasPhoto
          ? ClipOval(child: Image.file(File(_avatarImagePath!), fit: BoxFit.cover, width: size, height: size))
          : Icon(av.icon, size: size * 0.56, color: Colors.white),
    );
  }

  void _openProfileSheet() {
    _nameCtrl.text = _playerName;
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
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                decoration: const BoxDecoration(
                  color: Color(0xFF141418),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(top: BorderSide(color: Color(0x44FFFFFF), width: 1)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(color: const Color(0xFF3F3F46), borderRadius: BorderRadius.circular(99)),
                      ),
                    ),
                    Row(
                      children: [
                        _avatarCircle(curAv, 46, borderColor: const Color(0xAAA78BFA), allowCustomPhoto: true),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('پروفایل راننده', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                            Text('ماشین فعلی: ${curCar.name}', style: const TextStyle(color: Color(0xFFA78BFA), fontSize: 11.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('آواتار پروفایل (یا انتخاب از گالری)', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 11.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(kDriverAvatars.length + 1, (idx) {
                          if (idx == 0) {
                            final hasPhoto = _avatarImagePath != null && File(_avatarImagePath!).existsSync();
                            return GestureDetector(
                              onTap: () async {
                                try {
                                  final picked = await ImagePicker().pickImage(
                                    source: ImageSource.gallery,
                                    maxWidth: 256,
                                    maxHeight: 256,
                                    imageQuality: 85,
                                  );
                                  if (picked != null && mounted) {
                                    setState(() => _avatarImagePath = picked.path);
                                    setSheetState(() {});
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
                          final hasPhoto = _avatarImagePath != null && File(_avatarImagePath!).existsSync();
                          final sel = !hasPhoto && av.id == _selectedAvatarId;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedAvatarId = av.id;
                                _avatarImagePath = null;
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
                const Text('نام راننده در جدول رکوردها', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 11.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D0D0D),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF2C2C2E)),
                        ),
                        child: TextField(
                          controller: _nameCtrl,
                          maxLength: 16,
                          textAlignVertical: TextAlignVertical.center,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            counterText: '',
                            hintText: 'نام راننده را وارد کنید',
                            hintStyle: TextStyle(color: Colors.white38, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 44,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          final v = _nameCtrl.text.trim();
                          setState(() => _playerName = v.isEmpty ? 'راننده' : v);
                          _savePrefs();
                          Navigator.pop(ctx);
                        },
                        child: const Text('ذخیره', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _profileStatBox('مدال‌ها', '$_totalMedals / 27', const Color(0xFFFBBF24), Icons.star_rounded),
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF2C2C2E)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() => _tabIndex = 2);
                        },
                        icon: const Icon(Icons.directions_car_rounded, size: 17, color: Color(0xFFA78BFA)),
                        label: const Text('تغییر ماشین', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF2C2C2E)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() => _tabIndex = 3);
                          _loadLeaderboard(_lbTrackId);
                        },
                        icon: const Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFFFBBF24)),
                        label: const Text('جدول رکوردها', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
          );
        },
      ),
    );
  }

  Widget _profileStatBox(String label, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1F),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF2C2C2E)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 10, fontWeight: FontWeight.w600)),
                Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w900)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _podiumStatBox(String label, int count, Color color, String emoji) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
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

  Future<void> _loadDailyTop() async {
    final res = await ApiService.getLeaderboard(getDailyConfig(0).id);
    if (!mounted) return;
    if (!res.ok) return;
    setState(() {
      if (res.entries.isNotEmpty) {
        final top = res.entries.first;
        _dailyTopEntry = top;
        final shownName = _isMe(top.player) ? _playerName : top.player;
        _dailyTopRecordText = 'بهترین رکورد: $shownName (${formatTime(top.timeMs)})';
      } else {
        _dailyTopEntry = null;
        _dailyTopRecordText = 'بهترین رکورد: هنوز ثبت نشده';
      }
    });
  }

  Future<void> _loadLeaderboard(String trackId) async {
    setState(() {
      _lbTrackId = trackId;
      _lbLoading = true;
    });
    final res = await ApiService.getLeaderboard(trackId);
    if (!mounted) return;
    setState(() {
      _lbEntries = res.entries;
      _lbLoading = false;
    });
  }

  void _startTrack(TrackConfig cfg) {
    _uiSound.playClick();
    final car = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    final trail = kTrailSkins.firstWhere((t) => t.id == _selectedTrailId, orElse: () => kTrailSkins.first);
    Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, __, ___) => RaceScreen(
          config: cfg,
          playerName: _playerName,
          carSkin: car,
          trailSkin: trail,
          onFinish: (timeMs, medals) {
            setState(() {
              final prev = _bestTimes[cfg.id];
              if (prev == null || timeMs < prev) _bestTimes[cfg.id] = timeMs;
              final prevM = _medals[cfg.id] ?? 0;
              if (medals > prevM) _medals[cfg.id] = medals;
            });
            _savePrefs();
            _loadDailyTop();
          },
          onRank: (rank) {
            setState(() {
              final prevTr = _trackBestRanks[cfg.id];
              if (prevTr == null || rank < prevTr) _trackBestRanks[cfg.id] = rank;
              if (_bestRank == null || rank < _bestRank!) _bestRank = rank;
            });
            _savePrefs();
          },
        ),
        transitionsBuilder: (_, anim, __, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    ).then((_) => _loadDailyTop());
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
                  builder: (_, __) => CustomPaint(painter: _RacingBgPainter(_bgCtrl.value)),
                ),
              ),
            ),
            Column(
          children: [
            // Mockup-Style Top App Header (Profile + Lv bar | Medals + Settings)
            Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 8,
                left: 14,
                right: 14,
                bottom: 6,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Profile Pill with Lv & XP bar
                  GestureDetector(
                    onTap: () {
                      _uiSound.playClick();
                      _openProfileSheet();
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: const Color(0xCC161324),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: const Color(0x33A78BFA), width: 1.1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _avatarCircle(_avatarFor(_playerName), 34, borderColor: const Color(0xAAA78BFA), allowCustomPhoto: true),
                          const SizedBox(width: 9),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 96),
                                child: Text(
                                  _playerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800, height: 1.1),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Lv.${(_totalMedals ~/ 3) + 1}',
                                    style: const TextStyle(color: Color(0xFFA78BFA), fontSize: 9.5, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    width: 44,
                                    height: 4.5,
                                    decoration: BoxDecoration(
                                      color: const Color(0x33FFFFFF),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: FractionallySizedBox(
                                      alignment: Alignment.centerRight,
                                      widthFactor: ((_totalMedals % 3) + 0.35) / 3.0,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF7C3AED)]),
                                          borderRadius: BorderRadius.circular(99),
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

                  // Medals Pill + Settings Gear
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          setState(() => _tabIndex = 1);
                        },
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xCC161324),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: const Color(0x44FBBF24), width: 1.1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.stars_rounded, color: Color(0xFFFBBF24), size: 18),
                              const SizedBox(width: 5),
                              Text(
                                '$_totalMedals',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 18,
                                height: 18,
                                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF7C3AED)),
                                child: const Icon(Icons.add_rounded, size: 13, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          _openProfileSheet();
                        },
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xCC161324),
                            border: Border.all(color: const Color(0x33FFFFFF), width: 1.1),
                          ),
                          child: const Icon(Icons.settings_rounded, color: Colors.white70, size: 19),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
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
                    1 => _buildCampaignTab(),
                    2 => _buildGarageTab(),
                    _ => _buildLeaderboardTab(),
                  },
                ),
              ),
            ),

            // Glassmorphic Bottom Navigation Dock (bottom & side edges clipped off-screen, only top corners rounded)
            SizedBox(
              height: MediaQuery.of(context).padding.bottom + 72,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    top: 0,
                    left: -2,
                    right: -2,
                    bottom: -26,
                    child: _StaticGlassCard(
                      
                      
                      padding: EdgeInsets.only(
                        top: 10,
                        left: 12,
                        right: 12,
                        bottom: MediaQuery.of(context).padding.bottom + 36,
                      ),
                      radius: 24,
                      child: Row(
                children: [
                  _navTab(0, Icons.calendar_today_rounded, 'روزانه'),
                  const SizedBox(width: 6),
                  _navTab(1, Icons.flag_rounded, 'کمپین'),
                  const SizedBox(width: 6),
                  _navTab(2, Icons.directions_car_rounded, 'گاراژ'),
                  const SizedBox(width: 6),
                  _navTab(3, Icons.emoji_events_rounded, 'رکوردها'),
                ],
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
          setState(() => _tabIndex = idx);
          if (idx == 3) _loadLeaderboard(_lbTrackId);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 52,
          decoration: BoxDecoration(
            gradient: active
                ? const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFF5B21B6)])
                : const LinearGradient(colors: [Color(0xFF1A1A1A), Color(0xFF141414)]),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: active ? const Color(0xFFA78BFA) : const Color(0xFF2C2C2E), width: 1.4),
            boxShadow: active
                ? [const BoxShadow(color: Color(0x777C3AED), blurRadius: 12, offset: Offset(0, 4))]
                : [const BoxShadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 3))],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: active ? Colors.white : const Color(0xFF8E8E93)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: active ? Colors.white : const Color(0xFF8E8E93))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDailyTab() {
    final todayCfg = getDailyConfig(0);
    final modes = [getWeeklyConfig(), ...kAlwaysOnModes];
    final topTimeStr = _dailyTopEntry != null ? formatTime(_dailyTopEntry!.timeMs) : '--:--.--';
    final rankStr = _bestRank != null ? '#$_bestRank' : '#--';

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Hero Neon Supercar Showcase
        SizedBox(
          height: 224,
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
                            text: 'Mini ',
                            style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
                          ),
                          TextSpan(
                            text: 'Racer',
                            style: TextStyle(color: Color(0xFFC084FC), fontSize: 28, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                    ),
                    const Text(
                      'مسابقه بده • رکورد بزن • پیشرفت کن',
                      style: TextStyle(color: Color(0xBBE2E8F0), fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              // Floating Record & Rank Pills (Left in RTL)
              Positioned(
                left: 14,
                bottom: 24,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _heroStatPill('بهترین رکورد', topTimeStr, Icons.emoji_events_rounded, const Color(0xFFFBBF24)),
                    const SizedBox(height: 8),
                    _heroStatPill('رتبه شما', rankStr, Icons.bar_chart_rounded, const Color(0xFFC084FC)),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Skewed Parallelogram Glowing CTA Button
        Transform.translate(
          offset: const Offset(0, -14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: GestureDetector(
              onTap: () => _startTrack(todayCfg),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.skewX(-0.22),
                child: AnimatedBuilder(
                  animation: _bgCtrl,
                  builder: (_, __) {
                    final sheen = (_bgCtrl.value * 2.2) % 2.2 - 0.6;
                    return Container(
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFA855F7), Color(0xFF7C3AED), Color(0xFF6D28D9)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xCCE9D5FF), width: 1.4),
                        boxShadow: const [
                          BoxShadow(color: Color(0x889333EA), blurRadius: 22, offset: Offset(0, 6)),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(13),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: FractionallySizedBox(
                                widthFactor: 0.45,
                                alignment: Alignment(sheen * 2 - 1, 0),
                                child: Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [Colors.transparent, Color(0x33FFFFFF), Colors.transparent],
                                    ),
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
                                  Icon(Icons.sports_score_rounded, color: Colors.white, size: 22),
                                  SizedBox(width: 8),
                                  Text('شروع مسابقه', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                                  SizedBox(width: 6),
                                  Icon(Icons.chevron_left_rounded, color: Colors.white, size: 22),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
                child: _quickActionCard(
                  icon: Icons.calendar_month_rounded,
                  iconColor: Colors.white,
                  title: 'چالش روزانه',
                  subtitle: 'پیست امروز',
                  badge: '1',
                  onTap: () => _startTrack(todayCfg),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quickActionCard(
                  icon: Icons.emoji_events_rounded,
                  iconColor: const Color(0xFFFBBF24),
                  title: 'مسابقات لیگ',
                  subtitle: 'جدول رکوردها',
                  onTap: () {
                    _uiSound.playClick();
                    setState(() => _tabIndex = 3);
                    _loadLeaderboard(_lbTrackId);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quickActionCard(
                  icon: Icons.directions_car_rounded,
                  iconColor: const Color(0xFFA855F7),
                  title: 'گاراژ',
                  subtitle: 'ماشین‌های شما',
                  onTap: () {
                    _uiSound.playClick();
                    setState(() => _tabIndex = 2);
                  },
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Suggested Tracks Horizontal Carousel Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.star_rounded, color: Color(0xFFFBBF24), size: 18),
                  SizedBox(width: 5),
                  Text('پیست‌های پیشنهادی', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
                ],
              ),
              GestureDetector(
                onTap: () {
                  _uiSound.playClick();
                  setState(() => _tabIndex = 1);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A162B),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: const Color(0x44A78BFA)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('مشاهده همه', style: TextStyle(color: Color(0xFFC084FC), fontSize: 10.5, fontWeight: FontWeight.w800)),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_left_rounded, size: 14, color: Color(0xFFC084FC)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // 2x2 Suggested Tracks Grid (all 4 tracks visible without horizontal scroll)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            children: [
              for (int r = 0; r < modes.length; r += 2) ...[
                if (r > 0) const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _suggestedTrackCard(
                        modes[r],
                        buildTrack(modes[r]),
                        _bestTimes[modes[r].id],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: (r + 1 < modes.length)
                          ? _suggestedTrackCard(
                              modes[r + 1],
                              buildTrack(modes[r + 1]),
                              _bestTimes[modes[r + 1].id],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _heroStatPill(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xCC161324),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x44A78BFA), width: 1),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9, fontWeight: FontWeight.w700)),
              Text(
                value,
                style: TextStyle(
                  color: color == const Color(0xFFFBBF24) ? Colors.white : color,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickActionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? badge,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0xFF151221),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x33A78BFA), width: 1),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 4))],
        ),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, color: iconColor, size: 22),
                if (badge != null)
                  Positioned(
                    top: -4,
                    right: -7,
                    child: Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFEF4444)),
                      child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 9.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _suggestedTrackCard(TrackConfig cfg, BuiltTrack built, int? bestMs) {
    final envCol = cfg.env == 'dirt' ? const Color(0xFFFBBF24) : (cfg.env == 'track' ? const Color(0xFFA855F7) : const Color(0xFF38BDF8));
    final diffLabel = cfg.complexity >= 0.42 ? 'سخت' : (cfg.complexity >= 0.34 ? 'متوسط' : 'آسان');
    final stars = cfg.complexity >= 0.42 ? 4 : (cfg.complexity >= 0.34 ? 3 : 2);
    return GestureDetector(
      onTap: () => _startTrack(cfg),
      child: Container(
        height: 122,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x33A78BFA), width: 1.1),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [envCol.withValues(alpha: 0.24), const Color(0xFF151221), const Color(0xFF0E0B16)],
          ),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
                  child: CustomPaint(painter: TrackPreviewPainter(built, strokeColor: envCol)),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xCC161324),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: envCol.withValues(alpha: 0.55)),
                  ),
                  child: Text(diffLabel, style: TextStyle(color: envCol, fontSize: 9, fontWeight: FontWeight.w800)),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xEE0C0914)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cfg.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: List.generate(
                              5,
                              (i) => Icon(Icons.star_rounded, size: 11, color: i < stars ? const Color(0xFFFBBF24) : const Color(0x33FFFFFF)),
                            ),
                          ),
                          Row(
                            children: [
                              const Icon(Icons.timer_outlined, size: 11, color: Color(0xFF94A3B8)),
                              const SizedBox(width: 3),
                              Text(
                                bestMs != null ? formatTime(bestMs) : '--:--.--',
                                style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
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
    );
  }

  Widget _buildCampaignTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('خیابانی • رالی خاکی • پیست', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 12)),
            Text('$_totalMedals / 27 مدال', style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w800, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: (_totalMedals / 27).clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: const Color(0xFF131313),
            valueColor: const AlwaysStoppedAnimation(Color(0xFF7C3AED)),
          ),
        ),
        const SizedBox(height: 14),
        _StaticGlassLayer(
          
          child: GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: kCampaignStages.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.12,
            ),
            itemBuilder: (_, i) {
              final st = kCampaignStages[i];
              final unlocked = i == 0 || (_medals[kCampaignStages[i - 1].id] ?? 0) >= 1;
              final built = buildTrack(st);
              return _stageCard(st, built, _bestTimes[st.id], unlocked);
            },
          ),
        ),
      ],
    );
  }

  Widget _stageCard(TrackConfig cfg, BuiltTrack built, int? bestMs, bool unlocked) {
    final envCol = cfg.env == 'dirt' ? const Color(0xFFFBBF24) : (cfg.env == 'track' ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
    final envLabel = cfg.env == 'dirt' ? 'خاکی' : (cfg.env == 'track' ? 'پیست' : 'خیابانی');
    return GestureDetector(
      onTap: unlocked ? () => _startTrack(cfg) : null,
      child: Opacity(
        opacity: unlocked ? 1.0 : 0.45,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: unlocked ? envCol.withValues(alpha: 0.42) : const Color(0xFF2C2C2E), width: 1.3),
            boxShadow: [
              if (unlocked) BoxShadow(color: envCol.withValues(alpha: 0.14), blurRadius: 14, offset: const Offset(0, 4)),
              const BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF1B1B24),
                    const Color(0xFF101016),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top neon racing accent bar
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [envCol.withValues(alpha: 0.2), envCol, envCol.withValues(alpha: 0.2)],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        // Subtle radial spotlight behind track map
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: [envCol.withValues(alpha: 0.18), Colors.transparent],
                                radius: 0.85,
                              ),
                            ),
                          ),
                        ),
                        // Track preview
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
                            child: CustomPaint(painter: TrackPreviewPainter(built, strokeColor: envCol)),
                          ),
                        ),
                        // Environment badge
                        Positioned(
                          top: 6,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: envCol.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: envCol.withValues(alpha: 0.55), width: 0.9),
                            ),
                            child: Text(envLabel, style: TextStyle(color: envCol, fontSize: 8.5, fontWeight: FontWeight.w900)),
                          ),
                        ),
                        // Arcade PLAY / LOCK badge
                        Positioned(
                          top: 6,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              gradient: unlocked
                                  ? const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFF5B21B6)])
                                  : null,
                              color: unlocked ? null : const Color(0x33FFFFFF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: unlocked ? const Color(0x88A78BFA) : Colors.white24, width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(unlocked ? Icons.play_arrow_rounded : Icons.lock_rounded, size: 11, color: Colors.white),
                                if (unlocked) ...[
                                  const SizedBox(width: 2),
                                  const Text('RACE', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Bottom telemetry footer
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
                    decoration: const BoxDecoration(
                      color: Color(0xDD0B0B10),
                      border: Border(top: BorderSide(color: Color(0x22FFFFFF), width: 0.8)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            cfg.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11.5),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: bestMs != null ? const Color(0x2234D399) : const Color(0x12FFFFFF),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            bestMs != null ? formatTime(bestMs) : '--:--.--',
                            style: TextStyle(
                              color: bestMs != null ? const Color(0xFF34D399) : const Color(0xFF8E8E93),
                              fontWeight: FontWeight.w900,
                              fontSize: 9.5,
                              fontFeatures: const [FontFeature.tabularFigures()],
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
    );
  }

  Widget _buildGarageTab() {
    final meds = _totalMedals;
    final curCar = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        Stack(
          children: [
            Positioned(
              top: -12,
              right: 24,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [curCar.color.withOpacity(0.38), curCar.color.withOpacity(0.0)],
                  ),
                ),
              ),
            ),
            _StaticGlassCard(
              
              
              padding: const EdgeInsets.all(14),
              radius: 20,
              child: Row(
                children: [
                  Container(
                    width: 120,
                    height: 70,
                    decoration: BoxDecoration(
                      color: const Color(0x660D0D0D),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: curCar.color.withOpacity(0.45)),
                    ),
                    child: CustomPaint(painter: _SingleCarPainter(curCar)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(curCar.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                        const SizedBox(height: 4),
                        Text(curCar.desc, style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 11)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('انتخاب بدنه ماشین', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(height: 8),
        Stack(
          children: [
            Positioned(
              top: 40,
              left: 20,
              child: Container(
                width: 160,
                height: 160,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0x667C3AED), Color(0x007C3AED)]),
                ),
              ),
            ),
            Positioned(
              bottom: 30,
              right: 20,
              child: Container(
                width: 160,
                height: 160,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0x5506B6D4), Color(0x0006B6D4)]),
                ),
              ),
            ),
            _StaticGlassLayer(
              
              child: GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: kCarSkins.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.55),
                itemBuilder: (_, i) {
                  final sk = kCarSkins[i];
                  final unlocked = meds >= sk.reqMedals;
                  final selected = _selectedCarId == sk.id;
                  return GestureDetector(
                    onTap: unlocked
                        ? () {
                            setState(() => _selectedCarId = sk.id);
                            _savePrefs();
                          }
                        : null,
                    child: Opacity(
                      opacity: unlocked ? 1.0 : 0.45,
                      child: _StaticGlassCard(
                        padding: const EdgeInsets.all(10),
                        radius: 18,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(width: 72, height: 34, child: CustomPaint(painter: _SingleCarPainter(sk))),
                            const SizedBox(height: 5),
                            Text(sk.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            const SizedBox(height: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: selected ? const Color(0x337C3AED) : const Color(0x18FFFFFF),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: selected ? const Color(0xFFA78BFA) : Colors.transparent),
                              ),
                              child: Text(
                                unlocked ? (selected ? 'انتخاب‌شده' : 'آماده') : 'نیاز: ${sk.reqMedals} مدال',
                                style: TextStyle(color: selected ? const Color(0xFFA78BFA) : const Color(0xFF8E8E93), fontSize: 10, fontWeight: FontWeight.w700),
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
        const SizedBox(height: 16),
        const Text('افکت دود و رد دریفت', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(height: 8),
        _StaticGlassLayer(
          
          child: GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: kTrailSkins.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.45),
            itemBuilder: (_, i) {
              final tr = kTrailSkins[i];
              final selected = _selectedTrailId == tr.id;
              return GestureDetector(
                onTap: () {
                  setState(() => _selectedTrailId = tr.id);
                  _savePrefs();
                },
                child: _StaticGlassCard(
                  padding: const EdgeInsets.all(8),
                  radius: 16,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tr.color,
                          border: Border.all(color: selected ? const Color(0xFFA78BFA) : Colors.white38, width: selected ? 2.2 : 1),
                          boxShadow: [BoxShadow(color: tr.color.withValues(alpha: 0.55), blurRadius: 10)],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        tr.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: selected ? const Color(0xFFA78BFA) : Colors.white, fontWeight: FontWeight.w800, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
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
    final envCol = currentTrack.env == 'dirt'
        ? const Color(0xFFFBBF24)
        : (currentTrack.env == 'track' ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () {
                  _uiSound.playClick();
                  _openTrackPickerSheet(options);
                },
                child: _StaticGlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  radius: 16,
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: envCol),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          currentTrack.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, color: Color(0xFFA78BFA), size: 22),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _StaticGlassCard(
              padding: EdgeInsets.zero,
              radius: 16,
              child: IconButton(
                onPressed: () {
                  _uiSound.playClick();
                  _loadLeaderboard(_lbTrackId);
                },
                icon: const Icon(Icons.refresh_rounded, color: Color(0xFFA78BFA)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_lbLoading)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: Color(0xFF7C3AED))))
        else if (_lbEntries.isEmpty)
          _StaticGlassCard(
            
            
            padding: const EdgeInsets.all(24),
            radius: 20,
            child: const Center(child: Text('هنوز رکوردی ثبت نشده — اولین نفر باشید!', style: TextStyle(color: Color(0xFF8E8E93), fontWeight: FontWeight.w700))),
          )
        else
          Stack(
            children: [
              Positioned(
                top: 10,
                right: 20,
                child: Container(
                  width: 150,
                  height: 150,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x44FBBF24), Color(0x00FBBF24)]),
                  ),
                ),
              ),
              Positioned(
                bottom: 10,
                left: 20,
                child: Container(
                  width: 150,
                  height: 150,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x667C3AED), Color(0x007C3AED)]),
                  ),
                ),
              ),
              _StaticGlassLayer(
                child: Column(
                  children: [
                    // Top-3 Podium Showcase
                    if (_lbEntries.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: _lbEntries.length >= 2
                                  ? _podiumCard(_lbEntries[1], 2, const Color(0xFFE2E8F0), '🥈', 112)
                                  : const SizedBox(),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _podiumCard(_lbEntries[0], 1, const Color(0xFFFBBF24), '👑', 130),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _lbEntries.length >= 3
                                  ? _podiumCard(_lbEntries[2], 3, const Color(0xFFFB923C), '🥉', 106)
                                  : const SizedBox(),
                            ),
                          ],
                        ),
                      ),
                    ..._lbEntries.skip(3).toList().asMap().entries.map((entry) {
                      final i = entry.key + 3;
                      final r = entry.value;
                      final isMe = _isMe(r.player);
                      return _StaticGlassCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        radius: 16,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isMe ? const Color(0x337C3AED) : const Color(0x18FFFFFF),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: isMe ? const Color(0xFFA78BFA) : const Color(0x28FFFFFF)),
                                  ),
                                  child: Text('#${i + 1}', style: TextStyle(color: isMe ? const Color(0xFFA78BFA) : const Color(0xFF8E8E93), fontWeight: FontWeight.w900, fontSize: 12)),
                                ),
                                const SizedBox(width: 8),
                                _avatarCircle(_avatarFor(r.player), 32, allowCustomPhoto: isMe),
                                const SizedBox(width: 8),
                                Text(isMe ? _playerName : r.player, style: TextStyle(color: isMe ? const Color(0xFFA78BFA) : Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0x2234D399),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                formatTime(r.timeMs),
                                style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w800, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
      ],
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
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.68),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            decoration: const BoxDecoration(
              color: Color(0xFF141418),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: Color(0x44FFFFFF), width: 1)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: const Color(0xFF3F3F46), borderRadius: BorderRadius.circular(99)),
                ),
                const Text('انتخاب پیست جدول رکوردها', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: tracks.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final cfg = tracks[i];
                      final built = buildTrack(cfg);
                      final sel = cfg.id == _lbTrackId;
                      final envCol = cfg.env == 'dirt'
                          ? const Color(0xFFFBBF24)
                          : (cfg.env == 'track' ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
                      final envLabel = cfg.env == 'dirt' ? 'خاکی' : (cfg.env == 'track' ? 'پیست' : 'خیابانی');
                      return GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          Navigator.pop(ctx);
                          _loadLeaderboard(cfg.id);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: sel ? const Color(0x287C3AED) : const Color(0xFF1A1A20),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: sel ? const Color(0xFFA78BFA) : const Color(0xFF2C2C2E), width: sel ? 1.4 : 1),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0D0D12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: envCol.withValues(alpha: 0.35)),
                                ),
                                child: CustomPaint(painter: TrackPreviewPainter(built, strokeColor: envCol)),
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
                              if (sel) const Icon(Icons.check_circle_rounded, color: Color(0xFFA78BFA), size: 20),
                            ],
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
    );
  }

  Widget _podiumCard(LeaderboardEntry e, int rank, Color color, String badge, double height) {
    final isMe = _isMe(e.player);
    final av = _avatarFor(e.player);
    return _StaticGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      radius: 18,
      child: SizedBox(
        height: height,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(badge, style: TextStyle(fontSize: rank == 1 ? 18 : 15)),
                const SizedBox(width: 4),
                Text('#$rank', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: rank == 1 ? 14 : 12)),
              ],
            ),
            _avatarCircle(av, rank == 1 ? 42 : 34, borderColor: color.withValues(alpha: 0.7), allowCustomPhoto: isMe),
            Text(
              isMe ? _playerName : e.player,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: isMe ? const Color(0xFFA78BFA) : Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: 0.4)),
              ),
              child: Text(
                formatTime(e.timeMs),
                style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 10, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SingleCarPainter extends CustomPainter {
  final CarSkin skin;
  final bool vertical;
  _SingleCarPainter(this.skin, {this.vertical = false});

  @override
  void paint(Canvas canvas, Size size) {
    drawOpenWheelCar(canvas, size.width / 2, size.height / 2, vertical ? -pi / 2 : 0, skin, 0.12);
  }

  @override
  bool shouldRepaint(covariant _SingleCarPainter oldDelegate) =>
      oldDelegate.skin.id != skin.id || oldDelegate.vertical != vertical;
}

class _RacingBgPainter extends CustomPainter {
  final double phase;
  _RacingBgPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle diagonal asphalt speed streaks
    final linePaint = Paint()
      ..color = const Color(0x0F7C3AED)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 12; i++) {
      final t = (phase + i / 12.0) % 1.0;
      final y = t * (size.height + 120) - 60;
      final x = (i * 47.0) % size.width;
      canvas.drawLine(Offset(x, y), Offset(x - 28, y + 64), linePaint);
    }

    final cyanPaint = Paint()
      ..color = const Color(0x0B06B6D4)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 8; i++) {
      final t = (phase * 1.4 + i / 8.0) % 1.0;
      final y = t * (size.height + 100) - 50;
      final x = ((i * 73.0) + 30) % size.width;
      canvas.drawLine(Offset(x, y), Offset(x - 20, y + 48), cyanPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RacingBgPainter oldDelegate) => oldDelegate.phase != phase;
}

class _StaticGlassLayer extends StatelessWidget {
  final Widget child;
  const _StaticGlassLayer({required this.child});
  @override
  Widget build(BuildContext context) => child;
}

class _StaticGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? borderColor;
  final List<BoxShadow>? shadows;
  const _StaticGlassCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = 20,
    this.borderColor,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: shadows != null
          ? BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: shadows)
          : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: const Color(0x99181822),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: borderColor ?? const Color(0x38FFFFFF), width: borderColor != null ? 1.4 : 1.1),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
