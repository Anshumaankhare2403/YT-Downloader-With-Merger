import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/update_config.dart';

abstract class NotificationAdapter {
  Future<void> initialize({
    required void Function(String? payload) onSelectNotification,
  });
  Future<bool> requestPermission();
  Future<bool> launchedFromUpdateNotification();
  Future<void> showUpdateNotification({
    required int id,
    required String channelId,
    required String channelName,
    required String channelDescription,
    required String title,
    required String body,
    required String actionId,
    required String actionTitle,
    required String payload,
  });
}

class FlutterLocalNotificationAdapter implements NotificationAdapter {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  @override
  Future<void> initialize({
    required void Function(String? payload) onSelectNotification,
  }) async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload == UpdateConfig.notificationPayloadOpenUpdate ||
            response.actionId == UpdateConfig.notificationActionUpdateId) {
          onSelectNotification(response.payload);
        }
      },
    );
  }

  @override
  Future<bool> requestPermission() async {
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl == null) return true;
    final granted = await androidImpl.requestNotificationsPermission();
    return granted ?? true;
  }

  @override
  Future<bool> launchedFromUpdateNotification() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return false;
    final resp = details.notificationResponse;
    return resp?.payload == UpdateConfig.notificationPayloadOpenUpdate ||
        resp?.actionId == UpdateConfig.notificationActionUpdateId;
  }

  @override
  Future<void> showUpdateNotification({
    required int id,
    required String channelId,
    required String channelName,
    required String channelDescription,
    required String title,
    required String body,
    required String actionId,
    required String actionTitle,
    required String payload,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      styleInformation: BigTextStyleInformation(body),
      actions: [
        AndroidNotificationAction(
          actionId,
          actionTitle,
          showsUserInterface: true,
        ),
      ],
    );

    await _plugin.show(
      id,
      title,
      body,
      NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }
}

class NotificationService {
  final NotificationAdapter _adapter;
  final Future<SharedPreferences> Function() _getPrefs;

  bool _initialized = false;
  bool _pendingOpenFromColdLaunch = false;
  VoidCallback? _onOpenUpdateScreen;

  NotificationService({
    NotificationAdapter? adapter,
    Future<SharedPreferences> Function()? prefsProvider,
  })  : _adapter = adapter ?? FlutterLocalNotificationAdapter(),
        _getPrefs = prefsProvider ?? SharedPreferences.getInstance;

  bool get pendingOpenFromColdLaunch => _pendingOpenFromColdLaunch;

  void setOnOpenUpdateScreen(VoidCallback? callback) {
    _onOpenUpdateScreen = callback;
  }

  void clearPendingColdLaunch() {
    _pendingOpenFromColdLaunch = false;
  }

  Future<void> initialize({VoidCallback? onOpenUpdateScreen}) async {
    if (onOpenUpdateScreen != null) {
      _onOpenUpdateScreen = onOpenUpdateScreen;
    }
    if (_initialized) return;

    await _adapter.initialize(
      onSelectNotification: (_) => _onOpenUpdateScreen?.call(),
    );
    _pendingOpenFromColdLaunch =
        await _adapter.launchedFromUpdateNotification();
    _initialized = true;
  }

  Future<bool> notifyUpdateAvailable({
    required String latestVersion,
    bool forceNotify = false,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final prefs = await _getPrefs();
    final lastNotified = prefs.getString(UpdateConfig.prefLastNotifiedVersion);
    if (!forceNotify && lastNotified == latestVersion) {
      return false;
    }

    final permissionGranted = await _adapter.requestPermission();
    if (!permissionGranted) {
      return false;
    }

    await _adapter.showUpdateNotification(
      id: UpdateConfig.updateNotificationId,
      channelId: UpdateConfig.notificationChannelId,
      channelName: UpdateConfig.notificationChannelName,
      channelDescription: UpdateConfig.notificationChannelDescription,
      title: 'New Application Update Available!',
      body:
          'Version v$latestVersion is available. Update now to enjoy the latest features, improvements and bug fixes.',
      actionId: UpdateConfig.notificationActionUpdateId,
      actionTitle: 'Update Now',
      payload: UpdateConfig.notificationPayloadOpenUpdate,
    );

    await prefs.setString(UpdateConfig.prefLastNotifiedVersion, latestVersion);
    return true;
  }
}
