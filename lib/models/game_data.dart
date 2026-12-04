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
  final String spriteSlug;
  final int reqMedals;
  final String desc;

  String get topAsset => 'assets/cars/top/${spriteSlug}_top.png';
  String get isoAsset => 'assets/cars/iso/${spriteSlug}_iso.png';

  const CarSkin({
    required this.id,
    required this.name,
    required this.color,
    required this.stripe,
    required this.style,
    required this.spriteSlug,
    required this.reqMedals,
    required this.desc,
  });
}

class TrailSkin {
  final String id;
  final String name;
  final Color color;
  final int reqMedals;

  const TrailSkin({
    required this.id,
    required this.name,
    required this.color,
    required this.reqMedals,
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
  CarSkin(id: 'crimson', name: 'آتشین کلاسیک', color: Color(0xFFEF4444), stripe: Colors.white, style: 'gt', spriteSlug: 'sports-car', reqMedals: 0, desc: 'فرمولای مسابقه‌ای سبک با تعادل عالی.'),
  CarSkin(id: 'cobalt', name: 'کبالت مسابقه‌ای', color: Color(0xFF3B82F6), stripe: Color(0xFFBAE6FD), style: 'gt', spriteSlug: 'coupe', reqMedals: 0, desc: 'شاسی آبی کبالت با کنترل دقیق در پیچ‌ها.'),
  CarSkin(id: 'emerald', name: 'سبز ونوم', color: Color(0xFF10B981), stripe: Color(0xFFECFDF5), style: 'gt', spriteSlug: 'compact-car', reqMedals: 0, desc: 'شتاب نرم و پاسخ سریع فرمان.'),
  CarSkin(id: 'amber', name: 'رالی طلایی', color: Color(0xFFF59E0B), stripe: Color(0xFF1E293B), style: 'rally', spriteSlug: 'dune-buggy', reqMedals: 0, desc: 'مجهز به چراغ سقفی رالی مخصوص پیست خاکی.'),
  CarSkin(id: 'violet', name: 'ویولت شب', color: Color(0xFF8B5CF6), stripe: Color(0xFFF5D0FE), style: 'gt', spriteSlug: 'convertible', reqMedals: 0, desc: 'ثبات بالا در دریفت‌های طولانی.'),
  CarSkin(id: 'carbon', name: 'کربن مخفی', color: Color(0xFF334155), stripe: Color(0xFFFF4500), style: 'gt', spriteSlug: 'muscle-car', reqMedals: 0, desc: 'بدنه کربن مات با رگه‌های نارنجی آتشین.'),
  CarSkin(id: 'gold', name: 'تاج طلا', color: Color(0xFFFBBF24), stripe: Colors.white, style: 'gt', spriteSlug: 'classic-car', reqMedals: 0, desc: 'مدل افسانه‌ای قهرمانان.'),
  CarSkin(id: 'cyan_pulse', name: 'پالس نئون', color: Color(0xFF06B6D4), stripe: Color(0xFFCFFAFE), style: 'gt', spriteSlug: 'electric-car', reqMedals: 0, desc: 'طراحی سایبرپانک با خطوط نئونی فیروزه‌ای.'),
  CarSkin(id: 'rose_fury', name: 'خشم رز', color: Color(0xFFF43F5E), stripe: Color(0xFFFFE4E6), style: 'gt', spriteSlug: 'suv', reqMedals: 0, desc: 'شتاب‌گیری سریع و چسبندگی فوق‌العاده در پیچ.'),
  CarSkin(id: 'snow_ghost', name: 'شبح سفید', color: Color(0xFFF8FAFC), stripe: Color(0xFF7C3AED), style: 'gt', spriteSlug: 'pickup-truck', reqMedals: 0, desc: 'بدنه سفید صدفی با خط مسابقه‌ای بنفش کلاب.'),
  CarSkin(id: 'desert_fox', name: 'روباه صحرا', color: Color(0xFFD97706), stripe: Color(0xFFFEF3C7), style: 'rally', spriteSlug: 'off-road-4x4', reqMedals: 0, desc: 'رالی تقویت‌شده برای مسیرهای سخت و خاکی.'),
  CarSkin(id: 'obsidian_gt', name: 'ابسیدین نایت', color: Color(0xFF18181B), stripe: Color(0xFF00E5FF), style: 'gt', spriteSlug: 'monster-truck', reqMedals: 0, desc: 'مشکی متالیک با رگه‌های الکتریکی یخی.'),
];

const List<TrailSkin> kTrailSkins = [
  TrailSkin(id: 'smoke', name: 'دود کلاسیک', color: Color(0x73E2E8F0), reqMedals: 0),
  TrailSkin(id: 'ember', name: 'جرقه آتش', color: Color(0xADFB923C), reqMedals: 0),
  TrailSkin(id: 'cyan', name: 'رد لیزر آبی', color: Color(0xAD38BDF8), reqMedals: 0),
  TrailSkin(id: 'emerald', name: 'رد نئون سبز', color: Color(0xAD34D399), reqMedals: 0),
  TrailSkin(id: 'violet', name: 'پلاسمای بنفش', color: Color(0xADC084FC), reqMedals: 0),
  TrailSkin(id: 'gold', name: 'گرد طلا', color: Color(0xBFFBBF24), reqMedals: 0),
];

const List<TrackConfig> kCampaignStages = [
  TrackConfig(id: 'stage_1', title: 'بلوار نئون', env: 'street', seed: 1011, complexity: 0.22, roadWidth: 156),
  TrackConfig(id: 'stage_2', title: 'تقاطع مرکزی', env: 'street', seed: 2044, complexity: 0.30, roadWidth: 148),
  TrackConfig(id: 'stage_3', title: 'تور شبانه شهر', env: 'street', seed: 3099, complexity: 0.38, roadWidth: 142),
  TrackConfig(id: 'stage_4', title: 'دره خاکی', env: 'dirt', seed: 4120, complexity: 0.26, roadWidth: 158),
  TrackConfig(id: 'stage_5', title: 'رالی کوهستان', env: 'dirt', seed: 5288, complexity: 0.34, roadWidth: 150),
  TrackConfig(id: 'stage_6', title: 'تپه‌های سرخ', env: 'dirt', seed: 6391, complexity: 0.42, roadWidth: 144),
  TrackConfig(id: 'stage_7', title: 'پیست آئورا', env: 'track', seed: 7415, complexity: 0.30, roadWidth: 152),
  TrackConfig(id: 'stage_8', title: 'گرندپری سرعت', env: 'track', seed: 8532, complexity: 0.39, roadWidth: 144),
  TrackConfig(id: 'stage_9', title: 'فینال قهرمانان', env: 'track', seed: 9677, complexity: 0.47, roadWidth: 138),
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

String dateStrOffset(int daysAgo) {
  final d = DateTime.now().subtract(Duration(days: daysAgo));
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
  final dt = DateTime.now().subtract(Duration(days: daysAgo));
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
  final weekIdx = DateTime.now().difference(DateTime(2026, 1, 1)).inDays ~/ 7;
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
  TrackConfig(id: 'drift_arena', title: 'دریفت مارپیچ', env: 'dirt', seed: 7741, complexity: 0.48, roadWidth: 148),
  TrackConfig(id: 'always_gp', title: 'گرندپری کلاب', env: 'track', seed: 8821, complexity: 0.28, roadWidth: 162),
  TrackConfig(id: 'always_neon', title: 'شب‌های نئون', env: 'street', seed: 9913, complexity: 0.39, roadWidth: 144),
];

String formatTime(int ms) {
  final mins = ms ~/ 60000;
  final secs = (ms % 60000) ~/ 1000;
  final cs = (ms % 1000) ~/ 10;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}
