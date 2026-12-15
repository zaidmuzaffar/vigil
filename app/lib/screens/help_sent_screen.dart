import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../services/alarm_service.dart';
import '../services/alert_service.dart';
import '../services/location_service.dart';
import '../state/app_settings.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/emergency_contacts.dart';
import '../widgets/map_layers.dart';
import 'home_tab.dart' show avatarColorsFor;

/// Shown after SOS or an unanswered fall alert. Sends the alert to the
/// user's circles and shows who is coming, on a map, with how far away
/// they are. If a helper marks the user as safe, the user is asked whether
/// that is true; "No" sends the alert again.
class HelpSentScreen extends StatefulWidget {
  const HelpSentScreen({super.key, required this.type, this.circles});

  /// Circles chosen when pressing SOS; null means the ones from Settings.
  final Set<String>? circles;

  final AlertType type;

  @override
  State<HelpSentScreen> createState() => _HelpSentScreenState();
}

class _HelpSentScreenState extends State<HelpSentScreen> {
  bool _alarmOn = false; // this phone stays quiet once help is asked for
  bool _sending = true;
  bool _sentAgain = false;
  List<DocumentReference<Map<String, dynamic>>> _refs = const [];
  final Map<String, CircleAlert> _byAlert = {};
  String? _markedSafeBy; // a helper ended the alert; the user is asked if that is right
  final List<StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>> _subs = [];

  final MapController _map = MapController();
  bool _mapReady = false;
  Set<String> _fittedFor = const {};

  @override
  void initState() {
    super.initState();
    unawaited(AlarmService.instance.stop());
    _send();
  }

  Future<void> _send() async {
    final refs = await AlertService.instance.send(widget.type, onlyCircles: widget.circles);
    if (!mounted) {
      // The screen closed before sending finished: the person is fine.
      AlertService.instance.resolve(refs);
      return;
    }
    setState(() {
      _refs = refs;
      _sending = false;
    });
    AlertService.instance.markLive(refs, live: true);
    for (final ref in refs) {
      _subs.add(ref.snapshots().listen((doc) {
        if (!mounted || !doc.exists) return;
        final alert = CircleAlert.fromDoc(doc);
        setState(() => _byAlert[ref.path] = alert);
        if (!alert.active && alert.resolvedByHelper && _markedSafeBy == null) {
          // Someone with them ended the alert: ask the user if they really are safe.
          AlarmService.instance.stop();
          setState(() {
            _alarmOn = false;
            _markedSafeBy = alert.resolvedBy ?? 'Someone';
          });
        }
        _fitMapIfNew();
      }));
    }
  }

  /// "No, I still need help": the helper's "safe" was wrong, so a new alert
  /// goes to the same circles and rings on every phone again.
  Future<void> _sendAgain() async {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    AlertService.instance.markLive(_refs, live: false);
    setState(() {
      _byAlert.clear();
      _refs = const [];
      _markedSafeBy = null;
      _sending = true;
      _sentAgain = true;
      _fittedFor = const {};
    });
    await _send();
  }

