import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../widgets/map_layers.dart';

import '../app_navigator.dart';
import '../services/alarm_service.dart';
import '../services/alert_service.dart';
import '../services/help_tracker.dart';
import '../theme.dart';
import '../util/time_ago.dart';

/// Shown on a circle member's phone when someone else falls or sends SOS.
class IncomingAlertScreen extends StatefulWidget {
  const IncomingAlertScreen({super.key, required this.alert});

  final CircleAlert alert;

  @override
  State<IncomingAlertScreen> createState() => _IncomingAlertScreenState();
}

class _IncomingAlertScreenState extends State<IncomingAlertScreen> with WidgetsBindingObserver {
  late CircleAlert _alert = widget.alert;
  StreamSubscription<dynamic>? _sub;
  bool _responding = false;
  bool _responded = false;
  final _map = MapController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Opened for an alert that is already over (the "is safe" screen): no siren.
    // No siren if this user already said they are coming (e.g. reopening the alert).
    // An old alert (opened later from Home) is shown quietly too.
    if (widget.alert.active && _recent && widget.alert.helper(FirebaseAuth.instance.currentUser?.uid) == null) {
      AlarmService.instance.start();
    }
    _sub = widget.alert.ref.snapshots().listen((doc) {
      if (!mounted || !doc.exists) return;
      final updated = CircleAlert.fromDoc(doc);
      // Never go back from "safe" to "active" because of an older cached copy.
      if (!_alert.active && updated.active) return;
      setState(() => _alert = updated);
      // The green "is safe" screen stays until the user taps OK.
      if (!updated.active) AlarmService.instance.stop();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _map.dispose();
    AlarmService.instance.stop();
    super.dispose();
  }

  void _close() {
    final messenger = ScaffoldMessenger.of(context);
    final stillOpen = _alert.active;
    Navigator.of(context).pop();
    shellTab.value = 0; // Home, where the open alert is listed
    if (stillOpen) {
      messenger.showSnackBar(const SnackBar(
        content: Text('The alert is still open. Tap the red card on Home to open it again.'),
      ));
    }
  }

  /// Opens the Map tab on this person (the alert stays open).
  void _showOnMap() {
    mapFocusUid.value = _alert.uid;
    shellTab.value = 1;
    Navigator.of(context).pop();
  }

  String? get _myUid => FirebaseAuth.instance.currentUser?.uid;

  /// Whether the alert is new enough to sound the siren.
  bool get _recent {
    final t = widget.alert.createdAt;
    return t == null || DateTime.now().difference(t) < AlertService.ringFor;
  }

  /// This user's entry if they said they are coming.
  AlertHelper? get _me => _alert.helper(_myUid);

  bool get _helping => _responded || _me != null;

  /// iPhone: the siren cannot start while the app is in the background, so it
  /// starts when the user opens the app from the notification.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _alert.active && _recent && !_helping) {
      // Started over, because a start in the background may have stayed silent.
      unawaited(AlarmService.instance.stop().then((_) => AlarmService.instance.start()));
    }
  }

  Future<void> _arrived() async {
    setState(() => _responding = true);
    HelpTracker.instance.stop(_alert);
    try {
      await AlertService.instance.updateHelp(_alert, arrived: true);
    } catch (_) {
      _showError();
    } finally {
      if (mounted) setState(() => _responding = false);
    }
  }

  Future<void> _markSafe() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Is ${_alert.name} safe?'),
        content: const Text('This ends the alert for everyone in the circle. They will see that you marked it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Yes, they are safe')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _responding = true);
    try {
      await AlertService.instance.markSafeByHelper(_alert);
    } catch (_) {
      _showError();
    } finally {
      if (mounted) setState(() => _responding = false);
    }
  }

  void _showError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not send. Check your internet.')));
  }

  /// Who is coming, how far away they are, and who has reached them.
  Widget _helpersList(CircleAlert a) {
    final helpers = a.helpers;
    if (helpers.isEmpty && a.responders.isEmpty) return const SizedBox.shrink();
    final rows = helpers.isNotEmpty
        ? [
            for (final h in helpers)
              (
                h.uid == _myUid ? 'You' : h.name,
                // "You are on the way", "Ali is on the way", "Ali reached them".
                h.arrived ? h.statusText : '${h.uid == _myUid ? 'are' : 'is'} ${h.statusText}',
                h.arrived,
              ),
          ]
        : [for (final n in a.responders) (n, 'is on the way', false)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (name, status, arrived) in rows.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(arrived ? Icons.where_to_vote : Icons.directions_run, size: 18, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: ' $status'),
                      ]),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          if (rows.length > 3)
            Text('and ${rows.length - 3} more', style: const TextStyle(color: VigilColors.sosText, fontSize: 13)),
        ],
      ),
    );
  }

  /// The big button: "I'm on my way" -> "I've reached them" -> "Mark as safe".
  Widget _mainButton(CircleAlert a) {
    final me = _me;
    IconData icon;
    String label;
    VoidCallback action;
    if (!_helping) {
      icon = Icons.directions_run;
      label = "I'm on my way";
      action = _onMyWay;
    } else if (me != null && me.arrived) {
      icon = Icons.verified_user;
      label = 'Mark ${a.name} as safe';
      action = _markSafe;
    } else {
      icon = Icons.where_to_vote;
      label = "I've reached them";
      action = _arrived;
    }
    return SizedBox(
      height: 64,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF7C2D12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        onPressed: _responding ? null : action,
        icon: _responding
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
            : Icon(icon),
        label: Text(label, overflow: TextOverflow.fade, softWrap: false),
      ),
    );
  }

  Widget _mapButton(IconData icon, String label, VoidCallback onPressed) {
    return SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: const Color(0x33FFFFFF),
          side: const BorderSide(color: Color(0xFFF3B49A)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  Future<void> _onMyWay() async {
    setState(() => _responding = true);
    AlarmService.instance.stop();
    try {
      await AlertService.instance.respond(_alert);
      if (mounted) setState(() => _responded = true);
      // Sends the distance from now on, and "reached" when close.
      unawaited(HelpTracker.instance.start(_alert));
    } catch (e) {
      _showError();
    } finally {
      if (mounted) setState(() => _responding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _alert;
    final isFall = a.type == AlertType.fall;
    final title = !a.active
        ? '${a.name} is safe'
        : isFall
            ? '${a.name} may have fallen'
            : '${a.name} sent an SOS';
    final background = a.active ? const Color(0xFF7C2D12) : VigilColors.green;

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(a.active ? (isFall ? Icons.monitor_heart_outlined : Icons.sos) : Icons.check_circle,
                      color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    a.active ? (isFall ? 'FALL ALERT' : 'SOS') : 'RESOLVED',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                  ),
                  const Spacer(),
                  Text(timeAgo(a.createdAt), style: const TextStyle(color: VigilColors.sosText)),
                ],
              ),
              const SizedBox(height: 20),
              Text(title, style: display(32, color: Colors.white).copyWith(height: 1.1)),
              const SizedBox(height: 8),
              Text(
                a.active
                    ? (isFall
                        ? "Vigil detected a fall and they didn't respond to the check."
                        : 'They pressed the SOS button.')
                    : a.resolvedByUid == _myUid && a.resolvedByHelper
                        ? 'You marked them as safe.'
                        : a.resolvedText,
                style: const TextStyle(color: VigilColors.sosText, fontSize: 15, height: 1.45),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: a.hasPosition
                      ? FlutterMap(
                          mapController: _map,
                          options: MapOptions(
                            minZoom: vigilMinZoom,
                            maxZoom: vigilMaxZoom,
                            cameraConstraint: vigilWorldConstraint,
                            initialCenter: LatLng(a.lat!, a.lng!),
                            initialZoom: 16,
                          ),
                          children: [
                            const VigilTiles(),
                            MarkerLayer(markers: [
                              Marker(
                                point: LatLng(a.lat!, a.lng!),
                                width: 48,
                                height: 48,
                                child: const Icon(Icons.location_on, size: 48, color: VigilColors.sos),
                              ),
                            ]),
                            const MyLocationDot(),
                            const VigilMapCredit(),
                            Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const MapStyleButton(),
                                    const SizedBox(height: 10),
                                    MyLocationButton(map: _map),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : const ColoredBox(
                          color: Color(0xFF9A3412),
                          child: Center(
                            child: Text('Location not available',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          ),
                        ),
                ),
              ),
              if (a.hasPosition) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _mapButton(Icons.directions, 'Directions', () => openDirections(a.lat!, a.lng!)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: _mapButton(Icons.map_outlined, 'Show on map', _showOnMap)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              _helpersList(a),
              if (a.active) _mainButton(a),
              const SizedBox(height: 10),
              if (a.active)
                SizedBox(
                  height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFF3B49A), width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _close,
                    child: const Text('Back to Vigil (alert stays open)'),
                  ),
                )
              else
                SizedBox(
                  height: 64,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: VigilColors.green,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    onPressed: _close,
                    icon: const Icon(Icons.check),
                    label: const Text('OK'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
