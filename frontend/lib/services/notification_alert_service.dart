import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../config/api_config.dart';
import '../screens/notifications/notification_state.dart';

/// Turns the app's own notifications (EMI reminders, chit dues, admin
/// messages — the rows behind the bell icon) into phone notifications,
/// without any backend changes.
///
/// The backend only saves notifications to the database; it never sends
/// them to Firebase. So the app checks for new ones itself:
/// - App open: every [_foregroundInterval] and whenever it is resumed.
/// - App in background or closed: an Android WorkManager job about every
///   15 minutes (the shortest period Android allows).
///
/// Each notification is shown once: the ids already shown are remembered
/// per user on the device.
class NotificationAlertService with WidgetsBindingObserver {
  NotificationAlertService._();
  static final NotificationAlertService instance = NotificationAlertService._();

  static const Duration _foregroundInterval = Duration(seconds: 60);
  static const String _taskName = 'rr_groups_notification_check';

  /// Must match the channel created in PushNotificationService and the
  /// `default_notification_channel_id` in AndroidManifest.xml.
  static const String channelId = 'rr_groups_default';
  static const String _channelName = 'RR Groups notifications';

  /// Unread notifications older than this are treated as already seen, so
  /// the first check after install doesn't flood the phone with old ones.
  static const Duration _maxAge = Duration(days: 3);

  /// Never show more than this many at once; the rest are summarised.
  static const int _maxPerCheck = 5;

  /// Set to true once this isolate's local notifications plugin is ready.
  /// The main isolate sets it from PushNotificationService (which also
  /// registers the tap handler); the background isolate initialises its own.
  static bool localReady = false;

  Timer? _timer;
  bool _started = false;
  bool _checking = false;

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Call once at startup.
  static Future<void> initializeBackground() async {
    if (!isSupported) return;
    try {
      await Workmanager().initialize(notificationAlertDispatcher);
    } catch (e) {
      debugPrint('Notification background init failed: $e');
    }
  }

  /// Call after sign-in / session restore.
  Future<void> start() async {
    if (!isSupported) return;
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _restartTimer();
    unawaited(checkNow());
    try {
      await Workmanager().registerPeriodicTask(
        _taskName,
        _taskName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      debugPrint('Notification background schedule failed: $e');
    }
  }

  /// Call on logout.
  Future<void> stop() async {
    if (!isSupported) return;
    _timer?.cancel();
    _timer = null;
    if (_started) {
      _started = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    try {
      await Workmanager().cancelByUniqueName(_taskName);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _restartTimer();
      unawaited(checkNow());
    } else if (state == AppLifecycleState.paused) {
      // The background job takes over while the app isn't visible.
      _timer?.cancel();
      _timer = null;
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_foregroundInterval, (_) => checkNow());
  }

  /// Checks once from the main isolate. Returns how many were shown.
  Future<int> checkNow() async {
    if (_checking) return 0;
    _checking = true;
    try {
      final shown = await runCheck();
      // Keep the bell badge in step with what just popped up.
      if (shown > 0) NotificationState.instance.refreshUnreadCount();
      return shown;
    } finally {
      _checking = false;
    }
  }

  /// The check itself. Safe to run in the background isolate: it reads the
  /// signed-in session straight from secure storage, where SessionService /
  /// AuthApiService keep it, and does nothing when nobody is signed in.
  static Future<int> runCheck() async {
    try {
      const storage = FlutterSecureStorage();
      final authToken = await storage.read(key: 'auth_token');
      final rawProfile = await storage.read(key: 'auth_profile');
      if (authToken == null || authToken.isEmpty || rawProfile == null) {
        return 0;
      }
      final profile = jsonDecode(rawProfile) as Map<String, dynamic>;
      final userId = (profile['id'] ?? '').toString().trim();
      if (userId.isEmpty) return 0;

      final uri = Uri.parse('${ApiConfig.normalizedBaseUrl}/rest.php').replace(
        queryParameters: {
          'table': 'notifications',
          'user_id': 'eq.$userId',
          'read': 'eq.0',
          'order': 'created_at.desc',
          'limit': '30',
        },
      );
      final res = await http
          .get(uri, headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $authToken',
          })
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return 0;
      final decoded = jsonDecode(res.body);
      final rows = decoded is List
          ? decoded
          : (decoded is Map && decoded['data'] is List ? decoded['data'] : []);

      final prefs = await SharedPreferences.getInstance();
      // The other isolate may have written since this one cached prefs.
      await prefs.reload();
      final seenKey = 'notif_alert_seen_$userId';
      final seen = (prefs.getStringList(seenKey) ?? const <String>[]).toSet();

      final now = DateTime.now();
      final fresh = <Map<String, dynamic>>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final id = (row['id'] ?? '').toString();
        if (id.isEmpty || seen.contains(id)) continue;
        seen.add(id);
        final created = DateTime.tryParse((row['created_at'] ?? '').toString());
        if (created != null && now.difference(created) > _maxAge) continue;
        fresh.add(Map<String, dynamic>.from(row));
      }

      // Keep the list from growing forever; newest ids are the ones that
      // matter because the API returns newest first.
      final trimmed = seen.toList();
      if (trimmed.length > 300) trimmed.removeRange(0, trimmed.length - 300);
      await prefs.setStringList(seenKey, trimmed);

      if (fresh.isEmpty) return 0;
      await _ensureLocalReady();

      for (final row in fresh.take(_maxPerCheck)) {
        final id = row['id'].toString();
        await FlutterLocalNotificationsPlugin().show(
          // Same notification → same id, so a double check replaces rather
          // than duplicates it.
          id: id.hashCode & 0x7fffffff,
          title: (row['title'] ?? 'RR Groups').toString(),
          body: (row['message'] ?? '').toString(),
          notificationDetails: _details,
          payload: 'notifications',
        );
      }
      final extra = fresh.length - _maxPerCheck;
      if (extra > 0) {
        await FlutterLocalNotificationsPlugin().show(
          id: 0x5252,
          title: 'RR Groups',
          body: '$extra more new notification${extra == 1 ? '' : 's'}',
          notificationDetails: _details,
          payload: 'notifications',
        );
      }
      return fresh.length;
    } catch (e) {
      debugPrint('Notification check failed: $e');
      return 0;
    }
  }

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      _channelName,
      channelDescription: 'Payment reminders, updates and announcements',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@drawable/ic_notification',
    ),
  );

  static Future<void> _ensureLocalReady() async {
    if (localReady) return;
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
      ),
    );
    await plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          channelId,
          _channelName,
          description: 'Payment reminders, updates and announcements',
          importance: Importance.high,
        ));
    localReady = true;
  }
}

/// Entry point for the Android background job. Runs in its own isolate.
@pragma('vm:entry-point')
void notificationAlertDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    await NotificationAlertService.runCheck();
    return true;
  });
}
