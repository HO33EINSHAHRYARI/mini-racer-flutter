import 'dart:convert';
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
  String? _avatarPhotoB64;
  String? _authToken;
  String? _authEmail;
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
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _bgCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
    _uiSound.init();
    _lbTrackId = getDailyConfig(0).id;
    _loadPrefs();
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
        _avatarPhotoB64 = prefs.getString('mr_avatar_photo');
        _authToken = prefs.getString('mr_token');
        _authEmail = prefs.getString('mr_email');
        _promptedAuthAfterRace = prefs.getBool('mr_prompted_auth') ?? false;
        SoundService.sfxEnabled = prefs.getBool('mr_sfx') ?? true;
        SoundService.musicEnabled = prefs.getBool('mr_music') ?? true;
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
      final synced = await ApiService.syncPendingScores(token: _authToken, playerName: _playerName);
      if (mounted) _loadDailyTop(forceRefresh: synced);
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
      if (syncRemote && _authToken != null && _authToken!.isNotEmpty) {
        ApiService.syncProfile(
          token: _authToken!,
          username: _playerName,
          avatarId: _selectedAvatarId,
          avatarPhoto: _avatarPhotoB64,
          selectedCar: _selectedCarId,
          selectedTrail: _selectedTrailId,
          medals: _medals,
          aliases: _myAliases.toList(),
        );
      }
    } catch (_) {}
  }

  int get _totalMedals => _medals.values.fold(0, (a, b) => a + b);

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

  Widget _avatarCircle(DriverAvatar av, double size, {Color? borderColor, bool allowCustomPhoto = false, String? photoBase64}) {
    final b64 = (photoBase64 != null && photoBase64.isNotEmpty)
        ? photoBase64
        : (allowCustomPhoto ? _avatarPhotoB64 : null);
    final hasFilePhoto = allowCustomPhoto && _avatarImagePath != null && File(_avatarImagePath!).existsSync();
    final hasPhoto = (b64 != null && b64.isNotEmpty) || hasFilePhoto;
    Widget? imgChild;
    if (b64 != null && b64.isNotEmpty) {
      try {
        imgChild = ClipOval(child: Image.memory(base64Decode(b64), fit: BoxFit.cover, width: size, height: size, gaplessPlayback: true));
      } catch (_) {}
    } else if (hasFilePhoto) {
      imgChild = ClipOval(child: Image.file(File(_avatarImagePath!), fit: BoxFit.cover, width: size, height: size));
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: (hasPhoto && imgChild != null) ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [av.c1, av.c2]),
        border: Border.all(color: borderColor ?? const Color(0x66FFFFFF), width: 1.2),
        boxShadow: [BoxShadow(color: av.c1.withValues(alpha: 0.4), blurRadius: 8)],
      ),
      child: imgChild ?? Icon(av.icon, size: size * 0.56, color: Colors.white),
    );
  }

  void _openAuthSheet({int initialMode = 0}) {
    // mode: 0 = login, 1 = register, 2 = forgot, 3 = reset_code
    int mode = initialMode;
    bool loading = false;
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
            setSheetState(() {
              loading = true;
              feedback = null;
            });
            AuthResult res;
            if (mode == 0) {
              res = await ApiService.login(
                email: emailCtrl.text,
                password: passCtrl.text,
                aliases: _myAliases.toList(),
              );
            } else if (mode == 1) {
              res = await ApiService.register(
                email: emailCtrl.text,
                password: passCtrl.text,
                username: userCtrl.text,
                avatarId: _selectedAvatarId,
                selectedCar: _selectedCarId,
                selectedTrail: _selectedTrailId,
                aliases: _myAliases.toList(),
              );
            } else if (mode == 2) {
              res = await ApiService.forgotPassword(email: emailCtrl.text);
            } else {
              res = await ApiService.resetPassword(
                email: emailCtrl.text,
                code: codeCtrl.text,
                newPassword: passCtrl.text,
              );
            }
            if (!mounted) return;
            setSheetState(() {
              loading = false;
              feedback = res.message;
              feedbackOk = res.ok;
              if (res.ok && mode == 2) {
                mode = 3;
              } else if (res.ok && mode == 3) {
                mode = 0;
                passCtrl.clear();
              }
            });
            if (res.ok && res.user != null) {
              final u = res.user!;
              setState(() {
                _authToken = u.token;
                _authEmail = u.email;
                _playerName = u.username;
                _selectedAvatarId = u.avatarId;
                _avatarPhotoB64 = u.avatarPhoto;
                _selectedCarId = u.selectedCar;
                _selectedTrailId = u.selectedTrail;
                _medals.addAll(u.medals);
                for (final e in u.bestTimes.entries) {
                  final prev = _bestTimes[e.key];
                  if (prev == null || e.value < prev) _bestTimes[e.key] = e.value;
                }
              });
              await _savePrefs();
              _loadDailyTop();
              if (ctx.mounted) Navigator.pop(ctx);
            }
          }

          Widget field(TextEditingController c, String hint, IconData ic, {bool obscure = false, TextInputType? kb}) {
            return Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF0D0B14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x44A78BFA)),
              ),
              child: Row(
                children: [
                  Icon(ic, color: const Color(0xFFA78BFA), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: c,
                      obscureText: obscure,
                      keyboardType: kb,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: hint,
                        hintStyle: const TextStyle(color: Color(0xFF6B7280), fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          final titles = ['ورود به حساب', 'ساخت حساب جدید', 'فراموشی رمز عبور', 'ثبت رمز عبور جدید'];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
                child: Container(
                  padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 24),
                  decoration: const BoxDecoration(
                    color: Color(0xFF141122),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                    border: Border(top: BorderSide(color: Color(0x66A78BFA), width: 1.2)),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(color: const Color(0xFF3F3F46), borderRadius: BorderRadius.circular(99)),
                      ),
                    ),
                    Text(titles[mode], style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    if (mode == 1) ...[
                      field(userCtrl, 'نام کاربری (نمایش در جدول)', Icons.person_rounded),
                      const SizedBox(height: 10),
                    ],
                    field(emailCtrl, 'ایمیل (example@gmail.com)', Icons.email_rounded, kb: TextInputType.emailAddress),
                    if (mode == 3) ...[
                      const SizedBox(height: 10),
                      field(codeCtrl, 'کد ۶ رقمی ارسال‌شده به ایمیل', Icons.pin_rounded, kb: TextInputType.number),
                    ],
                    if (mode != 2) ...[
                      const SizedBox(height: 10),
                      field(passCtrl, mode == 3 ? 'رمز عبور جدید (حداقل ۶ کاراکتر)' : 'رمز عبور', Icons.lock_rounded, obscure: true),
                    ],
                    if (feedback != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: (feedbackOk ? const Color(0xFF34D399) : const Color(0xFFEF4444)).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          feedback!,
                          style: TextStyle(color: feedbackOk ? const Color(0xFF34D399) : const Color(0xFFFCA5A5), fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: loading ? null : submit,
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFFA855F7), Color(0xFF7C3AED)]),
                          borderRadius: BorderRadius.circular(14),
                          border: const Border(bottom: BorderSide(color: Color(0xFF4C1D95), width: 3.5)),
                          boxShadow: const [BoxShadow(color: Color(0x667C3AED), blurRadius: 16, offset: Offset(0, 4))],
                        ),
                        child: loading
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                            : Text(
                                mode == 0
                                    ? 'ورود'
                                    : (mode == 1 ? 'ثبت‌نام و ذخیره حساب' : (mode == 2 ? 'ارسال کد بازیابی' : 'تغییر رمز عبور')),
                                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => setSheetState(() {
                            mode = mode == 1 ? 0 : 1;
                            feedback = null;
                          }),
                          child: Text(
                            mode == 1 ? 'حساب دارید؟ ورود' : 'حساب ندارید؟ ثبت‌نام',
                            style: const TextStyle(color: Color(0xFFC084FC), fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (mode == 0)
                          TextButton(
                            onPressed: () => setSheetState(() {
                              mode = 2;
                              feedback = null;
                            }),
                            child: const Text('فراموشی رمز عبور؟', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w700)),
                          )
                        else if (mode >= 2)
                          TextButton(
                            onPressed: () => setSheetState(() {
                              mode = 0;
                              feedback = null;
                            }),
                            child: const Text('بازگشت به ورود', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w700)),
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
        },
      ),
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
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
                child: Container(
                  padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).padding.bottom + 24),
                  decoration: const BoxDecoration(
                    color: Color(0xFF141418),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                    border: Border(top: BorderSide(color: Color(0x44FFFFFF), width: 1)),
                  ),
                  child: SingleChildScrollView(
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
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('پروفایل راننده', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                              Text(
                                _authEmail != null ? _authEmail! : 'ماشین فعلی: ${curCar.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xFFA78BFA), fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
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
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: SoundService.sfxEnabled ? const Color(0x2834D399) : const Color(0xFF1A162B),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: SoundService.sfxEnabled ? const Color(0x7734D399) : const Color(0x33FFFFFF),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    SoundService.sfxEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                                    size: 16,
                                    color: SoundService.sfxEnabled ? const Color(0xFF34D399) : Colors.white54,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    SoundService.sfxEnabled ? 'افکت صوتی: روشن' : 'افکت صوتی: خاموش',
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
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
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: SoundService.musicEnabled ? const Color(0x28A855F7) : const Color(0xFF1A162B),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: SoundService.musicEnabled ? const Color(0x77A855F7) : const Color(0x33FFFFFF),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    SoundService.musicEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
                                    size: 16,
                                    color: SoundService.musicEnabled ? const Color(0xFFC084FC) : Colors.white54,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    SoundService.musicEnabled ? 'موزیک: روشن' : 'موزیک: خاموش',
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A162B),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _authToken != null ? const Color(0x6634D399) : const Color(0x55A78BFA),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _authToken != null ? Icons.verified_user_rounded : Icons.mail_lock_rounded,
                            color: _authToken != null ? const Color(0xFF34D399) : const Color(0xFFC084FC),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _authToken != null
                                  ? 'حساب کاربری متصل است و رکوردها ذخیره می‌شوند'
                                  : 'برای ذخیره رکوردها و پروفایل وارد شوید',
                              style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              if (_authToken != null) {
                                setState(() {
                                  _authToken = null;
                                  _authEmail = null;
                                });
                                setSheetState(() {});
                                _savePrefs();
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
                                    maxWidth: 160,
                                    maxHeight: 160,
                                    imageQuality: 72,
                                  );
                                  if (picked != null && mounted) {
                                    final bytes = await File(picked.path).readAsBytes();
                                    setState(() {
                                      _avatarImagePath = picked.path;
                                      _avatarPhotoB64 = base64Encode(bytes);
                                    });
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

  Future<void> _loadDailyTop({bool forceRefresh = false}) async {
    final todayId = getDailyConfig(0).id;
    final allTrackIds = <String>{
      todayId,
      getWeeklyConfig().id,
      ...kAlwaysOnModes.map((m) => m.id),
      ...kCampaignStages.map((s) => s.id),
    }.toList();

    // Single batch request (prevents triggering server rate-limit/IP ban)
    final tops = await ApiService.getTrackTops(
      allTrackIds,
      myNames: {_playerName, ..._myAliases}.toList(),
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    if (tops != null) {
      setState(() {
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
      });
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
    if (cfg.id.startsWith('weekly') && (_authToken == null || _authToken!.isEmpty)) {
      _showRegisterPromptSheet(
        title: 'حساب کاربری برای چالش هفته',
        subtitle: 'برای شرکت در چالش هفته و ثبت رسمی رکورد در جدول قهرمانی، یک حساب رایگان با ایمیل بسازید یا وارد شوید.',
      );
      return;
    }
    bool finishedThisRun = false;
    final car = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    final trail = kTrailSkins.firstWhere((t) => t.id == _selectedTrailId, orElse: () => kTrailSkins.first);
    Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => RaceScreen(
          config: cfg,
          playerName: _playerName,
          avatarId: _selectedAvatarId,
          authToken: _authToken,
          aliases: _myAliases.toList(),
          carSkin: car,
          trailSkin: trail,
          personalBestMs: _bestTimes[cfg.id],
          onFinish: (timeMs, medals) {
            finishedThisRun = true;
            setState(() {
              final prev = _bestTimes[cfg.id];
              if (prev == null || timeMs < prev) _bestTimes[cfg.id] = timeMs;
              final prevM = _medals[cfg.id] ?? 0;
              if (medals > prevM) _medals[cfg.id] = medals;
            });
            _savePrefs();
            _loadDailyTop(forceRefresh: true);
          },
          onRank: (rank) {
            setState(() {
              final prevTr = _trackBestRanks[cfg.id];
              if (prevTr == null || rank < prevTr) _trackBestRanks[cfg.id] = rank;
              if (_bestRank == null || rank < _bestRank!) _bestRank = rank;
            });
            _savePrefs(syncRemote: false);
          },
        ),
        transitionsBuilder: (_, anim, _, child) {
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
    ).then((_) async {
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
          subtitle: 'برای اینکه اسمت، آواتار و تمام رکوردهایت برای همیشه ذخیره شوند و پاک نشوند، اکانتت رو بساز!',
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
                  builder: (_, _) => CustomPaint(painter: _RacingBgPainter(_bgCtrl.value)),
                ),
              ),
            ),
            Column(
          children: [
            // Matching Midnight-Plum 3D Top App Header Dock (rounded bottom corners)
            Container(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 8,
                left: 14,
                right: 14,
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
                  GestureDetector(
                    onTap: () {
                      _uiSound.playClick();
                      _openProfileSheet();
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        color: const Color(0xFF4C1D95),
                        boxShadow: const [
                          BoxShadow(color: Color(0x77A855F7), blurRadius: 16, offset: Offset(0, 4)),
                          BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
                        ],
                      ),
                      padding: const EdgeInsets.only(bottom: 4.5),
                      child: Container(
                        height: 41,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF3F2E6B), Color(0xFF261A48), Color(0xFF160E2B)],
                          ),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: const Color(0xCCE9D5FF), width: 1.4),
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
                                padding: const EdgeInsets.fromLTRB(11, 2, 5, 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _avatarCircle(_avatarFor(_playerName), 30, borderColor: const Color(0xCCC4B5FD), allowCustomPhoto: true),
                                    const SizedBox(width: 8),
                                    Column(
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
                                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, height: 1.05, shadows: [Shadow(color: Colors.black54, blurRadius: 3)]),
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
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Lv.${(_totalMedals ~/ 3) + 1}',
                                                style: const TextStyle(color: Color(0xFFC4B5FD), fontSize: 9.5, fontWeight: FontWeight.w900),
                                              ),
                                              const SizedBox(width: 6),
                                              Container(
                                                width: 44,
                                                height: 4.5,
                                                decoration: BoxDecoration(
                                                  color: const Color(0x44000000),
                                                  borderRadius: BorderRadius.circular(99),
                                                  border: Border.all(color: const Color(0x22FFFFFF), width: 0.5),
                                                ),
                                                child: FractionallySizedBox(
                                                  alignment: Alignment.centerRight,
                                                  widthFactor: ((_totalMedals % 3) + 0.35) / 3.0,
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      gradient: const LinearGradient(colors: [Color(0xFFC084FC), Color(0xFF7C3AED)]),
                                                      borderRadius: BorderRadius.circular(99),
                                                      boxShadow: const [BoxShadow(color: Color(0x88A855F7), blurRadius: 4)],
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Medals Pill + Settings Gear (Pro 3D Arcade Bevel)
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          setState(() => _tabIndex = 1);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: const Color(0xFF92400E),
                            boxShadow: const [
                              BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
                            ],
                          ),
                          padding: const EdgeInsets.only(bottom: 4.5),
                          child: Container(
                            height: 41,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF473052), Color(0xFF281A36), Color(0xFF170E22)],
                              ),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: const Color(0xCCFDE68A), width: 1.4),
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
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.stars_rounded, color: Color(0xFFFBBF24), size: 19),
                                        const SizedBox(width: 5),
                                        Text(
                                          '$_totalMedals',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13.5,
                                            fontFeatures: [FontFeature.tabularFigures()],
                                            shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
                                          ),
                                        ),
                                        const SizedBox(width: 7),
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: const LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [Color(0xFFA855F7), Color(0xFF6D28D9)],
                                            ),
                                            border: Border.all(color: const Color(0xCCE9D5FF), width: 1),
                                            boxShadow: const [BoxShadow(color: Color(0x887C3AED), blurRadius: 6)],
                                          ),
                                          child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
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
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          _uiSound.playClick();
                          _openProfileSheet();
                        },
                        child: Container(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF4C1D95),
                            boxShadow: [
                              BoxShadow(color: Color(0x77A855F7), blurRadius: 16, offset: Offset(0, 4)),
                              BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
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
                                colors: [Color(0xFF3F2E6B), Color(0xFF261A48), Color(0xFF160E2B)],
                              ),
                              border: Border.all(color: const Color(0xCCE9D5FF), width: 1.4),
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
                                  const Icon(Icons.settings_rounded, color: Colors.white, size: 20, shadows: [Shadow(color: Colors.black54, blurRadius: 3)]),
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

            // Matching Midnight-Plum 3D Bottom Navigation Dock
            Container(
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
                  _navTab(1, Icons.flag_rounded, 'کمپین'),
                  const SizedBox(width: 7),
                  _navTab(2, Icons.directions_car_rounded, 'گاراژ'),
                  const SizedBox(width: 7),
                  _navTab(3, Icons.emoji_events_rounded, 'رکوردها'),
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
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: active ? const Color(0xFF4C1D95) : const Color(0xFF0E0A18),
              boxShadow: active
                  ? const [
                      BoxShadow(color: Color(0x77A855F7), blurRadius: 16, offset: Offset(0, 3)),
                      BoxShadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 4)),
                    ]
                  : const [
                      BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
                    ],
            ),
            padding: EdgeInsets.only(bottom: active ? 4.5 : 3),
            child: Container(
              height: 49,
              decoration: BoxDecoration(
                gradient: active
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFC084FC), Color(0xFF8B5CF6), Color(0xFF5B21B6)],
                      )
                    : const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF261E3D), Color(0xFF151024)],
                      ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active ? const Color(0xCCE9D5FF) : const Color(0x4DA78BFA),
                  width: active ? 1.4 : 1.1,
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
                          child: Icon(
                            icon,
                            size: 19,
                            color: active ? Colors.white : const Color(0xFFC4B5FD),
                            shadows: active ? const [Shadow(color: Color(0xAAFFFFFF), blurRadius: 8)] : null,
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
    final modes = [getWeeklyConfig(), ...kAlwaysOnModes];
    final topTimeStr = _dailyTopEntry != null ? formatTime(_dailyTopEntry!.timeMs) : '--:--.--';
    final dailyRank = _trackBestRanks[todayCfg.id];
    final rankStr = dailyRank != null ? '#$dailyRank' : '#--';

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        final heroH = (h * 0.315).clamp(170.0, 214.0);
        return Column(
          children: [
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
            child: GestureDetector(
              onTap: () => _startTrack(todayCfg),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.skewX(-0.22),
                child: AnimatedBuilder(
                  animation: _bgCtrl,
                  builder: (_, _) {
                    final sheen = (_bgCtrl.value * 2.2) % 2.2 - 0.6;
                    return Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: const Color(0xFF3B0764),
                        boxShadow: const [
                          BoxShadow(color: Color(0xAA9333EA), blurRadius: 24, offset: Offset(0, 8)),
                          BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
                        ],
                      ),
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFA855F7), Color(0xFF7C3AED), Color(0xFF5B21B6)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0x99E9D5FF), width: 1.3),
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
                              Positioned.fill(
                                child: FractionallySizedBox(
                                  widthFactor: 0.45,
                                  alignment: Alignment(sheen * 2 - 1, 0),
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Colors.transparent, Color(0x38FFFFFF), Colors.transparent],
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
                                    Icon(Icons.sports_score_rounded, color: Colors.white, size: 23),
                                    SizedBox(width: 8),
                                    Text('شروع مسابقه', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17.5, shadows: [Shadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2))])),
                                    SizedBox(width: 6),
                                    Icon(Icons.chevron_left_rounded, color: Colors.white, size: 23),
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

        // 2x2 Track Cards Grid (fills remaining height cleanly with zero scroll)
        Expanded(
          child: Padding(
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
                  ),
                ],
              ],
            ),
          ),
        ),
          ],
        );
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
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xE0231B36), Color(0xE0130F21)],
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
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xE0231B36), Color(0xE0130F21)],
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

  Widget _quickActionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? badge,
    required VoidCallback onTap,
  }) {
    final lipColor = Color.lerp(iconColor, const Color(0xFF0A0812), 0.72)!;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(19),
          color: lipColor,
          boxShadow: [
            BoxShadow(color: iconColor.withValues(alpha: 0.24), blurRadius: 16, offset: const Offset(0, 4)),
            const BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
          ],
        ),
        padding: const EdgeInsets.only(bottom: 5),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(const Color(0xFF231C3D), iconColor, 0.14)!,
                const Color(0xFF151026),
                const Color(0xFF0E0B1A),
              ],
            ),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: iconColor.withValues(alpha: 0.58), width: 1.3),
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
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x36FFFFFF), Colors.transparent],
                      ),
                    ),
                  ),
                ),
                // Soft ambient glow behind the icon
                Positioned(
                  top: -12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      width: 66,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [iconColor.withValues(alpha: 0.28), Colors.transparent],
                        ),
                      ),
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
                                  BoxShadow(color: iconColor.withValues(alpha: 0.55), blurRadius: 14, offset: const Offset(0, 3)),
                                  const BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
                                ],
                              ),
                              child: Icon(
                                icon,
                                color: Colors.white,
                                size: 21,
                                shadows: const [Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1.5))],
                              ),
                            ),
                            if (badge != null)
                              Positioned(
                                top: -3,
                                right: -4,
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
                                  child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900)),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 9.5, fontWeight: FontWeight.w700),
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
    );
  }

  Widget _difficultyBadge(double complexity) {
    final level = complexity >= 0.42 ? 3 : (complexity >= 0.34 ? 2 : 1);
    final label = level == 3 ? 'سخت' : (level == 2 ? 'متوسط' : 'آسان');
    final col = level == 3
        ? const Color(0xFFFB7185)
        : (level == 2 ? const Color(0xFFFBBF24) : const Color(0xFF34D399));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(const Color(0xE821133B), col.withValues(alpha: 0.42), 0.32)!,
            const Color(0xEE0C0818),
          ],
        ),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: col.withValues(alpha: 0.85), width: 1.15),
        boxShadow: [
          BoxShadow(color: col.withValues(alpha: 0.36), blurRadius: 10, offset: const Offset(0, 2)),
          const BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (i) {
              final active = i < level;
              return Container(
                width: 2.6,
                height: 4.5 + i * 2.2,
                margin: EdgeInsets.only(left: i == 2 ? 0 : 1.5),
                decoration: BoxDecoration(
                  color: active ? col : const Color(0x33FFFFFF),
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: active ? [BoxShadow(color: col.withValues(alpha: 0.85), blurRadius: 4)] : null,
                ),
              );
            }),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 9.2,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: col.withValues(alpha: 0.85), blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _suggestedTrackCard(TrackConfig cfg, BuiltTrack built, int? bestMs) {
    final envCol = cfg.env == 'dirt' ? const Color(0xFFC084FC) : (cfg.env == 'track' ? const Color(0xFFA855F7) : const Color(0xFF38BDF8));
    final topEntry = _trackTopEntries[cfg.id];
    final isFirst = _trackBestRanks[cfg.id] == 1 || (topEntry != null && _isMe(topEntry.player));
    final cardAccent = isFirst ? const Color(0xFFFBBF24) : envCol;
    final lipCol = Color.lerp(cardAccent, const Color(0xFF090710), 0.76)!;
    final imgAsset = cfg.id.startsWith('weekly')
        ? 'assets/images/track_weekly.jpg'
        : (cfg.id == 'drift_arena'
            ? 'assets/images/track_drift.jpg'
            : (cfg.id == 'always_gp' ? 'assets/images/track_gp.jpg' : 'assets/images/track_neon.jpg'));
    return GestureDetector(
      onTap: () => _startTrack(cfg),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: lipCol,
          boxShadow: [
            BoxShadow(color: cardAccent.withValues(alpha: isFirst ? 0.34 : 0.24), blurRadius: 16, offset: const Offset(0, 4)),
            const BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 6)),
          ],
        ),
        padding: const EdgeInsets.only(bottom: 5),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardAccent.withValues(alpha: isFirst ? 0.88 : 0.56), width: isFirst ? 1.6 : 1.35),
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
                        colors: [Color(0x550B0814), Color(0x220B0814), Color(0xF50B0814)],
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
                        colors: [Color(0x33FFFFFF), Colors.transparent],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 48,
                    height: 34,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xE00B0814),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: envCol.withValues(alpha: 0.78), width: 1.2),
                      boxShadow: [BoxShadow(color: envCol.withValues(alpha: 0.32), blurRadius: 8)],
                    ),
                    child: CustomPaint(painter: TrackPreviewPainter(built, strokeColor: envCol)),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isFirst) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Color(0xFFFBBF24), Color(0xFFD97706)]),
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: const [BoxShadow(color: Color(0x88FBBF24), blurRadius: 8)],
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.emoji_events_rounded, color: Color(0xFF1E1304), size: 11),
                              SizedBox(width: 2),
                              Text('اول', style: TextStyle(color: Color(0xFF1E1304), fontSize: 8.5, fontWeight: FontWeight.w900)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      _difficultyBadge(cfg.complexity),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                    decoration: BoxDecoration(
                      color: const Color(0xDE0C0816),
                      border: Border(top: BorderSide(color: cardAccent.withValues(alpha: 0.35), width: 0.9)),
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
      ),
    );
  }

  Widget _buildCampaignTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      children: [
        GridView.builder(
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
      ],
    );
  }

  Widget _stageCard(TrackConfig cfg, BuiltTrack built, int? bestMs, bool unlocked) {
    final envCol = cfg.env == 'dirt' ? const Color(0xFFC084FC) : (cfg.env == 'track' ? const Color(0xFFA855F7) : const Color(0xFF38BDF8));
    final topEntry = _trackTopEntries[cfg.id];
    final isFirst = _trackBestRanks[cfg.id] == 1 || (topEntry != null && _isMe(topEntry.player));
    final cardAccent = isFirst ? const Color(0xFFFBBF24) : envCol;
    final envLabel = cfg.env == 'dirt' ? 'نئون بنفش' : (cfg.env == 'track' ? 'پیست' : 'خیابانی');
    final lipCol = Color.lerp(cardAccent, const Color(0xFF090710), 0.76)!;
    const streetImgs = ['assets/images/camp_street_rain.jpg', 'assets/images/track_neon.jpg', 'assets/images/track_gp.jpg'];
    const dirtImgs = ['assets/images/track_drift.jpg', 'assets/images/hero_car.jpg'];
    const trackImgs = ['assets/images/track_weekly.jpg', 'assets/images/track_gp.jpg', 'assets/images/track_neon.jpg'];
    final pool = cfg.env == 'dirt' ? dirtImgs : (cfg.env == 'track' ? trackImgs : streetImgs);
    final imgAsset = pool[cfg.seed % pool.length];
    return GestureDetector(
      onTap: unlocked ? () => _startTrack(cfg) : null,
      child: Opacity(
        opacity: unlocked ? 1.0 : 0.45,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            color: unlocked ? lipCol : const Color(0xFF141418),
            boxShadow: [
              if (unlocked) BoxShadow(color: cardAccent.withValues(alpha: isFirst ? 0.30 : 0.18), blurRadius: 14, offset: const Offset(0, 4)),
              const BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 5)),
            ],
          ),
          padding: const EdgeInsets.only(bottom: 4.5),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: unlocked ? cardAccent.withValues(alpha: isFirst ? 0.85 : 0.50) : const Color(0xFF2C2C2E),
                width: isFirst ? 1.6 : 1.2,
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
                          colors: [Color(0x660B0814), Color(0x330B0814), Color(0xF20B0814)],
                          stops: [0.0, 0.42, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 20,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x28FFFFFF), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  // Subtle track minimap badge
                  Positioned(
                    top: 30,
                    right: 8,
                    child: Container(
                      width: 46,
                      height: 32,
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xDD0B0814),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: envCol.withValues(alpha: 0.68), width: 1.1),
                      ),
                      child: CustomPaint(painter: TrackPreviewPainter(built, strokeColor: envCol)),
                    ),
                  ),
                  // Environment badge (Neon Glass Pill with Icon)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(const Color(0xE622133D), envCol.withValues(alpha: 0.45), 0.35)!,
                            const Color(0xEE0D0819),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: envCol.withValues(alpha: 0.85), width: 1.15),
                        boxShadow: [
                          BoxShadow(color: envCol.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 2)),
                          const BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 2)),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            cfg.env == 'dirt'
                                ? Icons.bolt_rounded
                                : (cfg.env == 'track' ? Icons.flag_circle_rounded : Icons.location_city_rounded),
                            size: 11,
                            color: envCol,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            envLabel,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.2,
                              fontWeight: FontWeight.w900,
                              shadows: [Shadow(color: envCol.withValues(alpha: 0.8), blurRadius: 6)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Arcade PLAY / LOCK badge + #1 Cup
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: unlocked
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFFA855F7), Color(0xFF6D28D9)],
                                  )
                                : const LinearGradient(colors: [Color(0xCC1E1B2E), Color(0xCC0F0D18)]),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: unlocked ? const Color(0xCCF3E8FF) : const Color(0x44FFFFFF),
                              width: unlocked ? 1.15 : 0.9,
                            ),
                            boxShadow: unlocked
                                ? const [
                                    BoxShadow(color: Color(0x889333EA), blurRadius: 12, offset: Offset(0, 2)),
                                    BoxShadow(color: Color(0x77000000), blurRadius: 6, offset: Offset(0, 2)),
                                  ]
                                : const [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                unlocked ? Icons.play_arrow_rounded : Icons.lock_rounded,
                                size: 12.5,
                                color: unlocked ? Colors.white : const Color(0xFF94A3B8),
                              ),
                              if (unlocked) ...[
                                const SizedBox(width: 3),
                                const Text(
                                  'RACE',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.2,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (isFirst) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B)]),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: const Color(0xAAFEF9C3), width: 1.0),
                              boxShadow: const [BoxShadow(color: Color(0x99FBBF24), blurRadius: 10)],
                            ),
                            child: const Icon(Icons.emoji_events_rounded, size: 12, color: Color(0xFF1E1304)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Bottom telemetry footer
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                      decoration: const BoxDecoration(
                        color: Color(0xD90B0814),
                        border: Border(top: BorderSide(color: Color(0x22A78BFA), width: 0.8)),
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

  Widget _buildGarageTab() {
    final meds = _totalMedals;
    final curCar = kCarSkins.firstWhere((c) => c.id == _selectedCarId, orElse: () => kCarSkins.first);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      children: [
        // Pro 3D Neon Hero Showroom Stage
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: const Color(0xFF2E1065),
            boxShadow: [
              BoxShadow(color: curCar.color.withValues(alpha: 0.32), blurRadius: 24, offset: const Offset(0, 6)),
              const BoxShadow(color: Color(0x447C3AED), blurRadius: 22, offset: Offset(0, 6)),
              const BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 8)),
            ],
          ),
          padding: const EdgeInsets.only(bottom: 5),
          child: Container(
            height: 172,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(const Color(0xFF2B1B4D), curCar.color, 0.16)!,
                  const Color(0xFF17102B),
                  const Color(0xFF0B0814),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x99C084FC), width: 1.4),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(21),
              child: Stack(
                children: [
                  // AAA Showroom diagonal light shafts & subtle floor grid
                  Positioned.fill(
                    child: CustomPaint(painter: _ShowroomBgPainter(curCar.color)),
                  ),
                  // Top glossy 3D highlight rim
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 24,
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
                  // Pulsing ambient spotlight tinted with active car color
                  Positioned(
                    left: -20,
                    top: -20,
                    child: AnimatedBuilder(
                      animation: _bgCtrl,
                      builder: (_, _) {
                        final pulse = 0.5 + 0.5 * sin(_bgCtrl.value * 2 * pi);
                        return Transform.scale(
                          scale: 0.94 + pulse * 0.14,
                          child: Container(
                            width: 225,
                            height: 205,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  Color.lerp(const Color(0x48A855F7), curCar.color.withValues(alpha: 0.42), pulse)!,
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // Soft showroom floor shadow under active car
                  Positioned(
                    left: 24,
                    bottom: 22,
                    width: 134,
                    height: 24,
                    child: Container(
                      decoration: const BoxDecoration(
                        borderRadius: BorderRadius.all(Radius.elliptical(134, 24)),
                        gradient: RadialGradient(colors: [Color(0xAA000000), Colors.transparent]),
                      ),
                    ),
                  ),
                  // Active car on the showcase floor with smooth swap animation
                  Positioned(
                    left: 14,
                    top: 16,
                    bottom: 22,
                    width: 154,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(scale: Tween(begin: 0.86, end: 1.0).animate(anim), child: child),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(curCar.id),
                          child: curCar.isoAsset != null
                              ? Transform.translate(
                                  offset: const Offset(0, -14),
                                  child: Transform.scale(
                                    scale: curCar.isoScale * 1.30,
                                    child: Image.asset(curCar.isoAsset!, fit: BoxFit.contain),
                                  ),
                                )
                              : SizedBox(
                                  width: 138,
                                  height: 74,
                                  child: CustomPaint(painter: _SingleCarPainter(curCar)),
                                ),
                        ),
                      ),
                    ),
                  ),
                  // Right-side title, badge, and description
                  Positioned(
                    right: 16,
                    top: 16,
                    bottom: 16,
                    left: 174,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0xFF9333EA), Color(0xFF6D28D9)]),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: const Color(0xAAE9D5FF)),
                                boxShadow: const [BoxShadow(color: Color(0x557C3AED), blurRadius: 8)],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.workspace_premium_rounded, color: Color(0xFFFBBF24), size: 12),
                                  SizedBox(width: 4),
                                  Text('خودرو فعال', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: const Color(0xAA0B0814),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: curCar.color.withValues(alpha: 0.7)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: curCar.color)),
                                  const SizedBox(width: 4),
                                  Text(curCar.style == 'rally' ? 'RALLY' : 'GT', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Text(
                          curCar.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19.5, shadows: [Shadow(color: Colors.black54, blurRadius: 6)]),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          curCar.desc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5, height: 1.3, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        // 3 Mini Telemetry Spec Bars
                        Row(
                          children: [
                            _miniSpecBar('سرعت', curCar.id.startsWith('cyber') || curCar.id.startsWith('azure') ? 0.96 : (curCar.style == 'rally' ? 0.78 : 0.88), const Color(0xFF38BDF8)),
                            const SizedBox(width: 6),
                            _miniSpecBar('شتاب', curCar.id.startsWith('f1_') || curCar.id.startsWith('cyber') ? 0.94 : 0.84, const Color(0xFFC084FC)),
                            const SizedBox(width: 6),
                            _miniSpecBar('دریفت', curCar.style == 'rally' ? 0.95 : 0.86, const Color(0xFF34D399)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Luminous multi-stop gradient border on Hero Showroom
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _GradientBorderPainter(
                          radius: 21,
                          strokeWidth: 1.8,
                          colors: [
                            const Color(0xFFE9D5FF),
                            curCar.color.withValues(alpha: 0.95),
                            const Color(0xFF5B21B6),
                            const Color(0xFFC084FC),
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
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Icon(Icons.directions_car_rounded, color: Color(0xFFC084FC), size: 18),
                SizedBox(width: 6),
                Text('انتخاب بدنه ماشین', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5)),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0x28A855F7),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: const Color(0x55C084FC)),
              ),
              child: Text('${kCarSkins.length} خودرو', style: const TextStyle(color: Color(0xFFE9D5FF), fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: kCarSkins.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 11, crossAxisSpacing: 11, childAspectRatio: 0.98),
          itemBuilder: (_, i) {
            final sk = kCarSkins[i];
            final unlocked = meds >= sk.reqMedals;
            final selected = _selectedCarId == sk.id;
            return GestureDetector(
              onTap: unlocked
                  ? () {
                      _uiSound.playClick();
                      setState(() => _selectedCarId = sk.id);
                      _savePrefs();
                    }
                  : null,
              child: Opacity(
                opacity: unlocked ? 1.0 : 0.45,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(19),
                    boxShadow: [
                      if (selected)
                        BoxShadow(color: sk.color.withValues(alpha: 0.42), blurRadius: 18, offset: const Offset(0, 4))
                      else
                        const BoxShadow(color: Color(0x287C3AED), blurRadius: 12, offset: Offset(0, 3)),
                      const BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 6)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: selected
                                ? [
                                    Color.lerp(const Color(0x6E3F2970), sk.color.withValues(alpha: 0.45), 0.32)!,
                                    const Color(0x441A1032),
                                  ]
                                : [
                                    Color.lerp(const Color(0x482B1E4A), sk.color.withValues(alpha: 0.28), 0.18)!,
                                    const Color(0x2A120B22),
                                  ],
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Stack(
                        children: [
                          // Mini showroom light shafts & perspective floor
                          Positioned.fill(
                            child: Opacity(
                              opacity: selected ? 0.90 : 0.42,
                              child: CustomPaint(painter: _ShowroomBgPainter(sk.color)),
                            ),
                          ),
                          // Top glossy sheen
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
                                  colors: [Color(0x2EFFFFFF), Colors.transparent],
                                ),
                              ),
                            ),
                          ),
                          // Colored radial spotlight behind car
                          Positioned.fill(
                            child: Center(
                              child: Container(
                                width: 118,
                                height: 88,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      sk.color.withValues(alpha: selected ? 0.34 : 0.16),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Soft ground shadow under car
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: 36,
                            height: 18,
                            child: Container(
                              decoration: const BoxDecoration(
                                borderRadius: BorderRadius.all(Radius.elliptical(100, 18)),
                                gradient: RadialGradient(colors: [Color(0x99000000), Colors.transparent]),
                              ),
                            ),
                          ),
                          // Top row: status pill + color dot
                          Positioned(
                            top: 8,
                            left: 8,
                            right: 8,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: selected ? const Color(0x667C3AED) : const Color(0x3310B981),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: selected ? const Color(0xFFD8B4FE) : const Color(0x6634D399)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selected ? const Color(0xFFE9D5FF) : const Color(0xFF34D399),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        unlocked ? (selected ? 'فعال' : 'آماده') : '${sk.reqMedals} مدال',
                                        style: TextStyle(color: selected ? Colors.white : const Color(0xFF6EE7B7), fontSize: 8.5, fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xAA0B0814),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: sk.color.withValues(alpha: 0.65), width: 0.9),
                                  ),
                                  child: Text(
                                    sk.style == 'rally' ? 'RALLY' : 'GT',
                                    style: const TextStyle(color: Colors.white70, fontSize: 7.5, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Centered car preview above nameplate (pops forward when selected)
                          Positioned(
                            top: 26,
                            left: 6,
                            right: 6,
                            bottom: 34,
                            child: ClipRect(
                              child: Center(
                                child: AnimatedScale(
                                  scale: selected ? 1.07 : 1.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutBack,
                                  child: sk.isoAsset != null
                                      ? Transform.translate(
                                          offset: const Offset(0, -10),
                                          child: Transform.scale(
                                            scale: sk.isoScale * 1.18,
                                            child: Image.asset(sk.isoAsset!, fit: BoxFit.contain),
                                          ),
                                        )
                                      : SizedBox(
                                          width: 150,
                                          height: 78,
                                          child: CustomPaint(painter: _SingleCarPainter(sk)),
                                        ),
                                ),
                              ),
                            ),
                          ),
                          // Soft faded glass nameplate (no black box)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(9, 14, 9, 8),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Color(0x401D1336),
                                    Color(0x70140D26),
                                  ],
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      sk.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11.5),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: sk.color.withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: sk.color.withValues(alpha: 0.65), width: 0.8),
                                    ),
                                    child: Text(
                                      (sk.id == 'cyber_phantom' || sk.id == 'azure_viper' || sk.id.startsWith('f1_')) ? 'S+' : 'A+',
                                      style: TextStyle(color: Color.lerp(sk.color, Colors.white, 0.45), fontSize: 8, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (selected)
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  width: 38,
                                  height: 2.5,
                                  decoration: BoxDecoration(
                                    color: sk.color,
                                    borderRadius: BorderRadius.circular(99),
                                    boxShadow: [BoxShadow(color: sk.color.withValues(alpha: 0.85), blurRadius: 8)],
                                  ),
                                ),
                              ),
                            ),
                          // Multi-stop metallic-neon gradient border
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _GradientBorderPainter(
                                  radius: 18,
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
    final builtTrack = buildTrack(currentTrack);
    final envCol = currentTrack.env == 'dirt'
        ? const Color(0xFFFBBF24)
        : (currentTrack.env == 'track' ? const Color(0xFFFB7185) : const Color(0xFF38BDF8));
    final envLabel = currentTrack.env == 'dirt' ? 'نئون بنفش' : (currentTrack.env == 'track' ? 'پیست' : 'خیابانی');
    final myIdx = _lbEntries.indexWhere((e) => _isMe(e.player));

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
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
                              painter: _GradientBorderPainter(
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
                _loadLeaderboard(_lbTrackId);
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
                            painter: _GradientBorderPainter(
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
                          painter: _GradientBorderPainter(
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
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
                      'هنوز رکوردی ثبت نشده — اولین نفر باشید!',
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
                              ? _podiumCard(_lbEntries[1], 2, const Color(0xFFE2E8F0), '🥈', 142)
                              : const SizedBox(),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _podiumCard(_lbEntries[0], 1, const Color(0xFFFBBF24), '👑', 162),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _lbEntries.length >= 3
                              ? _podiumCard(_lbEntries[2], 3, const Color(0xFFFB923C), '🥉', 132)
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),

                  // My Current Rank Pill (if user is on this leaderboard)
                  if (myIdx != -1)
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
                                    painter: _GradientBorderPainter(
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
                                        myIdx == 0 ? Icons.workspace_premium_rounded : Icons.speed_rounded,
                                        color: myIdx == 0 ? const Color(0xFFFBBF24) : const Color(0xFFD8B4FE),
                                        size: 19,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          myIdx == 0
                                              ? 'شما صدرنشین این پیست هستید!'
                                              : 'رتبه فعلی شما در این پیست: #${myIdx + 1}',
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
                                          formatTime(_lbEntries[myIdx].timeMs),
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

                  // Rank 4+ Glassmorphic Rows
                  ..._lbEntries.skip(3).toList().asMap().entries.map((entry) {
                    final i = entry.key + 3;
                    final r = entry.value;
                    final isMe = _isMe(r.player);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          if (isMe)
                            const BoxShadow(color: Color(0x38A855F7), blurRadius: 14, offset: Offset(0, 3)),
                          const BoxShadow(color: Color(0x44000000), blurRadius: 8, offset: Offset(0, 3)),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: isMe
                                    ? const [Color(0x664C1D95), Color(0x441E1038)]
                                    : const [Color(0x4424193E), Color(0x30120B22)],
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _GradientBorderPainter(
                                      radius: 16,
                                      strokeWidth: isMe ? 1.45 : 1.0,
                                      colors: isMe
                                          ? const [
                                              Color(0xCCF3E8FF),
                                              Color(0xFFA855F7),
                                              Color(0x666D28D9),
                                              Color(0xAAC084FC),
                                            ]
                                          : const [
                                              Color(0x55E9D5FF),
                                              Color(0x28A78BFA),
                                              Color(0x184C1D95),
                                              Color(0x38A78BFA),
                                            ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 30,
                                        height: 30,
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
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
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
                          final built = buildTrack(cfg);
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
                                        painter: _GradientBorderPainter(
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
            height: height,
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
                Positioned.fill(
                  child: CustomPaint(
                    painter: _GradientBorderPainter(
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: color.withValues(alpha: 0.45), width: 0.9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(badge, style: TextStyle(fontSize: isFirst ? 14 : 12)),
                              const SizedBox(width: 4),
                              Text(
                                '#$rank',
                                style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: isFirst ? 12.5 : 11),
                              ),
                            ],
                          ),
                        ),
                        _avatarCircle(
                          av,
                          isFirst ? 44 : 36,
                          borderColor: color.withValues(alpha: isFirst ? 0.92 : 0.72),
                          allowCustomPhoto: isMe,
                          photoBase64: e.avatarPhoto,
                        ),
                        Text(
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

class _SingleCarPainter extends CustomPainter {
  final CarSkin skin;
  _SingleCarPainter(this.skin);

  @override
  void paint(Canvas canvas, Size size) {
    drawOpenWheelCar(canvas, size.width / 2, size.height / 2, 0, skin, 0.12);
  }

  @override
  bool shouldRepaint(covariant _SingleCarPainter oldDelegate) =>
      oldDelegate.skin.id != skin.id;
}

class _RacingBgPainter extends CustomPainter {
  final double phase;
  _RacingBgPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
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

class _ShowroomBgPainter extends CustomPainter {
  final Color accent;
  const _ShowroomBgPainter(this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    // Diagonal showroom light shafts from top-left
    for (int i = 0; i < 3; i++) {
      final x0 = 18.0 + i * 44.0;
      final shaft = Path()
        ..moveTo(x0, 0)
        ..lineTo(x0 + 26, 0)
        ..lineTo(x0 + 90, size.height)
        ..lineTo(x0 + 46, size.height)
        ..close();
      canvas.drawPath(
        shaft,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: i == 1 ? 0.06 : 0.035),
              accent.withValues(alpha: 0.02),
              Colors.transparent,
            ],
          ).createShader(Offset.zero & size),
      );
    }
    // Subtle horizon line + floor perspective lines
    final floorY = size.height * 0.72;
    canvas.drawLine(
      Offset(0, floorY),
      Offset(size.width, floorY),
      Paint()..color = const Color(0x1EA78BFA)..strokeWidth = 1.0,
    );
    final linePaint = Paint()..color = const Color(0x12C084FC)..strokeWidth = 0.8;
    for (int i = -3; i <= 5; i++) {
      final topX = size.width * 0.28 + i * 38.0;
      final botX = size.width * 0.28 + i * 64.0;
      canvas.drawLine(Offset(topX, floorY), Offset(botX, size.height), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShowroomBgPainter oldDelegate) => oldDelegate.accent != accent;
}

class _GradientBorderPainter extends CustomPainter {
  final double radius;
  final double strokeWidth;
  final List<Color> colors;

  const _GradientBorderPainter({
    required this.radius,
    required this.strokeWidth,
    required this.colors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(strokeWidth / 2), Radius.circular(radius));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
        stops: const [0.0, 0.36, 0.68, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _GradientBorderPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.strokeWidth != strokeWidth || oldDelegate.colors != colors;
}
