import 'package:flutter/material.dart';

class DriverAvatar {
  final String id;
  final IconData icon;
  final Color c1;
  final Color c2;

  const DriverAvatar({
    required this.id,
    required this.icon,
    required this.c1,
    required this.c2,
  });
}

const List<DriverAvatar> kDriverAvatars = [
  DriverAvatar(id: 'helmet', icon: Icons.sports_motorsports_rounded, c1: Color(0xFF7C3AED), c2: Color(0xFF4C1D95)),
  DriverAvatar(id: 'bolt', icon: Icons.bolt_rounded, c1: Color(0xFF06B6D4), c2: Color(0xFF0E7490)),
  DriverAvatar(id: 'fire', icon: Icons.local_fire_department_rounded, c1: Color(0xFFEF4444), c2: Color(0xFF991B1B)),
  DriverAvatar(id: 'crown', icon: Icons.workspace_premium_rounded, c1: Color(0xFFF59E0B), c2: Color(0xFFB45309)),
  DriverAvatar(id: 'rocket', icon: Icons.rocket_launch_rounded, c1: Color(0xFFEC4899), c2: Color(0xFF9D174D)),
  DriverAvatar(id: 'shield', icon: Icons.shield_rounded, c1: Color(0xFF10B981), c2: Color(0xFF065F46)),
];

class CarSkin {
  final String id;
  final String name;
  final Color color;
  final Color stripe;
  final String style;
  final String? spriteSlug;
  final String? isoSlug;
  final double topScale;
  final double isoScale;
  final int reqMedals;
  final bool isPremiumOnly;
  final String desc;

  String? get topAsset => spriteSlug != null ? 'assets/cars/top/${spriteSlug}_top.png' : null;
  String? get isoAsset {
    final s = isoSlug ?? spriteSlug;
    return s != null ? 'assets/cars/iso/${s}_iso.png' : null;
  }

  const CarSkin({
    required this.id,
    required this.name,
    required this.color,
    required this.stripe,
    required this.style,
    this.spriteSlug,
    this.isoSlug,
    this.topScale = 1.0,
    this.isoScale = 1.55,
    required this.reqMedals,
    this.isPremiumOnly = false,
    required this.desc,
  });
}

class TrailSkin {
  final String id;
  final String name;
  final Color color;
  final int reqMedals;
  final bool isPremiumOnly;

  const TrailSkin({
    required this.id,
    required this.name,
    required this.color,
    required this.reqMedals,
    this.isPremiumOnly = false,
  });
}

class TrackConfig {
  final String id;
  final String title;
  final String env; // street | dirt | track
  final int seed;
  final double complexity;
  final double roadWidth;

  const TrackConfig({
    required this.id,
    required this.title,
    required this.env,
    required this.seed,
    this.complexity = 0.32,
    this.roadWidth = 148,
  });
}

