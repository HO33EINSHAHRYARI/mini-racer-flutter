import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'api_service.dart';

const String _kCheckAdminNotifTask = 'ir.apexrush.game.check_admin_notifications';
const String _kLastNotifiedPushIdKey = 'mr_last_notified_push_id';

@pragma('vm:entry-point')
void notificationWorkerCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      await NotificationService.checkAdminPushInBackground();
    } catch (_) {}
    return true;
  });
}

/// Self-contained local notification manager that handles dedicated admin push notices
/// (`push_notice`) separately from regular in-app announcements.
class NotificationService {
  /// Feature flag: keep disabled until ready to enable admin push notifications.
  static const bool enabled = false;

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const AndroidNotificationDetails _androidChannelDetails = AndroidNotificationDetails(
    'apex_rush_admin_notices',
    'اعلان‌های مدیریت',
    channelDescription: 'اعلان‌های ارسالی مستقیم از پنل مدیریت بازی',
    importance: Importance.high,
    priority: Priority.high,
    icon: '@mipmap/ic_launcher',
  );

  static Future<void> _ensurePluginInit() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(const InitializationSettings(android: androidInit));
  }

  /// Initializes local notifications, requests Android 13+ permission,
  /// and registers a periodic background check for dedicated admin push notices.
  static Future<void> init() async {
    if (!enabled || kIsWeb || _initialized) return;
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

  /// Processes a dedicated `push_notice` from the admin panel (completely separate from
  /// regular in-app announcements) and shows an Android notification if it is new.
  static Future<void> processPushNotice(
    AppPushNotice? notice, {
    bool showSystemNotification = false,
  }) async {
    if (!enabled || kIsWeb || notice == null || notice.id <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastId = prefs.getInt(_kLastNotifiedPushIdKey) ?? 0;
      if (notice.id <= lastId) return;

      await prefs.setInt(_kLastNotifiedPushIdKey, notice.id);
      if (showSystemNotification) {
        await _ensurePluginInit();
        await _plugin.show(
          4000 + (notice.id % 1000),
          notice.title.isNotEmpty ? notice.title : 'پیام جدید Apex Rush',
          notice.body.isNotEmpty ? notice.body : 'یک اعلان جدید از مدیریت بازی دارید.',
          const NotificationDetails(android: _androidChannelDetails),
        );
      }
    } catch (_) {}
  }

  /// Runs inside WorkManager isolate: checks `get_app_config` for a new admin `push_notice`.
  static Future<void> checkAdminPushInBackground() async {
    if (!enabled) return;
    final res = await ApiService.getAppConfig();
    if (res == null) return;
    await processPushNotice(res.config.pushNotice, showSystemNotification: true);
  }
}
