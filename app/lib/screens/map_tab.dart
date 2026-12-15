import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../widgets/map_layers.dart';

import '../app_navigator.dart';
import '../services/circle_service.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../util/time_ago.dart';
import '../widgets/avatar.dart';
import '../widgets/circle_ui.dart';
import '../widgets/member_sheet.dart';
import 'home_tab.dart' show avatarColorsFor;
import 'invite_screen.dart';

/// Live map of the user's circle (OpenStreetMap, free, no API key).
class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> with TickerProviderStateMixin {
  static const _fallbackCenter = LatLng(31.5204, 74.3587); // used only until a GPS fix arrives

  final _map = MapController();
  bool _mapReady = false;
  bool _centeredOnce = false;
  Map<String, MemberLocation> _locations = {};
  StreamSubscription<Map<String, MemberLocation>>? _sub;

  // What the map shows: everyone, one circle, or one person.
  List<Circle> _circles = const [];
  StreamSubscription<List<Circle>>? _circlesSub;
  String? _circleFilter; // circle id
  String? _personFilter; // uid

  Circle? get _filterCircle {
    for (final c in _circles) {
      if (c.id == _circleFilter) return c;
    }
    return null;
  }

  bool _visible(String uid) {
    if (_personFilter != null) return uid == _personFilter;
    final c = _filterCircle;
    if (c != null) return c.memberIds.contains(uid);
    return true;
  }

  String get _filterLabel {
    if (_personFilter != null) return 'Only ${_locations[_personFilter]?.name ?? 'one person'}';
    return _filterCircle?.name ?? 'Everyone';
  }

  void _setFilter({String? circle, String? person}) {
    setState(() {
      _circleFilter = circle;
      _personFilter = person;
    });
    _fitShown();
  }

  /// Zooms so everyone now shown fits on the screen.
  void _fitShown() {
    if (!_mapReady) return;
    final points = [
      for (final m in _locations.values)
        if (m.hasPosition && _visible(m.uid)) LatLng(m.lat!, m.lng!),
    ];
    if (points.isEmpty) return;
    if (points.length == 1) {
      unawaited(flyTo(_map, this, points.first, 16));
      return;
    }
    _map.fitCamera(CameraFit.coordinates(
      coordinates: points,
      padding: const EdgeInsets.fromLTRB(60, 140, 60, 320),
      maxZoom: 16,
    ));
  }

  final _service = LocationService.instance;

  @override
  void initState() {
    super.initState();
    _sub = _service.circleLocations().listen((locs) {
      if (!mounted) return;
      setState(() => _locations = locs);
      _onFocusRequest(); // in case Home asked before the locations arrived
    });
    _service.addListener(_onMyPosition);
    mapFocusUid.addListener(_onFocusRequest);
    _circlesSub = CircleService.instance.myCircles().listen((list) {
      if (mounted) setState(() => _circles = list);
    }, onError: (Object _) {});
  }

  /// Home asked to show someone on the map.
  void _onFocusRequest() {
    final uid = mapFocusUid.value;
    final m = uid == null ? null : _locations[uid];
    if (m == null || !m.hasPosition) return;
    mapFocusUid.value = null;
    // Show only that person, so they are easy to find; "Everyone" brings the rest back.
    setState(() {
      _personFilter = uid;
      _circleFilter = null;
    });
    _moveTo(LatLng(m.lat!, m.lng!));
  }

  void _openMember(MemberLocation m) {
    showMemberSheet(
      context,
      m,
      colors: avatarColorsFor(m.uid),
      onShowOnMap: m.hasPosition ? () => _moveTo(LatLng(m.lat!, m.lng!)) : null,
    );
  }

  @override
  void dispose() {
    _service.removeListener(_onMyPosition);
    mapFocusUid.removeListener(_onFocusRequest);
    _sub?.cancel();
    _circlesSub?.cancel();
    _map.dispose();
    super.dispose();
  }

  void _onMyPosition() {
    if (!mounted) return;
    setState(() {});
    final p = _service.lastPosition;
    if (p != null && _mapReady && !_centeredOnce) {
      _centeredOnce = true;
      _map.move(LatLng(p.latitude, p.longitude), 15);
    }
  }

  void _moveTo(LatLng point) {
    if (_mapReady) unawaited(flyTo(_map, this, point, 16));
  }