  /// Everyone coming, from all circles; the newest news per person wins.
  List<AlertHelper> get _helpers {
    final byUid = <String, AlertHelper>{};
    for (final a in _byAlert.values) {
      for (final h in a.helpers) {
        final kept = byUid[h.uid];
        if (kept == null || (h.arrived && !kept.arrived) ||
            ((h.updatedAt ?? DateTime(2000)).isAfter(kept.updatedAt ?? DateTime(2000)) && h.arrived == kept.arrived)) {
          byUid[h.uid] = h;
        }
      }
    }
    return byUid.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Names from alerts written before helpers had details.
  List<String> get _responders => {for (final a in _byAlert.values) ...a.responders}.toList()..sort();

  /// Where this phone is: the live place if known, otherwise the one sent with the alert.
  LatLng? get _me {
    final p = LocationService.instance.lastPosition;
    if (p != null) return LatLng(p.latitude, p.longitude);
    for (final a in _byAlert.values) {
      if (a.hasPosition) return LatLng(a.lat!, a.lng!);
    }
    return null;
  }

  /// Distance to a helper: what their phone sent, or worked out here from both places.
  double? _distanceTo(AlertHelper h, LatLng? me) {
    if (h.distanceM != null) return h.distanceM;
    if (me == null || !h.hasPosition) return null;
    return Geolocator.distanceBetween(me.latitude, me.longitude, h.lat!, h.lng!);
  }

  String _helperLine(AlertHelper h, LatLng? me) {
    if (h.arrived) return '${h.name} has reached you.';
    final d = _distanceTo(h, me);
    final parts = <String>['${h.name} is on the way'];
    if (d != null) parts.add(d >= 1000 ? '${(d / 1000).toStringAsFixed(d >= 10000 ? 0 : 1)} km away' : '${(d / 10).round() * 10} m away');
    final eta = AlertHelper(
      uid: h.uid,
      name: h.name,
      arrived: h.arrived,
      distanceM: d,
      speedMps: h.speedMps,
    ).etaMinutes;
    if (eta != null) parts.add('about $eta min');
    return '${parts.join(' · ')}.';
  }

  /// Shows everyone on the map when a new helper appears (not on every move,
  /// so the map does not jump while the user looks at it).
  void _fitMapIfNew() {
    if (!_mapReady) return;
    final helpers = _helpers.where((h) => h.hasPosition).toList();
    final key = {for (final h in helpers) h.uid};
    if (key.length <= _fittedFor.length && _fittedFor.containsAll(key)) return;
    _fittedFor = key;
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitMap());
  }

