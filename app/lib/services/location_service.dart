import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';

import '../state/app_settings.dart';
import 'circle_service.dart';
import 'trail_service.dart';

/// The last location a circle member shared.
class MemberLocation {
  const MemberLocation({
    required this.uid,
    required this.name,
    required this.sharing,
    this.lat,
    this.lng,
    this.speedKmh,
    this.accuracy,
    this.battery,
    this.charging = false,
    this.updatedAt,
    this.hiddenFromMe = false,
  });

  /// Someone who chose not to share their location with this user.
  const MemberLocation.hidden(this.uid)
      : name = 'Member',
        sharing = false,
        lat = null,
        lng = null,
        speedKmh = null,
        accuracy = null,
        battery = null,
        charging = false,
        updatedAt = null,
        hiddenFromMe = true;

  factory MemberLocation.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return MemberLocation(
      uid: doc.id,
      name: d['name'] as String? ?? 'Member',
      sharing: d['sharing'] as bool? ?? false,
      lat: (d['lat'] as num?)?.toDouble(),
      lng: (d['lng'] as num?)?.toDouble(),
      speedKmh: (d['speedKmh'] as num?)?.toDouble(),
      accuracy: (d['accuracy'] as num?)?.toDouble(),
      battery: (d['battery'] as num?)?.toInt(),
      charging: d['charging'] as bool? ?? false,
      updatedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
    );
  }

  final String uid;
  final String name;
  final bool sharing;
  final double? lat;
  final double? lng;
  final double? speedKmh;

  /// GPS accuracy in metres.
  final double? accuracy;

  /// Phone battery in percent (0–100), if known.
  final int? battery;
  final bool charging;
  final DateTime? updatedAt;

  /// Whether this person does not share their location with the user.
  final bool hiddenFromMe;

  /// Whether the phone's battery is nearly empty (and not charging).
  bool get lowBattery => battery != null && battery! <= 15 && !charging;

  /// Whether there is a position to put on the map.
  bool get hasPosition => sharing && lat != null && lng != null;

  /// Whether the person seems to be travelling (walking pace or faster).
  bool get moving => (speedKmh ?? 0) >= 5;
}

enum LocationStatus { starting, sharing, paused, off, noPermission, serviceDisabled, error }

/// Reads this phone's GPS and shares it with every circle the user is in.
///
/// Data: circles/{circleId}/locations/{uid}
///   { name, sharing, lat, lng, accuracy, speedKmh, updatedAt }
/// Only members of that circle can read it (see firestore.rules).
///
/// For now this runs while the app is open; sharing in the background
/// is added together with fall detection.
class LocationService extends ChangeNotifier {
  LocationService._();

  static final LocationService instance = LocationService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  LocationStatus _status = LocationStatus.starting;
  Position? _lastPosition;
  DateTime? _lastWrite;
  bool _running = false;
  LocationMode? _activeMode;
  String _myName = 'Member';
  Set<String> _circleIds = {};

  StreamSubscription<Position>? _positionSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _circlesSub;
  Timer? _heartbeat;
  Timer? _resumeTimer;

  LocationStatus get status => _status;
  Position? get lastPosition => _lastPosition;

  /// Circles the user is in, kept up to date while the app runs (no server round trip).
  Set<String> get circleIds => _circleIds;

  /// The user's name as loaded at start.
  String get myName => _myName;

