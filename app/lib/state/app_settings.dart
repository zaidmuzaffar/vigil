import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Sensitivity { low, normal, high }

enum LocationMode { batterySaver, smart, precise }

/// A person or service to call from the help screen.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.number});

  factory EmergencyContact.fromJson(Map<String, dynamic> j) =>
      EmergencyContact(name: j['name'] as String? ?? '', number: j['number'] as String? ?? '');

  final String name;
  final String number;

  Map<String, dynamic> toJson() => {'name': name, 'number': number};
}

/// The user's settings. Screens listen to it and rebuild when it changes.
/// Every change is saved on the phone, so settings survive closing the app.
class AppSettings extends ChangeNotifier {
  SharedPreferences? _prefs;

  Sensitivity _sensitivity = Sensitivity.normal;
  int _countdownSeconds = 30;
  bool _learnFromFalseAlarms = true;
  LocationMode _locationMode = LocationMode.smart;
  DateTime? _sharingPausedUntil;
  bool _liveLocation = true;
  bool _fallDetection = true;
  String _emergencyNumber = '1122';
  bool _locationHistory = true;
  bool _satelliteMap = false;
  List<EmergencyContact> _contacts = const [];
  Set<String> _hideLocationFrom = const {};
  Set<String> _hideAlertsFrom = const {};
  Map<String, int> _clearedAt = const {};
  Set<String> _alertCircles = const {};
  bool _askCirclesOnSos = false;

  /// Circles that get the user's fall and SOS alerts. Empty means all of them.
  Set<String> get alertCircles => _alertCircles;

  set alertCircles(Set<String> ids) {
    _alertCircles = {...ids};
    _changed();
  }

  /// Whether pressing SOS first asks which circles to alert.
  bool get askCirclesOnSos => _askCirclesOnSos;

  set askCirclesOnSos(bool value) {
    _askCirclesOnSos = value;
    _changed();
  }

  /// Key for "all of Activity" in [clearHistory].
  static const allHistory = '*';

