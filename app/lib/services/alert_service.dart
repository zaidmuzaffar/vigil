import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../state/app_settings.dart';
import 'circle_service.dart';
import 'location_service.dart';

enum AlertType { fall, sos }

/// Someone in the circle who tapped "I'm on my way".
class AlertHelper {
  const AlertHelper({
    required this.uid,
    required this.name,
    required this.arrived,
    this.distanceM,
    this.updatedAt,
    this.lat,
    this.lng,
    this.speedMps,
  });

  factory AlertHelper.fromMap(String uid, Map<String, dynamic> d) => AlertHelper(
        uid: uid,
        name: d['name'] as String? ?? 'Someone',
        arrived: d['status'] == 'arrived',
        distanceM: (d['distanceM'] as num?)?.toDouble(),
        updatedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
        lat: (d['lat'] as num?)?.toDouble(),
        lng: (d['lng'] as num?)?.toDouble(),
        speedMps: (d['speedMps'] as num?)?.toDouble(),
      );

  /// Where the helper is now (sent while they are on the way), if known.
  final double? lat;
  final double? lng;

  /// How fast they are moving, in metres per second, if known.
  final double? speedMps;

  bool get hasPosition => lat != null && lng != null;

  /// Roughly how many minutes until they arrive, from their distance and
  /// speed. Roads are not straight, so the distance counts 1.3 times. Null
  /// when they are not moving or the distance is unknown.
  int? get etaMinutes {
    final d = distanceM;
    final v = speedMps;
    if (arrived || d == null || v == null || v < 1.0) return null;
    return (d * 1.3 / v / 60).ceil().clamp(1, 600);
  }

  final String uid;
  final String name;

  /// Whether they have reached the person.
  final bool arrived;

  /// How far away they were at [updatedAt], if their location is known.
  final double? distanceM;
  final DateTime? updatedAt;

  /// "1.2 km away", "350 m away", or null if unknown.
  String? get distanceText {
    final d = distanceM;
    if (d == null) return null;
    if (d >= 1000) return '${(d / 1000).toStringAsFixed(d >= 10000 ? 0 : 1)} km away';
    return '${(d / 10).round() * 10} m away';
  }

  /// One line for lists: "on the way · 1.2 km away" or "has reached them".
  String get statusText {
    if (arrived) return 'reached them';
    final d = distanceText;
    final eta = etaMinutes;
    return [
      'on the way',
      if (d != null) d,
      if (eta != null) 'about $eta min',
    ].join(' · ');
  }
}

/// A fall or SOS alert from someone in the circle.
class CircleAlert {
  const CircleAlert({
    required this.ref,
    required this.uid,
    required this.name,
    required this.type,
    required this.active,
    required this.responders,
    this.helpers = const [],
    this.lat,
    this.lng,
    this.createdAt,
    this.resolvedBy,
    this.resolvedByUid,
    this.resolvedAt,
    this.hiddenFrom = const [],
  });

  factory CircleAlert.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final helperMap = (d['helpers'] as Map?)?.cast<String, dynamic>() ?? const {};
    final helpers = [
      for (final e in helperMap.entries)
        if (e.value is Map) AlertHelper.fromMap(e.key, (e.value as Map).cast<String, dynamic>()),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return CircleAlert(
      ref: doc.reference,
      uid: d['uid'] as String? ?? '',
      name: d['name'] as String? ?? 'Someone',
      type: d['type'] == 'sos' ? AlertType.sos : AlertType.fall,
      active: d['status'] == 'active',
      responders: List<String>.from(d['responders'] as List? ?? const []),
      helpers: helpers,
      lat: (d['lat'] as num?)?.toDouble(),
      lng: (d['lng'] as num?)?.toDouble(),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      resolvedBy: d['resolvedBy'] as String?,
      resolvedByUid: d['resolvedByUid'] as String?,
      resolvedAt: (d['resolvedAt'] as Timestamp?)?.toDate(),
      hiddenFrom: List<String>.from(d['hiddenFrom'] as List? ?? const []),
    );
  }

  final DocumentReference<Map<String, dynamic>> ref;
  final String uid;
  final String name;
  final AlertType type;
  final bool active;

  /// Names of everyone who said they are coming (older alerts only have this).
  final List<String> responders;