  @override
  Widget build(BuildContext context) {
    final me = _service.lastPosition;
    final myPoint = me == null ? null : LatLng(me.latitude, me.longitude);
    final shown = _locations.values.where((m) => m.hasPosition && _visible(m.uid)).toList();
    final people = _locations.values.where((m) => _visible(m.uid)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            minZoom: vigilMinZoom,
            maxZoom: vigilMaxZoom,
            cameraConstraint: vigilWorldConstraint,
            initialCenter: myPoint ?? (shown.isNotEmpty ? LatLng(shown.first.lat!, shown.first.lng!) : _fallbackCenter),
            initialZoom: myPoint != null || shown.isNotEmpty ? 15 : 11,
            onMapReady: () {
              _mapReady = true;
              if (myPoint != null) _centeredOnce = true;
            },
          ),
          children: [
            const VigilTiles(),
            MarkerLayer(
              markers: [
                for (final m in shown)
                  Marker(
                    point: LatLng(m.lat!, m.lng!),
                    width: 120,
                    height: 82,
                    child: GestureDetector(onTap: () => _openMember(m), child: _PersonPin(member: m)),
                  ),
                if (myPoint != null)
                  Marker(point: myPoint, width: 30, height: 30, child: const _MeDot()),
              ],
            ),
            // Blue dot from the "My location" button, when live location is off.
            if (myPoint == null) const MyLocationDot(),
            const VigilMapCredit(),
          ],
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Flexible(
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    elevation: 2,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: _chooseFilter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _personFilter != null
                                  ? Icons.person_pin_circle_outlined
                                  : (_circleFilter != null ? Icons.groups_outlined : Icons.public),
                              size: 20,
                              color: VigilColors.green,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(_filterLabel,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: display(16)),
                            ),
                            const Icon(Icons.expand_more, color: VigilColors.muted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Spacer(),
                const MapStyleButton(),
                const SizedBox(width: 10),
                Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 2,
                  child: IconButton(
                    tooltip: 'Invite to circle',
                    icon: const Icon(Icons.person_add_alt),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => InviteScreen(circleId: _filterCircle?.id, circleName: _filterCircle?.name))),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 16,
          bottom: _sheetHeight(people.length) + 16,
          child: MyLocationButton(map: _map),
        ),
        Align(alignment: Alignment.bottomCenter, child: _sheet(people)),
      ],
    );
  }

  /// Bottom sheet: Everyone, one of the circles, or search for one person.
  Future<void> _chooseFilter() async {
    final everyone = _locations.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (context) => _FilterSheet(
        circles: _circles,
        people: everyone,
        selectedCircle: _circleFilter,
        selectedPerson: _personFilter,
        onEveryone: () => _setFilter(),
        onCircle: (id) => _setFilter(circle: id),
        onPerson: (uid) => _setFilter(person: uid),
      ),
    );
  }

  double _sheetHeight(int count) => count == 0 ? 170 : (96.0 + 64.0 * count.clamp(1, 3));

  Widget _sheet(List<MemberLocation> people) {
    return Container(
      height: _sheetHeight(people.length),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: Color(0x1A14201C), blurRadius: 20, offset: Offset(0, -4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xFFD5D9D2), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 10),
          _myStatusLine(),
          const SizedBox(height: 6),
          if (people.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No one in your circle is sharing yet. Invite someone, or wait until they open Vigil.',
                style: TextStyle(fontSize: 14, height: 1.45, color: VigilColors.muted),
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final m in people)
                    Builder(builder: (context) {
                      final (bg, fg) = avatarColorsFor(m.uid);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Avatar(
                          letter: m.name.isEmpty ? '?' : m.name[0].toUpperCase(),
                          background: bg,
                          foreground: fg,
                        ),
                        title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(_describe(m)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BatteryChip(member: m),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: () {
                          if (m.hasPosition) _moveTo(LatLng(m.lat!, m.lng!));
                          _openMember(m);
                        },
                      );
                    }),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _describe(MemberLocation m) {
    if (!m.sharing) return 'Location paused';
    final speed = m.moving ? ' · ${m.speedKmh!.round()} km/h' : '';
    return 'Updated ${timeAgo(m.updatedAt)}$speed';
  }

  Widget _myStatusLine() {
    const warn = Color(0xFF9A3412);
    final info = switch (_service.status) {
      LocationStatus.sharing => const _StatusInfo(Icons.location_on, 'You are sharing your location', VigilColors.safeText),
      LocationStatus.starting => const _StatusInfo(Icons.location_searching, 'Finding your location…', VigilColors.muted),
      LocationStatus.paused => const _StatusInfo(Icons.pause_circle_outline, 'Your sharing is paused', VigilColors.muted),
      LocationStatus.off => const _StatusInfo(Icons.location_off, 'Live location is off (Home)', VigilColors.muted),
      LocationStatus.noPermission =>
        const _StatusInfo(Icons.location_disabled, 'Vigil needs location permission', warn, _Fix.appSettings),
      LocationStatus.serviceDisabled =>
        const _StatusInfo(Icons.gps_off, 'Location (GPS) is turned off', warn, _Fix.gpsSettings),
      LocationStatus.error => const _StatusInfo(Icons.error_outline, 'Could not read your location', warn, _Fix.retry),
    };
    return Row(
      children: [
        Icon(info.icon, size: 18, color: info.color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(info.text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: info.color)),
        ),
        if (info.fix != null)
          TextButton(
            onPressed: () => _runFix(info.fix!),
            child: Text(switch (info.fix!) {
              _Fix.appSettings => 'Open settings',
              _Fix.gpsSettings => 'Turn on',
              _Fix.retry => 'Retry',
            }),
          ),
      ],
    );
  }

  Future<void> _runFix(_Fix fix) async {
    switch (fix) {
      case _Fix.appSettings:
        await Geolocator.openAppSettings();
      case _Fix.gpsSettings:
        await Geolocator.openLocationSettings();
      case _Fix.retry:
        break;
    }
    await _service.retry();
  }
}

