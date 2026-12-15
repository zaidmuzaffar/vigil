import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'alert_service.dart';

/// After "I'm on my way", tells the circle how far away this helper is and
/// marks them as arrived when they get close.
///
/// The helper's place, speed and distance are sent when they have moved
/// 40 m or every 20 s, whichever comes first, so the person can watch them
/// come on a map. Within [arriveWithinM] of the person the helper counts as arrived
/// and tracking stops. It also stops when the alert ends, or after 3 hours.
class HelpTracker {
  HelpTracker._();

  static final HelpTracker instance = HelpTracker._();

  /// How close counts as "reached them", in metres.
  static const arriveWithinM = 80.0;

  final Map<String, _Tracking> _byAlert = {};

  /// Whether this phone is tracking its way to [alert].
  bool isTracking(CircleAlert alert) => _byAlert.containsKey(alert.ref.path);

  /// Starts sending this phone's place and distance to the person in [alert].
  /// Returns the first distance, if both places are known.
  Future<double?> start(CircleAlert alert) async {
    if (isTracking(alert)) return null;
    if (!await _locationAllowed()) return null;

    final t = _Tracking(alert);
    _byAlert[alert.ref.path] = t;

    // Stop as soon as the alert is over.
    t.alertSub = alert.ref.snapshots().listen((doc) {
      if (doc.data()?['status'] != 'active') stop(alert);
    }, onError: (Object _) {});
    t.timeout = Timer(const Duration(hours: 3), () => stop(alert));

    t.positionSub = Geolocator.getPositionStream(locationSettings: _settings()).listen(
      (p) => _onPosition(t, p),
      onError: (Object e) => debugPrint('Help tracking failed: $e'),
    );

    try {
      final first = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      // Send the first place at once, so the person sees the helper straight away.
      if (isTracking(alert)) _onPosition(t, first);
      return _distance(alert, first);
    } catch (_) {
      return null;
    }
  }

  /// Stops tracking (the alert ended, or the helper arrived).
  void stop(CircleAlert alert) {
    final t = _byAlert.remove(alert.ref.path);
    if (t == null) return;
    unawaited(t.positionSub?.cancel());
    unawaited(t.alertSub?.cancel());
    t.timeout?.cancel();
  }

  /// Straight-line distance to the person, or null if their place is unknown.
  double? _distance(CircleAlert a, Position p) =>
      a.hasPosition ? Geolocator.distanceBetween(p.latitude, p.longitude, a.lat!, a.lng!) : null;

  void _onPosition(_Tracking t, Position p) {
    final d = _distance(t.alert, p);
    final now = DateTime.now();
    final arrived = d != null && d <= arriveWithinM;
    final last = t.lastSent;
    final moved = last == null ? double.infinity : Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude);
    final due = moved >= 40 || now.difference(t.lastSentAt ?? DateTime(2000)) >= const Duration(seconds: 20);
    if (!arrived && !due) return;
    t.lastSent = p;
    t.lastSentAt = now;
    unawaited(AlertService.instance
        .updateHelp(
          t.alert,
          distanceM: d,
          arrived: arrived,
          lat: p.latitude,
          lng: p.longitude,
          speedMps: p.speed >= 0 ? p.speed : null,
        )
        .catchError((Object e) => debugPrint('Sending distance failed: $e')));
    if (arrived) stop(t.alert);
  }

  Future<bool> _locationAllowed() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.always || permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  LocationSettings _settings() {
    if (!kIsWeb && Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 20,
        allowBackgroundLocationUpdates: true,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 20);
  }
}

class _Tracking {
  _Tracking(this.alert);

  final CircleAlert alert;
  StreamSubscription<Position>? positionSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? alertSub;
  Timer? timeout;
  Position? lastSent;
  DateTime? lastSentAt;
}