  /// Everyone who said they are coming, with how far away they are.
  final List<AlertHelper> helpers;
  final double? lat;
  final double? lng;
  final DateTime? createdAt;

  /// Who ended the alert, and when. Null on older alerts.
  final String? resolvedBy;
  final String? resolvedByUid;
  final DateTime? resolvedAt;

  /// People the sender chose not to alert (their app ignores this alert).
  final List<String> hiddenFrom;

  bool get hasPosition => lat != null && lng != null;

  /// Whether someone else (a helper) marked the person as safe.
  bool get resolvedByHelper => resolvedByUid != null && resolvedByUid != uid;

  /// The helper entry for [helperUid], if they said they are coming.
  AlertHelper? helper(String? helperUid) {
    for (final h in helpers) {
      if (h.uid == helperUid) return h;
    }
    return null;
  }

  /// Names of people coming, from the detailed list or the old name list.
  List<String> get helperNames => helpers.isNotEmpty ? [for (final h in helpers) h.name] : responders;

  /// "They marked themselves as safe." or "Ali marked them as safe."
  String get resolvedText =>
      resolvedByHelper ? '${resolvedBy ?? 'Someone'} marked them as safe.' : 'They marked themselves as safe.';

  /// The same alert, marked as over.
  CircleAlert asResolved() => CircleAlert(
        ref: ref,
        uid: uid,
        name: name,
        type: type,
        active: false,
        responders: responders,
        helpers: helpers,
        lat: lat,
        lng: lng,
        createdAt: createdAt,
        resolvedBy: resolvedBy,
        resolvedByUid: resolvedByUid,
        resolvedAt: resolvedAt,
        hiddenFrom: hiddenFrom,
      );
}

/// What changed for a helper, for the notification to the rest of the circle.
enum HelperEvent { coming, arrived }

/// Sends alerts to the user's circles and listens for alerts from others.
///
/// Data: circles/{circleId}/alerts/{alertId}
///   { uid, name, type: fall|sos, status: active|resolved, lat, lng, createdAt,
///     responders: [names],
///     helpers: { helperUid: { name, status: coming|arrived, distanceM, updatedAt } },
///     resolvedBy, resolvedByUid, resolvedAt }
///
/// Others get the alert while Vigil is open on their phone. Push notifications
/// to closed apps need a paid Firebase server feature, so they come later.
class AlertService {
  AlertService._();

  static final AlertService instance = AlertService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final Set<String> _seen = {};
  // Alerts shown to this user that are still open.
  final Set<String> _notified = {};
  final Map<String, CircleAlert> _openById = {};

  /// Open alerts from other people in the user's circles, newest first.
  /// The Home screen shows these so a closed alert can be opened again.
  final ValueNotifier<List<CircleAlert>> openAlerts = ValueNotifier(const []);

  /// The user's own alerts that are still open (one per circle it went to).
  /// Home shows them with an "I'm safe" button, e.g. after a false alarm
  /// that went out while the phone was in a pocket.
  final ValueNotifier<List<CircleAlert>> myOpenAlerts = ValueNotifier(const []);
  final Map<String, CircleAlert> _myOpenByPath = {};

  void _publishMine() {
    myOpenAlerts.value = _myOpenByPath.values.toList();
  }

  /// "I'm safe" for every open alert of the user's.
  void resolveMine() {
    resolve([for (final a in _myOpenByPath.values) a.ref]);
  }

  void _publishOpen() {
    final list = _openById.values.toList()
      ..sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
    openAlerts.value = list;
  }
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _circlesSub;
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _alertSubs = {};

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  Future<List<String>> _myCircleIds() async {
    // Use the list the app already keeps live; ask the server only if it is still empty.
    final cached = LocationService.instance.circleIds;
    if (cached.isNotEmpty) return cached.toList();
    final uid = _uid;
    if (uid == null) return const [];
    final snap = await _db.collection('circles').where('memberIds', arrayContains: uid).get();
    return snap.docs.map((d) => d.id).toList();
  }

  Future<String> _myName() async {
    final cached = LocationService.instance.myName;
    if (cached != 'Member') return cached;
    return await CircleService.instance.myName() ?? 'Someone';
  }

