import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../widgets/map_layers.dart';

import '../services/location_service.dart';
import '../services/trail_service.dart';
import '../theme.dart';

/// Shows where a circle member has been on one day, as a line on the map.
class TrailScreen extends StatefulWidget {
  const TrailScreen({super.key, required this.member});

  final MemberLocation member;

  @override
  State<TrailScreen> createState() => _TrailScreenState();
}

class _TrailScreenState extends State<TrailScreen> {
  static const _line = Color(0xFFE8590C);

  final _map = MapController();
  int _daysAgo = 0;
  List<TrailPoint>? _points;
  TrailPoint? _selected;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _points = null;
      _selected = null;
    });
    final day = DateTime.now().subtract(Duration(days: _daysAgo));
    final points = await TrailService.instance.load(widget.member.uid, day, LocationService.instance.circleIds);
    if (!mounted) return;
    setState(() => _points = points);
    _fit();
  }

  /// Zooms the map so the whole path fits (once both the map and the path are ready).
  void _fit() {
    final points = _points;
    if (!_mapReady || points == null) return;
    if (points.length >= 2) {
      _map.fitCamera(CameraFit.coordinates(
        coordinates: [for (final p in points) LatLng(p.lat, p.lng)],
        padding: const EdgeInsets.fromLTRB(40, 40, 40, 200),
        maxZoom: 17,
      ));
    } else if (points.length == 1) {
      _map.move(LatLng(points.first.lat, points.first.lng), 16);
    }
  }

  String _dayLabel(int daysAgo) {
    if (daysAgo == 0) return 'Today';
    if (daysAgo == 1) return 'Yesterday';
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final d = DateTime.now().subtract(Duration(days: daysAgo));
    return '${names[d.weekday - 1]} ${d.day}';
  }

  String _time(DateTime t) => TimeOfDay.fromDateTime(t).format(context);

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final points = _points;
    final line = [for (final p in points ?? const <TrailPoint>[]) LatLng(p.lat, p.lng)];
    final center = line.isNotEmpty
        ? line.last
        : (m.lat != null ? LatLng(m.lat!, m.lng!) : const LatLng(31.5204, 74.3587));

    return Scaffold(
      appBar: AppBar(backgroundColor: VigilColors.ground, title: Text("${m.name}'s path")),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (var i = 0; i < TrailService.keepDays; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_dayLabel(i)),
                      selected: _daysAgo == i,
                      onSelected: (_) {
                        setState(() => _daysAgo = i);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    minZoom: vigilMinZoom,
                    maxZoom: vigilMaxZoom,
                    cameraConstraint: vigilWorldConstraint,
                    initialCenter: center,
                    initialZoom: 15,
                    onMapReady: () {
                      _mapReady = true;
                      _fit();
                    },
                  ),
                  children: [
                    const VigilTiles(),
                    if (line.length >= 2)
                      PolylineLayer(polylines: [
                        Polyline(points: line, strokeWidth: 5, color: _line),
                      ]),
                    MarkerLayer(markers: [
                      for (final p in points ?? const <TrailPoint>[])
                        Marker(
                          point: LatLng(p.lat, p.lng),
                          width: 28,
                          height: 28,
                          child: GestureDetector(
                            onTap: () => setState(() => _selected = p),
                            child: Center(
                              child: Container(
                                width: identical(p, _selected) ? 18 : 10,
                                height: identical(p, _selected) ? 18 : 10,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: _line, width: 3),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (line.isNotEmpty)
                        Marker(
                          point: line.first,
                          width: 34,
                          height: 34,
                          child: const _EndDot(color: VigilColors.green, icon: Icons.play_arrow),
                        ),
                      if (line.length >= 2)
                        Marker(
                          point: line.last,
                          width: 34,
                          height: 34,
                          child: const _EndDot(color: _line, icon: Icons.flag),
                        ),
                    ]),
                    const MyLocationDot(),
                    const VigilMapCredit(),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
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
                ),
                if (points == null) const Center(child: CircularProgressIndicator()),
                Align(alignment: Alignment.bottomCenter, child: _summary(points)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary(List<TrailPoint>? points) {
    final String text;
    if (points == null) {
      text = 'Loading…';
    } else if (points.isEmpty) {
      text = 'No path saved for ${_dayLabel(_daysAgo).toLowerCase()}. '
          'A path is only saved while ${widget.member.name} shares their location.';
    } else if (_selected != null) {
      text = 'Here at ${_time(_selected!.time)}';
    } else {
      text = '${points.length} places from ${_time(points.first.time)} to ${_time(points.last.time)}. '
          'Tap a dot to see the time.';
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x2214201C), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: Row(
        children: [
          const Icon(Icons.route, color: _line),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4))),
        ],
      ),
    );
  }
}

class _EndDot extends StatelessWidget {
  const _EndDot({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
      child: Icon(icon, size: 16, color: Colors.white),
    );
  }
}
