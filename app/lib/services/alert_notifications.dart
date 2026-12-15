import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart' show FlutterForegroundTask;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Loud, full-screen alerts that reach the user even when another app is open
/// or the screen is locked.
///
/// Two things happen for every fall or SOS:
///  1. A high-priority notification pops up at the top of the screen (and,
///     with the screen locked, opens as a full-screen alert).
///  2. Vigil itself jumps to the front, so the same alert screen as inside the
///     app is shown. This needs the "Display over other apps" permission.
///
/// The siren and vibration come from AlarmService, so the notifications
/// themselves are silent.
class AlertNotifications {
  AlertNotifications._();

  static final AlertNotifications instance = AlertNotifications._();

  /// Notification id for "you may have fallen" on this phone.
  static const ownFallId = 1;

  /// Notification id for an alert from someone in the circle.
  static int idFor(String alertId) => 1000 + (alertId.hashCode & 0xFFFFFF);

  /// Notification id for news about one helper ("Ali is on the way").
  static int helperIdFor(String alertId, String helperUid) =>
      30000000 + ('$alertId/$helperUid'.hashCode & 0xFFFFFF);

  /// iPhone alarm sound for alerts (ios/Runner/vigil_alarm.wav, up to 30 s).
  /// If the file is not in the app, iOS plays its normal sound instead.
  static const iosAlarmSound = 'vigil_alarm.wav';

  static const _alertChannel = AndroidNotificationChannel(
    'vigil_alerts',
    'Fall and SOS alerts',
    description: 'Pops up over everything when you or someone in your circle needs help',
    importance: Importance.max,
    playSound: false, // Vigil plays its own siren
    enableVibration: false,
  );

  static const _updateChannel = AndroidNotificationChannel(
    'vigil_updates',
    'Alert updates',
    description: 'For example when someone marks themselves as safe',
    importance: Importance.high,
  );

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final Set<int> _open = {};
  bool _ready = false;

  /// Called with the alert's path when the user taps a notification.
  void Function(String alertPath)? onTap;

  bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  bool get _android => !kIsWeb && Platform.isAndroid;

  Future<void> init() async {
    if (!_supported || _ready) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(requestAlertPermission: true, requestSoundPermission: true),
        ),
        onDidReceiveNotificationResponse: (response) {
          final path = response.payload;
          if (path != null && path.isNotEmpty) onTap?.call(path);
        },
      );
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_alertChannel);
      await android?.createNotificationChannel(_updateChannel);
      await android?.requestNotificationsPermission();
      _ready = true;
    } catch (e) {
      debugPrint('Notifications could not start: $e');
    }
  }

  /// Shows a pop-up alert and brings Vigil to the front.
  Future<void> showAlert({required int id, required String title, required String body, String? payload}) async {
    if (!_supported) return;
    await init();
    _open.add(id);
    _bringToFront();
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _alertChannel.id,
            _alertChannel.name,
            channelDescription: _alertChannel.description,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            fullScreenIntent: true,
            ongoing: true,
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            visibility: NotificationVisibility.public,
          ),
          // iPhone: apps cannot open themselves or play a siren from the background,
          // so the notification itself carries a 30 s alarm and breaks through Focus.
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentList: true,
            presentSound: true,
            sound: iosAlarmSound,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Alert notification failed: $e');
    }
  }

  /// Replaces an alert with a calm update, e.g. "Ali is safe".
  Future<void> showUpdate({required int id, required String title, required String body, String? payload}) async {
    if (!_supported) return;
    await init();
    _close(id);
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _updateChannel.id,
            _updateChannel.name,
            channelDescription: _updateChannel.description,
            importance: Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.public,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentList: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.active,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Update notification failed: $e');
    }
  }

  /// Brings Vigil to the front (and turns the screen on) without showing it
  /// above the lock screen, e.g. to show that someone is safe again.
  void bringToFront() {
    if (!_android) return; // iPhone apps cannot open themselves; the notification does it

    try {
      FlutterForegroundTask.wakeUpScreen();
    } catch (e) {
      debugPrint('Waking the screen failed: $e');
    }
    _launchIfHidden();
  }

  /// Removes a notification.
  Future<void> cancel(int id) async {
    if (!_supported) return;
    _close(id);
    try {
      await _plugin.cancel(id: id);
    } catch (e) {
      debugPrint('Removing notification failed: $e');
    }
  }

  /// Whether Vigil may jump in front of other apps.
  Future<bool> canOpenOverOtherApps() async {
    if (!_android) return true;
    try {
      return await FlutterForegroundTask.canDrawOverlays;
    } catch (_) {
      return true;
    }
  }

  /// Opens the Android page where the user allows "Display over other apps".
  Future<void> openOverOtherAppsSettings() async {
    if (!_android) return;
    try {
      await FlutterForegroundTask.openSystemAlertWindowSettings();
    } catch (e) {
      debugPrint('Could not open the overlay setting: $e');
    }
  }

  void _close(int id) {
    _open.remove(id);
    if (_open.isEmpty && _android) {
      // No alert left: the app should not show above the lock screen any more.
      try {
        FlutterForegroundTask.setOnLockScreenVisibility(false);
      } catch (_) {}
    }
  }

  void _bringToFront() {
    if (!_android) return;
    try {
      // Only while an alert is open: shows Vigil above the lock screen and turns the screen on.
      FlutterForegroundTask.setOnLockScreenVisibility(true);
      FlutterForegroundTask.wakeUpScreen();
    } catch (e) {
      debugPrint('Waking the screen failed: $e');
    }
    _launchIfHidden();
  }

  Future<void> _launchIfHidden() async {
    try {
      if (await FlutterForegroundTask.isAppOnForeground) return;
      if (await FlutterForegroundTask.canDrawOverlays) {
        FlutterForegroundTask.launchApp();
      }
    } catch (e) {
      debugPrint('Bringing Vigil to the front failed: $e');
    }
  }
}