const List<CarSkin> kCarSkins = [
  CarSkin(id: 'f1_cobalt', name: 'فرمولا کبالت', color: Color(0xFF3B82F6), stripe: Color(0xFFBAE6FD), style: 'gt', spriteSlug: 'f1-cobalt', isoSlug: 'f1-cobalt', topScale: 1.06, reqMedals: 0, desc: 'فرمولای آبی کبالت با کنترل دقیق در پیچ‌ها.'),
  CarSkin(id: 'f1_emerald', name: 'فرمولا ونوم', color: Color(0xFF10B981), stripe: Color(0xFFECFDF5), style: 'gt', spriteSlug: 'f1-emerald', isoSlug: 'f1-emerald', topScale: 1.06, reqMedals: 0, desc: 'فرمولای سبز با پاسخ سریع فرمان.'),
  CarSkin(id: 'f1_gold', name: 'فرمولا تاج طلا', color: Color(0xFFFBBF24), stripe: Colors.white, style: 'gt', spriteSlug: 'f1-gold', isoSlug: 'f1-gold', topScale: 1.06, reqMedals: 0, desc: 'فرمولای طلایی قهرمانان.'),
  CarSkin(id: 'cyber_phantom', name: 'هایپر نئون بنفش', color: Color(0xFF9333EA), stripe: Color(0xFF38BDF8), style: 'gt', spriteSlug: 'cyber-phantom', topScale: 1.06, isoScale: 1.50, reqMedals: 0, isPremiumOnly: true, desc: 'هایپرکار سایبری با نورپردازی نئون بنفش و آبی.'),
  CarSkin(id: 'azure_viper', name: 'هایپر وایپر آبی', color: Color(0xFF0284C7), stripe: Color(0xFFEF4444), style: 'gt', spriteSlug: 'azure-viper', topScale: 1.06, isoScale: 1.50, reqMedals: 0, isPremiumOnly: true, desc: 'هایپرکار آیرودینامیک با باله مسابقه‌ای و چراغ‌های لیزری.'),
  CarSkin(id: 'f1_crimson', name: 'فرمولا آتشین', color: Color(0xFFEF4444), stripe: Color(0xFFFBBF24), style: 'gt', spriteSlug: 'crimson-hyper', topScale: 1.06, isoScale: 1.50, reqMedals: 0, isPremiumOnly: true, desc: 'هایپرکار آتشین با نورپردازی قرمز و طلایی گداخته.'),
  CarSkin(id: 'f1_obsidian', name: 'فرمولا ابسیدین طلایی', color: Color(0xFF1E1B2E), stripe: Color(0xFFFBBF24), style: 'gt', spriteSlug: 'f1-obsidian', topScale: 1.06, reqMedals: 0, isPremiumOnly: true, desc: 'خودرو انحصاری پریمیوم با بدنه ابسیدین و رینگ طلایی.'),
  CarSkin(id: 'f1_galaxy', name: 'فرمولا کهکشانی', color: Color(0xFF7C3AED), stripe: Color(0xFF22D3EE), style: 'gt', spriteSlug: 'f1-galaxy', topScale: 1.06, reqMedals: 0, isPremiumOnly: true, desc: 'خودرو انحصاری پریمیوم با رنگ‌آمیزی نئونی کهکشانی.'),
];

const List<TrailSkin> kTrailSkins = [
  TrailSkin(id: 'smoke', name: 'دود کلاسیک', color: Color(0x73E2E8F0), reqMedals: 0),
  TrailSkin(id: 'ember', name: 'جرقه آتش', color: Color(0xADFB923C), reqMedals: 0),
  TrailSkin(id: 'cyan', name: 'رد لیزر آبی', color: Color(0xAD38BDF8), reqMedals: 0),
  TrailSkin(id: 'emerald', name: 'رد نئون سبز', color: Color(0xAD34D399), reqMedals: 0),
  TrailSkin(id: 'violet', name: 'پلاسمای بنفش', color: Color(0xADC084FC), reqMedals: 0),
  TrailSkin(id: 'gold', name: 'گرد طلا', color: Color(0xBFFBBF24), reqMedals: 0),
  TrailSkin(id: 'premium_plasma', name: 'هاله سلطنتی پریمیوم', color: Color(0xD9FDE047), reqMedals: 0, isPremiumOnly: true),
];

const List<TrackConfig> kCampaignStages = [
  TrackConfig(id: 'stage_1', title: 'مارینا', env: 'street', seed: 1011, complexity: 0.22, roadWidth: 156),
  TrackConfig(id: 'stage_2', title: 'گرندپری', env: 'street', seed: 2044, complexity: 0.30, roadWidth: 148),
  TrackConfig(id: 'stage_3', title: 'لومان', env: 'street', seed: 3099, complexity: 0.38, roadWidth: 142),
  TrackConfig(id: 'stage_4', title: 'نوربرگ‌رینگ', env: 'dirt', seed: 4120, complexity: 0.26, roadWidth: 158),
  TrackConfig(id: 'stage_5', title: 'سوزوکا', env: 'dirt', seed: 5288, complexity: 0.34, roadWidth: 150),
  TrackConfig(id: 'stage_7', title: 'اینترلاگوس', env: 'track', seed: 7415, complexity: 0.30, roadWidth: 152),
  TrackConfig(id: 'stage_8', title: 'مونزا', env: 'track', seed: 8532, complexity: 0.39, roadWidth: 144),
  TrackConfig(id: 'stage_9', title: 'سیلورستون', env: 'track', seed: 9677, complexity: 0.47, roadWidth: 138),
];

