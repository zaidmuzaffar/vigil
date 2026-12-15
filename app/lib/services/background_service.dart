import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Keeps Vigil running when the user leaves the app (home button, screen off).
///
/// Android only lets an app use GPS and motion sensors in the background while
/// it shows a permanent notification ("foreground service"). This class starts
/// that service; the fall detector, location sharing and alert listener keep
/// running in the normal app code. Alerts themselves are shown by
/// AlertNotifications.
///
/// Limitation: if the user swipes Vigil away from the recent apps list, Android
/// stops the app. Covering that needs push notifications from a server.
class BackgroundService {
  BackgroundService._();

  static final BackgroundService instance = BackgroundService._();

  static const _title = 'Vigil is protecting you';
  static const _text = 'Fall detection and location sharing are on';

  bool _initialized = false;

  bool get _supported => !kIsWeb && Platform.isAndroid;

  void _init() {
    if (_initialized) return;
    _initialized = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'vigil_protection',
        channelName: 'Vigil protection',
        channelDescription: 'Shown while Vigil watches for falls and shares your location',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true, // keeps the processor awake so sensors keep reporting
        allowWifiLock: true,
      ),
    );
  }

  /// Starts the background service (safe to call more than once).
  Future<void> start() async {
    if (!_supported) return;
    try {
      _init();
      final permission = await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        // Asks once; without it some phones stop the app after a while.
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
      if (await FlutterForegroundTask.isRunningService) return;
      await FlutterForegroundTask.startService(
        serviceId: 256,
        serviceTypes: [ForegroundServiceTypes.location],
        notificationTitle: _title,
        notificationText: _text,
        callback: startVigilServiceCallback,
      );
    } catch (e) {
      debugPrint('Background service failed to start: $e');
    }
  }

  Future<void> stop() async {
    if (!_supported) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('Background service failed to stop: $e');
    }
  }
}

/// Entry point the service starts. Vigil's real work happens in the main app,
/// so the handler itself does nothing.
@pragma('vm:entry-point')
void startVigilServiceCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