  /// Alerts from before this time are hidden on this phone, for one person
  /// ([key] = their uid) or for everything ([allHistory]). Only this phone's
  /// view changes; the alerts stay for everyone else.
  DateTime? clearedBefore(String key) {
    final own = _clearedAt[key];
    final all = _clearedAt[allHistory];
    final int? ms;
    if (own == null) {
      ms = all;
    } else if (all == null) {
      ms = own;
    } else {
      ms = own > all ? own : all;
    }
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  void clearHistory(String key) {
    _clearedAt = {..._clearedAt, key: DateTime.now().millisecondsSinceEpoch};
    _changed();
  }

  /// Whether an alert made at [createdAt] is hidden by a "Clear" for [key].
  bool isCleared(String key, DateTime? createdAt) {
    final before = clearedBefore(key);
    return before != null && createdAt != null && !createdAt.isAfter(before);
  }

  /// People in the user's circles who must not see the user's location.
  Set<String> get hideLocationFrom => _hideLocationFrom;

  /// People in the user's circles who do not get the user's fall and SOS alerts.
  Set<String> get hideAlertsFrom => _hideAlertsFrom;

  bool sharesLocationWith(String uid) => !_hideLocationFrom.contains(uid);
  bool sendsAlertsTo(String uid) => !_hideAlertsFrom.contains(uid);

  void setShareLocationWith(String uid, bool share) {
    _hideLocationFrom = share ? ({..._hideLocationFrom}..remove(uid)) : {..._hideLocationFrom, uid};
    _changed();
  }

  void setSendAlertsTo(String uid, bool send) {
    _hideAlertsFrom = send ? ({..._hideAlertsFrom}..remove(uid)) : {..._hideAlertsFrom, uid};
    _changed();
  }

  /// Extra people to call in an emergency (family, a neighbour, a doctor),
  /// besides the emergency service number.
  List<EmergencyContact> get emergencyContacts => _contacts;

  void addEmergencyContact(EmergencyContact c) {
    final number = c.number.trim();
    if (number.isEmpty) return;
    final clean = _digits(number);
    if (_contacts.any((e) => _digits(e.number) == clean)) return; // already in the list
    _contacts = [..._contacts, EmergencyContact(name: c.name.trim().isEmpty ? number : c.name.trim(), number: number)];
    _changed();
  }

  void removeEmergencyContact(EmergencyContact c) {
    _contacts = _contacts.where((e) => e.number != c.number).toList();
    _changed();
  }

  static String _digits(String n) => n.replaceAll(RegExp(r'[^0-9+]'), '');

  /// Whether maps show the satellite picture instead of the street map.
  bool get satelliteMap => _satelliteMap;

  set satelliteMap(bool value) {
    _satelliteMap = value;
    _changed();
  }

  /// Whether the last 7 days of this user's path are saved for their circle.
  bool get locationHistory => _locationHistory;

  set locationHistory(bool value) {
    _locationHistory = value;
    _changed();
  }

  /// Number dialled by "Call emergency". 1122 is Rescue in Pakistan; change it in Settings.
  String get emergencyNumber => _emergencyNumber;

  set emergencyNumber(String value) {
    _emergencyNumber = value.trim();
    _changed();
  }

  /// Whether the phone listens for falls.
  bool get fallDetection => _fallDetection;

  set fallDetection(bool value) {
    _fallDetection = value;
    _changed();
  }

  /// Whether the user has location sharing switched on at all.
  bool get liveLocation => _liveLocation;

  set liveLocation(bool value) {
    _liveLocation = value;
    _changed();
  }

  Sensitivity get sensitivity => _sensitivity;
  int get countdownSeconds => _countdownSeconds;
  bool get learnFromFalseAlarms => _learnFromFalseAlarms;
  LocationMode get locationMode => _locationMode;

  /// Whether location sharing is paused right now.
  bool get sharingPaused => _sharingPausedUntil != null && DateTime.now().isBefore(_sharingPausedUntil!);

  /// When the pause ends, or null if sharing is not paused.
  DateTime? get sharingPausedUntil => sharingPaused ? _sharingPausedUntil : null;

  set sensitivity(Sensitivity value) {
    _sensitivity = value;
    _changed();
  }

  set countdownSeconds(int value) {
    _countdownSeconds = value;
    _changed();
  }

  set learnFromFalseAlarms(bool value) {
    _learnFromFalseAlarms = value;
    _changed();
  }

  set locationMode(LocationMode value) {
    _locationMode = value;
    _changed();
  }

  void pauseSharing(Duration duration) {
    _sharingPausedUntil = DateTime.now().add(duration);
    _changed();
  }

  /// Reads the saved settings. Called once before the app starts.
  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      _sensitivity = Sensitivity.values.asNameMap()[p.getString('sensitivity')] ?? _sensitivity;
      _countdownSeconds = p.getInt('countdownSeconds') ?? _countdownSeconds;
      _learnFromFalseAlarms = p.getBool('learnFromFalseAlarms') ?? _learnFromFalseAlarms;
      _locationMode = LocationMode.values.asNameMap()[p.getString('locationMode')] ?? _locationMode;
      _liveLocation = p.getBool('liveLocation') ?? _liveLocation;
      _fallDetection = p.getBool('fallDetection') ?? _fallDetection;
      _emergencyNumber = p.getString('emergencyNumber') ?? _emergencyNumber;
      _locationHistory = p.getBool('locationHistory') ?? _locationHistory;
      _satelliteMap = p.getBool('satelliteMap') ?? _satelliteMap;
      _hideLocationFrom = (p.getStringList('hideLocationFrom') ?? const []).toSet();
      _hideAlertsFrom = (p.getStringList('hideAlertsFrom') ?? const []).toSet();
      _alertCircles = (p.getStringList('alertCircles') ?? const []).toSet();
      _askCirclesOnSos = p.getBool('askCirclesOnSos') ?? _askCirclesOnSos;
      final cleared = p.getString('historyClearedAt');
      if (cleared != null) {
        _clearedAt = (jsonDecode(cleared) as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
      }
      final saved = p.getString('emergencyContacts');
      if (saved != null) {
        _contacts = [
          for (final j in (jsonDecode(saved) as List)) EmergencyContact.fromJson((j as Map).cast<String, dynamic>()),
        ];
      }
      final paused = p.getInt('sharingPausedUntil');
      _sharingPausedUntil = paused == null ? null : DateTime.fromMillisecondsSinceEpoch(paused);
    } catch (e) {
      debugPrint('Could not read saved settings: $e');
    }
  }

  void _changed() {
    notifyListeners();
    final p = _prefs;
    if (p == null) return;
    unawaited(Future.wait([
      p.setString('sensitivity', _sensitivity.name),
      p.setInt('countdownSeconds', _countdownSeconds),
      p.setBool('learnFromFalseAlarms', _learnFromFalseAlarms),
      p.setString('locationMode', _locationMode.name),
      p.setBool('liveLocation', _liveLocation),
      p.setBool('fallDetection', _fallDetection),
      p.setString('emergencyNumber', _emergencyNumber),
      p.setBool('locationHistory', _locationHistory),
      p.setBool('satelliteMap', _satelliteMap),
      p.setString('emergencyContacts', jsonEncode([for (final c in _contacts) c.toJson()])),
      p.setStringList('hideLocationFrom', _hideLocationFrom.toList()),
      p.setStringList('hideAlertsFrom', _hideAlertsFrom.toList()),
      p.setString('historyClearedAt', jsonEncode(_clearedAt)),
      p.setStringList('alertCircles', _alertCircles.toList()),
      p.setBool('askCirclesOnSos', _askCirclesOnSos),
      if (_sharingPausedUntil != null)
        p.setInt('sharingPausedUntil', _sharingPausedUntil!.millisecondsSinceEpoch)
      else
        p.remove('sharingPausedUntil'),
    ]).catchError((Object e) {
      debugPrint('Could not save settings: $e');
      return <bool>[];
    }));
  }

  void resumeSharing() {
    _sharingPausedUntil = null;
    _changed();
  }
}

/// One shared settings object for the whole app.
final appSettings = AppSettings();