  /// Sends an alert to the user's circles. Returns one reference per circle
  /// straight away; the writes reach the server in the background, in parallel.
  ///
  /// [onlyCircles] limits the alert to these circles (chosen when pressing
  /// SOS). Otherwise the circles picked in Settings get it, or all of them.
  /// If none of the chosen circles exist any more, every circle is alerted:
  /// an alert that reaches nobody would be worse.
  Future<List<DocumentReference<Map<String, dynamic>>>> send(AlertType type, {Set<String>? onlyCircles}) async {
    final uid = _uid;
    if (uid == null) return const [];
    final position = LocationService.instance.lastPosition;
    final name = await _myName();
    final data = {
      'uid': uid,
      'name': name,
      'type': type == AlertType.sos ? 'sos' : 'fall',
      'status': 'active',
      'responders': <String>[],
      'hiddenFrom': appSettings.hideAlertsFrom.toList(),
      if (position != null) 'lat': position.latitude,
      if (position != null) 'lng': position.longitude,
      'createdAt': FieldValue.serverTimestamp(),
    };
    final refs = <DocumentReference<Map<String, dynamic>>>[];
    final all = await _myCircleIds();
    final wanted = onlyCircles ?? appSettings.alertCircles;
    final chosen = all.where(wanted.contains).toList();
    final targets = wanted.isEmpty || chosen.isEmpty ? all : chosen;
    for (final cid in targets) {
      // The id is made on the phone, so the reference exists before the server answers.
      final ref = _db.collection('circles').doc(cid).collection('alerts').doc();
      refs.add(ref);
      unawaited(ref.set(data).catchError((Object e) => debugPrint('Alert to $cid failed: $e')));
    }
    return refs;
  }

  /// Marks alerts as resolved. Does not wait for the server, so the screen can close at once.
  void resolve(List<DocumentReference<Map<String, dynamic>>> refs) {
    final uid = _uid;
    final name = LocationService.instance.myName;
    for (final ref in refs) {
      unawaited(ref.update({
        'status': 'resolved',
        if (uid != null) 'resolvedByUid': uid,
        'resolvedBy': name,
        'resolvedAt': FieldValue.serverTimestamp(),
      }).catchError((Object e) => debugPrint('Resolving failed: $e')));
    }
  }