  void _fitMap() {
    if (!mounted || !_mapReady) return;
    final me = _me;
    final points = [
      if (me != null) me,
      for (final h in _helpers)
        if (h.hasPosition) LatLng(h.lat!, h.lng!),
    ];
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        _map.move(points.first, 16);
      } else {
        _map.fitCamera(CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(48),
          maxZoom: 16,
        ));
      }
    } catch (_) {
      // The map is not laid out yet; the next update fits it.
    }
  }

  void _silence() {
    AlarmService.instance.stop();
    setState(() => _alarmOn = false);
  }

  void _safe() {
    // Close first; the "resolved" update reaches the circle in the background.
    unawaited(AlarmService.instance.stop());
    AlertService.instance.resolve(_refs);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// "Yes, I'm safe" after a helper marked the user as safe. The helper closed
  /// the copy of the alert they had open; the copies in the user's other
  /// circles are closed here too, so no circle is left with an open alert.
  void _close() {
    unawaited(AlarmService.instance.stop());
    AlertService.instance.resolve([
      for (final r in _refs)
        if (_byAlert[r.path]?.active ?? true) r,
    ]);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _callEmergency() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await callForHelp(context)) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not open the phone app.')));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    AlertService.instance.markLive(_refs, live: false);
    // Leaving this screen in any way always stops the alarm.
    AlarmService.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fromFall = widget.type == AlertType.fall;
    final helpers = _helpers;
    final responders = helpers.isNotEmpty ? [for (final h in helpers) h.name] : _responders;
    final me = _me;

    final String circleText;
    if (_sending) {
      circleText = _sentAgain ? 'Sending your alert again…' : 'Sending your alert and location…';
    } else if (_refs.isEmpty) {
      circleText = 'Could not reach your circle. Check your internet, or call for help below.';
    } else if (responders.isEmpty) {
      circleText = _sentAgain
          ? 'Sent again. Waiting for someone in your circle to respond…'
          : 'Alert sent. Waiting for someone in your circle to respond…';
    } else if (helpers.isNotEmpty) {
      circleText = [for (final h in helpers) _helperLine(h, me)].join('\n');
    } else {
      circleText = '${responders.join(', ')} ${responders.length == 1 ? 'is' : 'are'} on the way.';
    }

    final showMap = me != null || helpers.any((h) => h.hasPosition);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(
                            color: VigilColors.sos,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Color(0xFFF8DCCD), spreadRadius: 10)],
                          ),
                          child: const Icon(Icons.notifications_active, color: Colors.white, size: 30),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        fromFall ? 'No response, alerting your circle' : 'SOS sent to your circle',
                        textAlign: TextAlign.center,
                        style: display(26).copyWith(height: 1.15),
                      ),
                      const SizedBox(height: 6),
                      const Text('Stay where you are if you can.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: VigilColors.muted)),
                      if (_alarmOn)
                        Center(
                          child: TextButton.icon(
                              onPressed: _silence, icon: const Icon(Icons.volume_off), label: const Text('Silence alarm')),
                        ),
                      const SizedBox(height: 16),
                      _statusCard(circleText, responders.isEmpty),
                      if (showMap && _markedSafeBy == null) ...[
                        const SizedBox(height: 14),
                        _helpersMap(me, helpers),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_markedSafeBy != null) _safeQuestion() else _actions(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusCard(String text, bool waiting) {
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: waiting ? Colors.white : VigilColors.safeBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: VigilColors.line),
        ),
        child: Row(
          children: [
            if (_sending)
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            else
              Icon(
                waiting ? Icons.hourglass_top : Icons.directions_run,
                color: waiting ? VigilColors.muted : VigilColors.green,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  /// You (red pin) and everyone coming (their initial), live.
  Widget _helpersMap(LatLng? me, List<AlertHelper> helpers) {
    final start = me ??
        helpers.where((h) => h.hasPosition).map((h) => LatLng(h.lat!, h.lng!)).first;
    return Semantics(
      label: 'Map of you and the people coming to help',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 240,
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: start,
              initialZoom: 15,
              minZoom: vigilMinZoom,
              maxZoom: vigilMaxZoom,
              cameraConstraint: vigilWorldConstraint,
              onMapReady: () {
                _mapReady = true;
                _fittedFor = const {};
                _fitMapIfNew();
              },
            ),
            children: [
              const VigilTiles(),
              MarkerLayer(markers: [
                if (me != null)
                  Marker(
                    point: me,
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: const Icon(Icons.location_on, size: 44, color: VigilColors.sos),
                  ),
                for (final h in helpers)
                  if (h.hasPosition)
                    Marker(
                      point: LatLng(h.lat!, h.lng!),
                      width: 40,
                      height: 40,
                      child: Builder(builder: (context) {
                        final (bg, fg) = avatarColorsFor(h.uid);
                        return Avatar(
                          letter: h.name.isEmpty ? '?' : h.name[0].toUpperCase(),
                          background: bg,
                          foreground: fg,
                          size: 40,
                          ring: Colors.white,
                        );
                      }),
                    ),
              ]),
              const VigilMapCredit(),
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton.filledTonal(
                    tooltip: 'Show everyone',
                    onPressed: _fitMap,
                    icon: const Icon(Icons.zoom_out_map),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actions() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 60,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: VigilColors.sos,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            onPressed: _callEmergency,
            icon: const Icon(Icons.call),
            label: Text(appSettings.emergencyContacts.isEmpty
                ? 'Call emergency (${appSettings.emergencyNumber})'
                : 'Call for help'),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: VigilColors.ink,
              side: const BorderSide(color: Color(0xFFCCD2C9), width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            onPressed: _safe,
            child: const Text("I'm safe now"),
          ),
        ),
      ],
    );
  }

  /// A helper marked the user as safe: "Are you safe?" Yes closes, No sends again.
  Widget _safeQuestion() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: VigilColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$_markedSafeBy marked you as safe', style: display(20)),
          const SizedBox(height: 4),
          const Text('Are you safe?', style: TextStyle(fontSize: 15, color: VigilColors.muted)),
          const SizedBox(height: 14),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: VigilColors.green,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              onPressed: _close,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text("Yes, I'm safe"),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: VigilColors.sos,
                side: const BorderSide(color: Color(0xFFF3B49A), width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              onPressed: _sendAgain,
              icon: const Icon(Icons.sos),
              label: const Text('No, I still need help'),
            ),
          ),
        ],
      ),
    );
  }
}
