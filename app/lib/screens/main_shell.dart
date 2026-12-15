import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../app_navigator.dart';
import '../services/alert_notifications.dart';
import '../services/alert_service.dart';
import '../services/background_service.dart';
import '../state/app_settings.dart';
import '../services/fall_detector.dart';
import '../services/location_service.dart';
import '../theme.dart';
import 'fall_detected_screen.dart';
import 'activity_tab.dart';
import 'alert_opener.dart';
import 'home_tab.dart';
import 'map_tab.dart';
import 'settings_tab.dart';

/// The app's main frame: four tabs with a bottom navigation bar.
/// Location sharing runs while this frame is open.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {

  static bool _fallScreenOpen = false;
  static bool _askedOverlay = false;

  StreamSubscription<Map<String, MemberLocation>>? _batterySub;

  // iPhone: alerts whose notification is repeated until the user opens Vigil.
  final Map<String, Timer> _repeats = {};
  final Set<String> _lowBatteryWarned = {};

  @override
  void initState() {
    super.initState();
    unawaited(_startServices());
  }

  Future<void> _startServices() async {
    FallDetector.instance.start(onFall: _openFallScreen);
    AlertService.instance.listen(_openIncomingAlert, onResolved: _alertResolved, onHelper: _helperNews);
    AlertNotifications.instance.onTap = openAlertByPath;
    await AlertNotifications.instance.init();
    _watchBatteries();
    // Location first: Android only allows the background service after location permission.
    await LocationService.instance.start();
    appSettings.addListener(_syncBackground);
    await _syncBackground();
    await _askOverlayPermission();
  }

  /// Tells the user once when someone's phone is about to run out of battery,
  /// because then their location and fall alerts will stop.
  void _watchBatteries() {
    _batterySub = LocationService.instance.circleLocations().listen((locs) {
      for (final m in locs.values) {
        final fresh = m.updatedAt != null && DateTime.now().difference(m.updatedAt!) < const Duration(hours: 2);
        if (m.lowBattery && fresh) {
          if (_lowBatteryWarned.add(m.uid)) {
            unawaited(AlertNotifications.instance.showUpdate(
              id: 20000000 + (m.uid.hashCode & 0xFFFF),
              title: "${m.name}'s battery is low (${m.battery}%)",
              body: 'Their location and fall alerts will stop when the phone dies. Maybe remind them to charge it.',
            ));
          }
        } else if (m.charging || (m.battery ?? 0) > 20) {
          _lowBatteryWarned.remove(m.uid);
        }
      }
    }, onError: (Object e) => debugPrint('Battery watch failed: $e'));
  }

  /// Asks once per app start for "Display over other apps", which lets the
  /// alert screen open on top of whatever the user is doing.
  Future<void> _askOverlayPermission() async {
    if (_askedOverlay || !mounted) return;
    _askedOverlay = true;
    if (await AlertNotifications.instance.canOpenOverOtherApps()) return;
    if (!mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Show alerts over other apps'),
        content: const Text(
          'If you fall, or someone in your circle needs help, Vigil should open on top of '
          'whatever you are using. On the next page, find Vigil and turn on '
          '"Display over other apps".',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Open settings')),
        ],
      ),
    );
    if (open ?? false) await AlertNotifications.instance.openOverOtherAppsSettings();
  }

  /// Runs the background service while at least one protection feature is on.
  Future<void> _syncBackground() async {
    final needed = appSettings.fallDetection || appSettings.liveLocation;
    final permission = await Geolocator.checkPermission();
    final allowed = permission == LocationPermission.always || permission == LocationPermission.whileInUse;
    if (needed && allowed) {
      await BackgroundService.instance.start();
    } else {
      await BackgroundService.instance.stop();
    }
  }

  @override
  void dispose() {
    _batterySub?.cancel();
    for (final t in _repeats.values) {
      t.cancel();
    }
    _repeats.clear();
    appSettings.removeListener(_syncBackground);
    LocationService.instance.stop();
    FallDetector.instance.stop();
    AlertService.instance.stopListening();
    BackgroundService.instance.stop();
    super.dispose();
  }

  Future<void> _openFallScreen() async {
    final navigator = appNavigatorKey.currentState;
    if (navigator == null || _fallScreenOpen) return;
    _fallScreenOpen = true;
    unawaited(AlertNotifications.instance.showAlert(
      id: AlertNotifications.ownFallId,
      title: 'Possible fall detected',
      body: "Are you okay? Your circle will be alerted unless you tap I'm OK.",
    ));
    await navigator.push(MaterialPageRoute(builder: (_) => const FallDetectedScreen()));
    _fallScreenOpen = false;
    unawaited(AlertNotifications.instance.cancel(AlertNotifications.ownFallId));
  }

  Future<void> _openIncomingAlert(CircleAlert alert) async {
    final id = AlertNotifications.idFor(alert.ref.id);
    final title = alert.type == AlertType.fall ? '${alert.name} may have fallen' : '${alert.name} sent an SOS';
    final opening = openAlertScreen(alert);
    unawaited(AlertNotifications.instance.showAlert(
      id: id,
      title: title,
      body: 'Tap to see where they are and tell them you are coming.',
      payload: alert.ref.path,
    ));
    _repeatOnIphone(alert, id, title);
    if (!await opening) return;
    // Closed while the alert is still open: keep a quiet notification that opens it again.
    try {
      final latest = await alert.ref.get();
      if (latest.data()?['status'] == 'active') {
        unawaited(AlertNotifications.instance.showUpdate(
          id: id,
          title: title,
          body: 'The alert is still open. Tap to open it again.',
          payload: alert.ref.path,
        ));
      }
    } catch (_) {
      // Offline: the alert can still be opened from Home.
    }
  }

  /// iPhone only: Vigil cannot open itself or ring from the background, so
  /// the alarm notification is sent again every 20 s (up to 15 times) until
  /// the user opens the app, someone answers, or the alert ends.
  void _repeatOnIphone(CircleAlert alert, int id, String title) {
    if (kIsWeb || !Platform.isIOS) return;
    final key = alert.ref.path;
    _repeats.remove(key)?.cancel();
    var count = 0;
    _repeats[key] = Timer.periodic(const Duration(seconds: 20), (timer) async {
      count++;
      final open = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (open || count > 15) {
        timer.cancel();
        _repeats.remove(key);
        return;
      }
      try {
        final doc = await alert.ref.get();
        final latest = CircleAlert.fromDoc(doc);
        final myUid = FirebaseAuth.instance.currentUser?.uid;
        if (!latest.active || latest.helper(myUid) != null) {
          timer.cancel();
          _repeats.remove(key);
          return;
        }
        final coming = latest.helperNames;
        await AlertNotifications.instance.showAlert(
          id: id,
          title: title,
          body: coming.isEmpty
              ? 'Nobody has answered yet. Tap to see where they are.'
              : '${coming.join(', ')} ${coming.length == 1 ? 'is' : 'are'} on the way. Tap to see where they are.',
          payload: alert.ref.path,
        );
      } catch (_) {
        // Offline: try again next time.
      }
    });
  }

  void _stopRepeat(CircleAlert alert) => _repeats.remove(alert.ref.path)?.cancel();

  /// Someone said they are coming, or reached the person: tell the rest of the circle.
  void _helperNews(CircleAlert alert, AlertHelper helper, HelperEvent event) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    final mine = alert.uid == myUid; // the user is the one who needs help
    final String title;
    final String body;
    switch (event) {
      case HelperEvent.coming:
        title = mine ? '${helper.name} is coming to help you' : '${helper.name} is on the way to ${alert.name}';
        body = helper.distanceText == null ? 'They tapped "I\'m on my way".' : 'They are ${helper.distanceText}.';
      case HelperEvent.arrived:
        title = mine ? '${helper.name} has reached you' : '${helper.name} has reached ${alert.name}';
        body = mine ? 'Help is with you.' : 'They are with ${alert.name} now.';
    }
    unawaited(AlertNotifications.instance.showUpdate(
      id: AlertNotifications.helperIdFor(alert.ref.id, helper.uid),
      title: title,
      body: body,
      payload: mine ? null : alert.ref.path,
    ));
  }

  /// The alert ended: swap the alarm for a calm notification ("Ali is safe",
  /// or "Sara marked Ali as safe") and show the green "is safe" screen on top.
  void _alertResolved(CircleAlert alert) {
    _stopRepeat(alert);
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    final byMe = alert.resolvedByHelper && alert.resolvedByUid == myUid;
    final String body;
    if (byMe) {
      body = 'You marked them as safe. The alert is closed for everyone.';
    } else if (alert.resolvedByHelper) {
      body = '${alert.resolvedBy ?? 'Someone'} is with them and marked them as safe.';
    } else {
      body = 'They marked themselves as safe. No action needed.';
    }
    unawaited(AlertNotifications.instance.showUpdate(
      id: AlertNotifications.idFor(alert.ref.id),
      title: alert.resolvedByHelper && !byMe
          ? '${alert.resolvedBy ?? 'Someone'} marked ${alert.name} as safe'
          : '${alert.name} is safe',
      body: body,
      payload: alert.ref.path,
    ));
    for (final h in alert.helpers) {
      unawaited(AlertNotifications.instance.cancel(AlertNotifications.helperIdFor(alert.ref.id, h.uid)));
    }
    // If the alert screen is still open it turns green by itself; otherwise open it.
    unawaited(openAlertScreen(alert));
    if (!byMe) AlertNotifications.instance.bringToFront();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: shellTab,
      builder: (context, tab, _) => _frame(tab),
    );
  }

  Widget _frame(int tab) {
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: const [
          HomeTab(),
          MapTab(),
          ActivityTab(),
          SettingsTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => shellTab.value = i,
        backgroundColor: Colors.white,
        indicatorColor: VigilColors.safeBg,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Map'),
          NavigationDestination(icon: Icon(Icons.history), label: 'Activity'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Settings'),
        ],
      ),
    );
  }
}