  /// "I'm on my way": tells the circle this user is coming.
  Future<void> respond(CircleAlert alert, {double? distanceM}) async {
    final uid = _uid;
    if (uid == null) return;
    final name = await _myName();
    await alert.ref.update({
      'responders': FieldValue.arrayUnion([name]),
      'helpers.$uid': {
        'name': name,
        'status': 'coming',
        if (distanceM != null) 'distanceM': distanceM,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    });
  }

  /// Updates how far away this helper is, or that they have reached the person.
  /// [lat], [lng] and [speedMps] let the person see the helper on a map.
  Future<void> updateHelp(
    CircleAlert alert, {
    double? distanceM,
    bool arrived = false,
    double? lat,
    double? lng,
    double? speedMps,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    await alert.ref.update({
      'helpers.$uid.status': arrived ? 'arrived' : 'coming',
      if (distanceM != null) 'helpers.$uid.distanceM': distanceM,
      if (lat != null && lng != null) 'helpers.$uid.lat': lat,
      if (lat != null && lng != null) 'helpers.$uid.lng': lng,
      if (speedMps != null) 'helpers.$uid.speedMps': speedMps,
      'helpers.$uid.updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// A helper who is with the person marks them as safe and ends the alert,
  /// together with its copies in the other circles this helper is in.
  Future<void> markSafeByHelper(CircleAlert alert) async {
    final uid = _uid;
    if (uid == null) return;
    final name = await _myName();
    final data = {
      'status': 'resolved',
      'resolvedByUid': uid,
      'resolvedBy': name,
      'resolvedAt': FieldValue.serverTimestamp(),
    };
    for (final copy in _copiesOf(alert)) {
      unawaited(copy.ref.update(data).catchError((Object e) => debugPrint('Closing a copy failed: $e')));
    }
    await alert.ref.update(data);
  }

  /// Open alerts from other people, by path, to recognise copies of one alert.
  final Map<String, CircleAlert> _activeOthers = {};

  /// One SOS or fall goes to each of the sender's circles as its own copy.
  /// Copies have the same sender and type and were written within seconds.
  bool _sameSend(CircleAlert a, CircleAlert b) {
    if (a.ref.path == b.ref.path || a.uid != b.uid || a.type != b.type) return false;
    final ta = a.createdAt, tb = b.createdAt;
    if (ta == null || tb == null) return false;
    return ta.difference(tb).abs() <= const Duration(seconds: 20);
  }

  /// The other open copies of [alert] that this user can see.
  List<CircleAlert> _copiesOf(CircleAlert alert) =>
      [for (final a in _activeOthers.values) if (_sameSend(a, alert)) a];

  /// Calls [onAlert] once for each new active alert from someone else, and
  /// [onResolved] when one of those alerts is closed (the person is safe).
  /// [onHelper] is called when someone says they are coming or reaches the
  /// person, also for the user's own alerts (but never for the user's own help).
  void listen(
    void Function(CircleAlert alert) onAlert, {
    void Function(CircleAlert alert)? onResolved,
    void Function(CircleAlert alert, AlertHelper helper, HelperEvent event)? onHelper,
  }) {
    final uid = _uid;
    if (uid == null || _circlesSub != null) return;
    _circlesSub = _db.collection('circles').where('memberIds', arrayContains: uid).snapshots().listen((snap) {
      final ids = snap.docs.map((d) => d.id).toSet();
      for (final old in _alertSubs.keys.toList()) {
        if (!ids.contains(old)) unawaited(_alertSubs.remove(old)?.cancel());
      }
      for (final cid in ids) {
        _alertSubs.putIfAbsent(
          cid,
          () => _db
              .collection('circles')
              .doc(cid)
              .collection('alerts')
              .where('status', isEqualTo: 'active')
              .snapshots()
              .listen((alerts) {
            final firstLook = _cleanedCircles.add(cid);
            for (final change in alerts.docChanges) {
              final doc = change.doc;
              final alert = CircleAlert.fromDoc(doc);
              // The sender chose not to alert this user.
              if (alert.uid != uid && alert.hiddenFrom.contains(uid)) continue;
              if (change.type == DocumentChangeType.removed) {
                _helperSeen.remove(doc.id);
                if (alert.uid == uid) {
                  if (_myOpenByPath.remove(doc.reference.path) != null) _publishMine();
                  continue;
                }
                // It left the "active" list, so it was resolved.
                _activeOthers.remove(doc.reference.path);
                _openById.remove(doc.id);
                _publishOpen();
                if (_notified.remove(doc.id) && onResolved != null) {
                  unawaited(_latest(doc).then(onResolved));
                }
                continue;
              }
              _checkHelpers(alert, uid, onHelper);
              final created = alert.createdAt;
              final age = created == null ? Duration.zero : DateTime.now().difference(created);
              if (alert.uid == uid) {
                // The user's own alert, still open from an earlier time: they are
                // using the app now, so they are fine. Close it for the circle.
                if (firstLook && age > staleOwnAlert && !_liveOwn.contains(doc.reference.path)) {
                  resolve([doc.reference]);
                } else {
                  _myOpenByPath[doc.reference.path] = alert;
                  _publishMine();
                }
                continue;
              }
              // A copy of an alert already shown from another shared circle: the
              // user sees and answers it once, not once per circle.
              final isCopy = _copiesOf(alert).isNotEmpty;
              _activeOthers[doc.reference.path] = alert;
              if (isCopy && !_openById.containsKey(doc.id)) {
                _seen.add(doc.id);
                continue;
              }
              final recent = age < showOpenFor;
              if (recent) {
                _openById[doc.id] = alert;
                _publishOpen();
              }
              // Only new alerts ring. An old one (e.g. seen for the first time
              // after joining a circle) is listed on Home, quietly.
              final fresh = age < ringFor;
              if (fresh && _seen.add(doc.id)) {
                _notified.add(doc.id);
                onAlert(alert);
              }
            }
          }, onError: (Object e) => debugPrint('Alerts of $cid failed: $e')),
        );
      }
    }, onError: (Object e) => debugPrint('Circle list for alerts failed: $e'));
  }

  /// Alerts older than this do not ring or open full screen any more.
  static const ringFor = Duration(minutes: 10);

  /// Open alerts are listed on Home for this long.
  static const showOpenFor = Duration(hours: 6);

  /// The user's own open alert older than this is closed when they open the app.
  static const staleOwnAlert = Duration(minutes: 15);

  // Circles whose first list of open alerts has been checked for old own alerts.
  final Set<String> _cleanedCircles = {};

  // The user's own alerts on the help screen right now (never closed automatically).
  final Set<String> _liveOwn = {};

  /// The help screen calls this while it shows these alerts.
  void markLive(List<DocumentReference<Map<String, dynamic>>> refs, {required bool live}) {
    for (final r in refs) {
      live ? _liveOwn.add(r.path) : _liveOwn.remove(r.path);
    }
  }

  // For each open alert: helper uid -> whether they had arrived, as last seen.
  final Map<String, Map<String, bool>> _helperSeen = {};

  /// Reports helpers who are new or have just arrived. The first time an alert
  /// is seen (e.g. when the app starts) its helpers are only remembered.
  void _checkHelpers(
    CircleAlert alert,
    String myUid,
    void Function(CircleAlert alert, AlertHelper helper, HelperEvent event)? onHelper,
  ) {
    final firstLook = !_helperSeen.containsKey(alert.ref.id);
    final seen = _helperSeen.putIfAbsent(alert.ref.id, () => {});
    for (final h in alert.helpers) {
      final before = seen[h.uid];
      seen[h.uid] = h.arrived;
      if (firstLook || onHelper == null || h.uid == myUid) continue;
      if (before == null) {
        onHelper(alert, h, h.arrived ? HelperEvent.arrived : HelperEvent.coming);
      } else if (!before && h.arrived) {
        onHelper(alert, h, HelperEvent.arrived);
      }
    }
  }

  /// The newest copy of an alert (to know who marked it safe).
  Future<CircleAlert> _latest(DocumentSnapshot<Map<String, dynamic>> doc) async {
    try {
      final fresh = await doc.reference.get();
      if (fresh.exists) return CircleAlert.fromDoc(fresh).asResolved();
    } catch (_) {
      // Offline: use what we have.
    }
    return CircleAlert.fromDoc(doc).asResolved();
  }

  /// Recent alerts of one person (for their profile), newest first.
  Stream<List<CircleAlert>> historyOf(String personUid, {int limit = 10}) =>
      history(limit: 60).map((all) => all.where((a) => a.uid == personUid).take(limit).toList());

  Future<void> stopListening() async {
    await _circlesSub?.cancel();
    _circlesSub = null;
    for (final s in _alertSubs.values) {
      await s.cancel();
    }
    _alertSubs.clear();
    _openById.clear();
    _activeOthers.clear();
    _helperSeen.clear();
    _cleanedCircles.clear();
    _publishOpen();
    _myOpenByPath.clear();
    _publishMine();
  }

  /// Recent alerts from all of the user's circles (their own and other people's),
  /// newest first. An alert the user sent to several circles is shown once.
  Stream<List<CircleAlert>> history({int limit = 40}) {
    final byCircle = <String, List<CircleAlert>>{};
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    late final StreamController<List<CircleAlert>> controller;

    void emit() {
      final all = byCircle.values.expand((l) => l).toList()
        ..sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
      // Copies of one alert in different circles are written within a few seconds.
      // Keep the copy that says the most (helpers answer on the copy they opened).
      final byKey = <String, CircleAlert>{};
      int score(CircleAlert a) => a.helpers.length * 2 + a.responders.length + (a.resolvedBy != null ? 1 : 0);
      for (final a in all) {
        final stamp = (a.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 10000;
        final key = '${a.uid}-${a.type.name}-$stamp';
        final kept = byKey[key];
        if (kept == null || score(a) > score(kept)) byKey[key] = a;
      }
      final unique = byKey.values.toList()
        ..sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
      if (!controller.isClosed) controller.add(unique.take(limit).toList());
    }

    controller = StreamController<List<CircleAlert>>(
      onListen: () async {
        final ids = await _myCircleIds();
        if (ids.isEmpty) {
          emit();
          return;
        }
        for (final cid in ids) {
          subs.add(_db
              .collection('circles')
              .doc(cid)
              .collection('alerts')
              .orderBy('createdAt', descending: true)
              .limit(limit)
              .snapshots()
              .listen((snap) {
            final me = _uid;
            byCircle[cid] = snap.docs
                .map(CircleAlert.fromDoc)
                .where((a) => a.uid == me || !a.hiddenFrom.contains(me))
                .toList();
            emit();
          }, onError: (Object e) {
            debugPrint('History of $cid failed: $e');
            byCircle[cid] = const [];
            emit();
          }));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}
