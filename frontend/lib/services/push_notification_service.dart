import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../routes/app_routes.dart';
import '../screens/notifications/notification_state.dart';
import '../theme/glass_toast.dart';
import 'method_override_http.dart';
import 'notification_alert_service.dart';
import 'session_service.dart';

/// Firebase Cloud Messaging (FCM) push notifications — app side only.
///
/// What it does:
/// - Asks for notification permission (Android 13+).
/// - Gets this device's FCM token and saves it to the existing
///   `push_subscriptions` table, so a server can target this user later.
/// - Subscribes to topics so pushes can be sent from the Firebase Console
///   with no backend code: `all` (every install) and `role_<role>`
///   (e.g. `role_customer`, `role_agent`, `role_admin`, `role_owner`).
/// - Shows a heads-up notification when a push arrives while the app is
///   open (Android does this itself when the app is in the background).
/// - Opens the Notifications screen when a push is tapped.
///
/// Only Android is configured (android/app/google-services.json). On iOS and
/// web every method is a no-op until Firebase is set up there too.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  /// Must match `default_notification_channel_id` in AndroidManifest.xml.
  static const _channel = AndroidNotificationChannel(
    'rr_groups_default',
    'RR Groups notifications',
    description: 'Payment reminders, updates and announcements',
    importance: Importance.high,
  );

  static const String allTopic = 'all';

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  bool _ready = false; // Firebase (FCM) is set up
  bool _localReady = false; // local notifications are set up
  bool _openPending = false;
  String? _token;
  String? _subscribedRoleTopic;
  StreamSubscription<String>? _tokenRefreshSub;

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Call once at startup, before runApp. Never throws: push is a bonus and
  /// must not keep the app from starting.
  Future<void> initialize() async {
    if (!isSupported || _ready || _localReady) return;

    // Local notifications first, on their own: the in-app notification
    // checker (NotificationAlertService) needs them even if Firebase fails.
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_notification'),
        ),
        onDidReceiveNotificationResponse: (_) => _openNotifications(),
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_channel);
      NotificationAlertService.localReady = true;
      _localReady = true;

      // App was closed and launched by tapping one of our notifications.
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _openPending = true;
    } catch (e) {
      debugPrint('Local notifications init failed: $e');
    }
    await NotificationAlertService.initializeBackground();

    try {
      await Firebase.initializeApp();

      // App open: FCM does not show the notification itself, so we do.
      FirebaseMessaging.onMessage.listen(_showForeground);

      // App in background, user taps the notification.
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _openNotifications());

      // App was closed and launched by tapping a notification. The splash
      // screen is still up, so remember it and let the splash route there.
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _openPending = true;

      _ready = true;
    } catch (e) {
      debugPrint('Push init failed: $e');
    }
  }

  /// True once if the app was launched by tapping a push. The splash screen
  /// calls this to open the Notifications screen after the dashboard.
  bool takePendingOpen() {
    final pending = _openPending;
    _openPending = false;
    return pending;
  }

  /// Call after sign-in and after a saved session is restored. Asks for
  /// permission, saves the token and subscribes to the topics.
  Future<void> onSignedIn() async {
    if (!isSupported) return;
    final user = SessionService.instance.currentUser;
    if (user == null) return;

    // Android 13+ needs the user's OK before any notification shows.
    try {
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}

    // Show the app's own notifications (the bell icon's) on the phone.
    await NotificationAlertService.instance.start();

    if (!_ready) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      // The classic FCM registration token: it is what the Firebase Console's
      // "Send test message" and the HTTP v1 send API (`message.token`) take.
      // register()/onRegistered give a Firebase Installation ID for the newer
      // direct-send API instead, which those don't accept yet.
      // ignore: deprecated_member_use
      _token = await messaging.getToken();
      // Paste this into Firebase Console → Messaging → "Send test message".
      if (kDebugMode) debugPrint('FCM token: $_token');
      if (_token != null) await _saveToken(_token!);

      // ignore: deprecated_member_use
      _tokenRefreshSub ??= messaging.onTokenRefresh.listen((token) {
        _token = token;
        if (SessionService.instance.currentUser != null) _saveToken(token);
      });

      await messaging.subscribeToTopic(allTopic);
      final roleTopic = 'role_${user.role.name}';
      if (_subscribedRoleTopic != null && _subscribedRoleTopic != roleTopic) {
        await messaging.unsubscribeFromTopic(_subscribedRoleTopic!);
      }
      await messaging.subscribeToTopic(roleTopic);
      _subscribedRoleTopic = roleTopic;
    } catch (e) {
      debugPrint('Push sign-in setup failed: $e');
    }
  }

  /// Call just before the session is cleared, while [authToken] is still
  /// valid. Removes this device from the signed-out user and leaves their
  /// role topic, so the next person on this phone doesn't get their pushes.
  Future<void> onSignedOut(String? authToken) async {
    if (!isSupported) return;
    await NotificationAlertService.instance.stop();
    if (!_ready) return;
    try {
      final roleTopic = _subscribedRoleTopic;
      _subscribedRoleTopic = null;
      if (roleTopic != null) {
        await FirebaseMessaging.instance.unsubscribeFromTopic(roleTopic);
      }
      final token = _token;
      if (token != null && authToken != null && authToken.isNotEmpty) {
        await postWithMethodOverride(
          _restUri({'table': 'push_subscriptions', 'endpoint': 'eq.$token'}),
          method: 'DELETE',
          headers: _headers(authToken),
        );
      }
    } catch (e) {
      debugPrint('Push sign-out cleanup failed: $e');
    }
  }

  /// This device's FCM token — handy for "Send test message" in the
  /// Firebase Console.
  String? get token => _token;

  // ---------------------------------------------------------------------------

  Future<void> _saveToken(String token) async {
    final user = SessionService.instance.currentUser;
    final authToken = SessionService.instance.token;
    if (user == null || authToken == null || authToken.isEmpty) return;
    // Upsert on the unique `endpoint` column: the same phone signing in as
    // someone else moves the token to the new user instead of duplicating.
    await http.post(
      _restUri({'table': 'push_subscriptions', 'upsert': '1'}),
      headers: _headers(authToken),
      body: jsonEncode({'user_id': user.userId, 'endpoint': token}),
    );
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final n = message.notification;
    final title = n?.title ?? message.data['title']?.toString();
    final body = n?.body ?? message.data['body']?.toString();
    if (title == null && body == null) return;

    await _local.show(
      id: message.hashCode,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_notification',
        ),
      ),
    );
    // Keep the bell badge in step if the push matches an in-app notification.
    NotificationState.instance.refreshUnreadCount();
  }

  void _openNotifications() {
    if (SessionService.instance.currentUser == null) return;
    ToastService.navigatorKey.currentState
        ?.pushNamed(AppRoutes.notifications);
  }

  static Uri _restUri(Map<String, String> query) =>
      Uri.parse('${ApiConfig.normalizedBaseUrl}/rest.php')
          .replace(queryParameters: query);

  static Map<String, String> _headers(String authToken) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $authToken',
      };
}