  /// After the user changes who may see their location: applies it to
  /// every circle at once (not only at the next location update).
  Future<void> applyHiddenFrom() async {
    final uid = _uid;
    if (uid == null) return;
    for (final cid in _circleIds) {
      try {
        await _db.collection('circles').doc(cid).collection('locations').doc(uid).set(
          {'hiddenFrom': appSettings.hideLocationFrom.toList()},
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('Updating who sees you in $cid failed: $e');
      }
    }
  }

  /// After the user changes their name: use it from now on and show it in
  /// every circle right away (not only after the next location update).
  Future<void> rename(String name) async {
    _myName = name;
    notifyListeners();
    final uid = _uid;
    if (uid == null) return;
    for (final cid in _circleIds) {
      try {
        await _db.collection('circles').doc(cid).collection('locations').doc(uid).set(
          {'name': name},
          SetOptions(merge: true),
        );
      } catch (e) {
        debugPrint('Renaming in $cid failed: $e');
      }
    }
  }

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  // How far (metres) the phone must move before a new GPS update, per mode.
  static const _distance = {LocationMode.batterySaver: 100, LocationMode.smart: 25, LocationMode.precise: 5};
  // Shortest time between two uploads, per mode (keeps Firebase free).
  static const _minGap = {
    LocationMode.batterySaver: Duration(minutes: 5),
    LocationMode.smart: Duration(seconds: 30),
    LocationMode.precise: Duration(seconds: 10),
  };

  Future<void> start() async {
    final uid = _uid;
    if (_running || uid == null) return;
    _running = true;
    _myName = await CircleService.instance.myName() ?? 'Member';
    _circlesSub = _db.collection('circles').where('memberIds', arrayContains: uid).snapshots().listen((snap) {
      final ids = snap.docs.map((d) => d.id).toSet();
      final added = ids.difference(_circleIds);
      _circleIds = ids;
      // Joined a new circle: share there right away.
      if (added.isNotEmpty && _lastPosition != null && _shouldShare) {
        unawaited(_upload(_lastPosition!));
      }
    }, onError: (Object e) => debugPrint('Circle list failed: $e'));
    appSettings.addListener(_applySettings);
    // Even when standing still, refresh "updated" time so the circle knows the phone is alive.
    _heartbeat = Timer.periodic(const Duration(minutes: 10), (_) {
      final p = _lastPosition;
      if (p != null && _shouldShare) unawaited(_upload(p));
    });
    await _applySettings();
  }

  Future<void> stop() async {
    _running = false;
    appSettings.removeListener(_applySettings);
    _heartbeat?.cancel();
    _resumeTimer?.cancel();
    await _positionSub?.cancel();
    _positionSub = null;
    _activeMode = null;
    await _circlesSub?.cancel();
    _circlesSub = null;
    _circleIds = {};
  }

  bool get _shouldShare => appSettings.liveLocation && !appSettings.sharingPaused;

  void _setStatus(LocationStatus s) {
    if (_status == s) return;
    _status = s;
    notifyListeners();
  }

  Future<void> _applySettings() async {
    if (!_running) return;
    _resumeTimer?.cancel();
    final pausedUntil = appSettings.sharingPausedUntil;
    if (pausedUntil != null) {
      // Wake up when the pause ends.
      _resumeTimer = Timer(pausedUntil.difference(DateTime.now()) + const Duration(seconds: 1), _applySettings);
    }

    if (!_shouldShare) {
      await _positionSub?.cancel();
      _positionSub = null;
      _activeMode = null;
      _setStatus(appSettings.liveLocation ? LocationStatus.paused : LocationStatus.off);
      await _markNotSharing();
      return;
    }

    final mode = appSettings.locationMode;
    if (_positionSub != null && _activeMode == mode) return;
    await _positionSub?.cancel();
    _positionSub = null;

    if (!await Geolocator.isLocationServiceEnabled()) {
      _setStatus(LocationStatus.serviceDisabled);
      return;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      _setStatus(LocationStatus.noPermission);
      return;
    }

    _activeMode = mode;
    _setStatus(LocationStatus.sharing);
    _positionSub = Geolocator.getPositionStream(
      locationSettings: _settingsFor(mode),
    ).listen(
      (p) => _onPosition(p),
      onError: (Object e) {
        debugPrint('GPS failed: $e');
        _setStatus(LocationStatus.error);
      },
    );
    try {
      _onPosition(await Geolocator.getCurrentPosition(), force: true);
    } catch (e) {
      debugPrint('First GPS fix failed: $e');
    }
  }

  /// GPS settings per platform. On iPhone the updates must be allowed to
  /// continue in the background, which also keeps fall detection running.
  LocationSettings _settingsFor(LocationMode mode) {
    final distance = _distance[mode]!;
    if (!kIsWeb && Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distance,
        activityType: ActivityType.other,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: distance);
  }

  /// Try again after the user fixed a permission or switched GPS on.
  Future<void> retry() async {
    _activeMode = null;
    await _applySettings();
  }

  void _onPosition(Position p, {bool force = false}) {
    _lastPosition = p;
    notifyListeners();
    final gap = _minGap[appSettings.locationMode]!;
    final last = _lastWrite;
    if (!force && last != null && DateTime.now().difference(last) < gap) return;
    unawaited(_upload(p));
  }

  Future<void> _upload(Position p) async {
    final uid = _uid;
    if (uid == null || _circleIds.isEmpty) return;
    _lastWrite = DateTime.now();
    final battery = await _readBattery();
    final data = {
      'name': _myName,
      'sharing': true,
      // People who may not read this (enforced by firestore.rules).
      'hiddenFrom': appSettings.hideLocationFrom.toList(),
      ...battery,
      'lat': p.latitude,
      'lng': p.longitude,
      'accuracy': p.accuracy,
      'speedKmh': p.speed >= 0 ? p.speed * 3.6 : null,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    for (final cid in _circleIds) {
      try {
        await _db.collection('circles').doc(cid).collection('locations').doc(uid).set(data);
      } catch (e) {
        debugPrint('Location upload to $cid failed: $e');
      }
    }
    unawaited(TrailService.instance.record(p, _circleIds));
  }

  final Battery _battery = Battery();

  /// Battery level and charging state, so the circle knows why a phone may go quiet.
  Future<Map<String, Object>> _readBattery() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      return {
        'battery': level,
        'charging': state == BatteryState.charging || state == BatteryState.full,
      };
    } catch (_) {
      return const {};
    }
  }