enum _Fix { appSettings, gpsSettings, retry }

class _StatusInfo {
  const _StatusInfo(this.icon, this.text, this.color, [this.fix]);

  final IconData icon;
  final String text;
  final Color color;
  final _Fix? fix;
}

class _PersonPin extends StatelessWidget {
  const _PersonPin({required this.member});

  final MemberLocation member;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = avatarColorsFor(member.uid);
    final label = member.moving ? '${member.name} · ${member.speedKmh!.round()} km/h' : member.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Color(0x3314201C), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: Avatar(
            letter: member.name.isEmpty ? '?' : member.name[0].toUpperCase(),
            background: bg,
            foreground: fg,
            size: 48,
            ring: member.moving ? const Color(0xFF2F6FA3) : Colors.white,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: member.moving ? const Color(0xFF2F6FA3) : Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: member.moving ? Colors.white : VigilColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'You',
      child: Container(
        decoration: BoxDecoration(
          color: VigilColors.green,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
          boxShadow: const [BoxShadow(color: Color(0x4D17473A), spreadRadius: 8)],
        ),
      ),
    );
  }
}

/// Choose what the map shows.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.circles,
    required this.people,
    required this.selectedCircle,
    required this.selectedPerson,
    required this.onEveryone,
    required this.onCircle,
    required this.onPerson,
  });

  final List<Circle> circles;
  final List<MemberLocation> people;
  final String? selectedCircle;
  final String? selectedPerson;
  final VoidCallback onEveryone;
  final ValueChanged<String> onCircle;
  final ValueChanged<String> onPerson;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final people = widget.people.where((p) => q.isEmpty || p.name.toLowerCase().contains(q)).toList();
    final nothing = widget.selectedCircle == null && widget.selectedPerson == null;
    Widget check(bool on) => on ? const Icon(Icons.check_circle, color: VigilColors.green) : const SizedBox.shrink();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text('Show on the map', style: display(20)),
              ),
              ListTile(
                leading: const Icon(Icons.public, color: VigilColors.green),
                title: const Text('Everyone', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('People from all your circles'),
                trailing: check(nothing),
                onTap: () => _pick(widget.onEveryone),
              ),
              if (widget.circles.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 12, 4, 4),
                  child: Text('ONE CIRCLE',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VigilColors.muted, letterSpacing: 1.1)),
                ),
                for (final c in widget.circles)
                  ListTile(
                    leading: CircleIcon(circle: c, size: 40),
                    title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${c.size} ${c.size == 1 ? 'person' : 'people'}'),
                    trailing: check(widget.selectedCircle == c.id),
                    onTap: () => _pick(() => widget.onCircle(c.id)),
                  ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Text('ONE PERSON',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VigilColors.muted, letterSpacing: 1.1)),
              ),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search by name',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: VigilColors.ground,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 4),
              if (people.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Nobody with that name.', style: TextStyle(color: VigilColors.muted)),
                )
              else
                for (final p in people)
                  Builder(builder: (context) {
                    final (bg, fg) = avatarColorsFor(p.uid);
                    return ListTile(
                      leading: Avatar(
                        letter: p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
                        background: bg,
                        foreground: fg,
                        size: 40,
                      ),
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(p.hasPosition ? 'On the map' : 'No location to show'),
                      trailing: check(widget.selectedPerson == p.uid),
                      enabled: p.hasPosition,
                      onTap: () => _pick(() => widget.onPerson(p.uid)),
                    );
                  }),
            ],
          ),
        ),
      ),
    );
  }
}
