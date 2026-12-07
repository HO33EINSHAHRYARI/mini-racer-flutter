import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'api_service.dart';

const String _kCheckAdminNotifTask = 'ir.apexrush.game.check_admin_notifications';
const String _kLastNotifiedAnnIdKey = 'mr_last_notified_ann_id';

@pragma('vm:entry-point')
void notificationWorkerCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      await NotificationService.checkAdminNotificationsInBackground();
    } catch (_) {}
    return true;
  });
}

/// Self-contained local notification manager that surfaces admin-sent announcements
/// as real Android system notifications without any external push service.
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const AndroidNotificationDetails _androidChannelDetails = AndroidNotificationDetails(
    'apex_rush_admin_notices',
    'اطلاعیه‌های مدیریت',
    channelDescription: 'اعلان‌های ارسالی از پنل مدیریت بازی',
    importance: Importance.high,
    priority: Priority.high,
    icon: '@mipmap/ic_launcher',
  );

  static Future<void> _ensurePluginInit() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(const InitializationSettings(android: androidInit));
  }

  /// Initializes local notifications, requests Android 13+ permission,
  /// and registers a periodic background check for new admin notifications.
  static Future<void> init() async {
    if (kIsWeb || _initialized) return;
    _initialized = true;
    try {
      await _ensurePluginInit();
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
      await Workmanager().initialize(notificationWorkerCallbackDispatcher);
      await Workmanager().registerPeriodicTask(
        _kCheckAdminNotifTask,
        _kCheckAdminNotifTask,
        frequency: const Duration(minutes: 30),
        initialDelay: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (_) {}
  }

  /// Records the baseline announcement ID on first run so old announcements
  /// don't trigger notifications, and shows a system notification only when a
  /// new admin announcement arrives.
  static Future<void> processAnnouncements(
    List<AppAnnouncement> announcements, {
    bool showSystemNotification = false,
  }) async {
    if (kIsWeb || announcements.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final maxId = announcements.map((a) => a.id).reduce((a, b) => a > b ? a : b);
      final lastNotifiedId = prefs.getInt(_kLastNotifiedAnnIdKey);
      if (lastNotifiedId == null) {
        // First time: set baseline to current maxId without spamming old notices.
        await prefs.setInt(_kLastNotifiedAnnIdKey, maxId);
        return;
      }
      if (maxId <= lastNotifiedId) return;

      final newest = announcements.where((a) => a.id > lastNotifiedId).toList()
        ..sort((a, b) => b.id.compareTo(a.id));
      await prefs.setInt(_kLastNotifiedAnnIdKey, maxId);

      if (showSystemNotification && newest.isNotEmpty) {
        await _ensurePluginInit();
        final top = newest.first;
        await _plugin.show(
          3000 + (top.id % 1000),
          top.title.isNotEmpty ? top.title : 'اطلاعیه جدید Apex Rush',
          top.body.isNotEmpty ? top.body : 'یک پیام جدید از مدیریت بازی دارید.',
          const NotificationDetails(android: _androidChannelDetails),
        );
      }
    } catch (_) {}
  }

  /// Runs inside WorkManager isolate: fetches app config announcements and notifies if admin posted a new one.
  static Future<void> checkAdminNotificationsInBackground() async {
    final res = await ApiService.getAppConfig();
    if (res == null || res.announcements.isEmpty) return;
    await processAnnouncements(res.announcements, showSystemNotification: true);
  }
}