double Function() mulberry32(int seed) {
  int a = seed & 0xFFFFFFFF;
  return () {
    a = (a + 0x6D2B79F5) & 0xFFFFFFFF;
    int t = (a ^ (a >> 15)) * (a | 1);
    t &= 0xFFFFFFFF;
    t ^= (t + ((t ^ (t >> 7)) * (t | 61))) & 0xFFFFFFFF;
    return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0;
  };
}

DateTime tehranNow() {
  return DateTime.now().toUtc().add(const Duration(hours: 3, minutes: 30));
}

DateTime tehranCalendarDate(int daysAgo) {
  final now = tehranNow();
  return DateTime.utc(now.year, now.month, now.day - daysAgo);
}

String dateStrOffset(int daysAgo) {
  final d = tehranCalendarDate(daysAgo);
  final y = d.year.toString();
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

int hashString(String str) {
  int h = 2166136261;
  for (int i = 0; i < str.length; i++) {
    h ^= str.codeUnitAt(i);
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

String jalaliDateLabel(int daysAgo) {
  final dt = tehranCalendarDate(daysAgo);
  int gy = dt.year;
  final int gm = dt.month;
  final int gd = dt.day;
  const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final int gy2 = gm > 2 ? gy + 1 : gy;
  int days = 355666 +
      365 * gy +
      ((gy2 + 3) ~/ 4) -
      ((gy2 + 99) ~/ 100) +
      ((gy2 + 399) ~/ 400) +
      gd +
      gdm[gm - 1];
  days %= 12053;
  days %= 1461;
  if (days > 365) {
    days = (days - 1) % 365;
  }
  final int jm = (days < 186) ? 1 + (days ~/ 31) : 7 + ((days - 186) ~/ 30);
  final int jd = 1 + ((days < 186) ? (days % 31) : ((days - 186) % 30));
  const months = [
    'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
    'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
  ];
  return '$jd ${months[jm - 1]}';
}

TrackConfig getDailyConfig(int daysAgo) {
  final ds = dateStrOffset(daysAgo);
  final jLabel = jalaliDateLabel(daysAgo);
  const envs = ['street', 'dirt', 'track'];
  final seed = hashString('mr_$ds');
  final env = envs[seed % 3];
  return TrackConfig(
    id: 'daily_$ds',
    title: daysAgo == 0 ? 'پیست امروز ($jLabel)' : 'پیست $jLabel',
    env: env,
    seed: seed,
    complexity: 0.28 + (seed % 18) * 0.01,
    roadWidth: 146,
  );
}

TrackConfig getWeeklyConfig() {
  final today = tehranCalendarDate(0);
  final diffDays = today.difference(DateTime.utc(2026, 1, 1)).inDays;
  final weekIdx = diffDays < 0 ? 0 : (diffDays ~/ 7);
  final seed = hashString('mr_weekly_$weekIdx');
  const envs = ['track', 'street', 'dirt'];
  return TrackConfig(
    id: 'weekly_$weekIdx',
    title: 'چالش هفته',
    env: envs[seed % 3],
    seed: seed,
    complexity: 0.34 + (seed % 12) * 0.01,
    roadWidth: 146,
  );
}

const List<TrackConfig> kAlwaysOnModes = [
  TrackConfig(id: 'drift_arena', title: 'سوزوکا', env: 'dirt', seed: 7741, complexity: 0.48, roadWidth: 148),
  TrackConfig(id: 'always_gp', title: 'نوربرگ‌رینگ', env: 'track', seed: 8821, complexity: 0.28, roadWidth: 162),
  TrackConfig(id: 'always_neon', title: 'مارینا', env: 'street', seed: 9913, complexity: 0.39, roadWidth: 144),
  TrackConfig(id: 'always_turbo', title: 'گرندپری', env: 'street', seed: 6529, complexity: 0.34, roadWidth: 152),
];

String formatTime(int ms) {
  final mins = ms ~/ 60000;
  final secs = (ms % 60000) ~/ 1000;
  final cs = (ms % 1000) ~/ 10;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}