  /// Tells the circle sharing is off and removes the last position.
  Future<void> _markNotSharing() async {
    final uid = _uid;
    if (uid == null) return;
    for (final cid in _circleIds) {
      try {
        await _db.collection('circles').doc(cid).collection('locations').doc(uid).set({
          'name': _myName,
          'sharing': false,
          'hiddenFrom': appSettings.hideLocationFrom.toList(),
          'lat': FieldValue.delete(),
          'lng': FieldValue.delete(),
          'speedKmh': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Pause update to $cid failed: $e');
      }
    }
  }

  /// Live locations of everyone the user shares a circle with (not the user).
  /// If two circles have the same person, the newest update wins.
  ///
  /// Each person's location is read on its own (not the whole list at once),
  /// so the security rules can refuse it when that person hides it from the
  /// user. Such a person shows up as [MemberLocation.hidden].
  Stream<Map<String, MemberLocation>> circleLocations() {
    final uid = _uid;
    if (uid == null) return Stream.value(const {});

    final controller = StreamController<Map<String, MemberLocation>>();
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? circlesSub;
    // "circleId/memberUid" -> listener, and what it last said.
    final subs = <String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>{};
    final retries = <String, Timer>{};
    final latest = <String, MemberLocation>{};

    void emit() {
      final merged = <String, MemberLocation>{};
      for (final entry in latest.entries) {
        final person = entry.key.split('/').last;
        final loc = entry.value;
        final old = merged[person];
        if (old == null) {
          merged[person] = loc;
        } else if (old.hiddenFromMe && !loc.hiddenFromMe) {
          merged[person] = loc;
        } else if (!loc.hiddenFromMe &&
            (loc.updatedAt ?? DateTime(2000)).isAfter(old.updatedAt ?? DateTime(2000))) {
          merged[person] = loc;
        }
      }
      merged.remove(uid);
      if (!controller.isClosed) controller.add(merged);
    }

    void watch(String key) {
      final parts = key.split('/');
      subs[key] = _db.collection('circles').doc(parts[0]).collection('locations').doc(parts[1]).snapshots().listen(
        (doc) {
          if (doc.exists) {
            latest[key] = MemberLocation.fromDoc(doc);
          } else {
            latest.remove(key); // has not shared yet
          }
          emit();
        },
        onError: (Object e) {
          // Refused: this person hides their location from the user.
          latest[key] = MemberLocation.hidden(parts[1]);
          emit();
          // Try again later, in case they share again.
          subs.remove(key);
          retries[key]?.cancel();
          retries[key] = Timer(const Duration(minutes: 1), () {
            retries.remove(key);
            if (!controller.isClosed && !subs.containsKey(key)) watch(key);
          });
        },
      );
    }

    controller.onListen = () {
      circlesSub = _db.collection('circles').where('memberIds', arrayContains: uid).snapshots().listen((snap) {
        final wanted = <String>{
          for (final c in snap.docs)
            for (final m in List<String>.from(c.data()['memberIds'] as List? ?? const []))
              if (m != uid) '${c.id}/$m',
        };
        for (final key in {...subs.keys, ...retries.keys}.toList()) {
          if (!wanted.contains(key)) {
            unawaited(subs.remove(key)?.cancel());
            retries.remove(key)?.cancel();
            latest.remove(key);
          }
        }
        for (final key in wanted) {
          if (!subs.containsKey(key) && !retries.containsKey(key)) watch(key);
        }
        emit();
      }, onError: controller.addError);
    };
    controller.onCancel = () async {
      await circlesSub?.cancel();
      for (final s in subs.values) {
        await s.cancel();
      }
      for (final t in retries.values) {
        t.cancel();
      }
      await controller.close();
    };
    return controller.stream;
  }
}
