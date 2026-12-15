import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_navigator.dart';
import '../services/location_service.dart';
import '../state/app_settings.dart';
import '../theme.dart';

/// Map tiles shared by every map in the app.
///
/// * Street view: Esri World Street Map, with place names in English.
/// * Satellite view: Esri World Imagery with English place names and roads on top.
///
/// The choice is saved in [AppSettings.satelliteMap].
class VigilTiles extends StatelessWidget {
  const VigilTiles({super.key});

  static const _ua = 'com.zaidmuzaffar.vigil';
  static const _esri = 'https://server.arcgisonline.com/ArcGIS/rest/services';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) {
        if (!appSettings.satelliteMap) {
          return TileLayer(
            urlTemplate: '$_esri/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
            userAgentPackageName: _ua,
            maxNativeZoom: 18,
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            TileLayer(
              urlTemplate: '$_esri/World_Imagery/MapServer/tile/{z}/{y}/{x}',
              userAgentPackageName: _ua,
              // Many places (e.g. outside big cities) have no photos beyond zoom 17.
              // Zooming further stretches these instead of showing "Map data not yet available".
              maxNativeZoom: 17,
            ),
            TileLayer(
              urlTemplate: '$_esri/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
              userAgentPackageName: _ua,
              maxNativeZoom: 18,
            ),
            TileLayer(
              urlTemplate: '$_esri/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
              userAgentPackageName: _ua,
              maxNativeZoom: 18,
            ),
          ],
        );
      },
    );
  }
}

/// Small credit line required by the map provider.
class VigilMapCredit extends StatelessWidget {
  const VigilMapCredit({super.key});

  @override
  Widget build(BuildContext context) {
    // Own small label (flutter_map's widget adds its own name in front).
    return const Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: EdgeInsets.all(6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xB3FFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text('© Esri, © OpenStreetMap', style: TextStyle(fontSize: 9, color: Color(0xFF333333))),
          ),
        ),
      ),
    );
  }
}

/// Opens turn-by-turn directions to a place in a maps app.
///
/// Android: Google Maps. iPhone: Apple Maps, or a choice between Apple Maps
/// and Google Maps when Google Maps is installed.
Future<bool> openDirections(double lat, double lng) async {
  final google = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving');
  if (kIsWeb || !Platform.isIOS) return launchUrl(google, mode: LaunchMode.externalApplication);

  final apple = Uri.parse('https://maps.apple.com/?daddr=$lat,$lng&dirflg=d');
  final googleApp = Uri.parse('comgooglemaps://?daddr=$lat,$lng&directionsmode=driving');
  var hasGoogle = false;
  try {
    hasGoogle = await canLaunchUrl(googleApp); // needs comgooglemaps in LSApplicationQueriesSchemes
  } catch (_) {}
  if (!hasGoogle) return launchUrl(apple, mode: LaunchMode.externalApplication);

  final context = appNavigatorKey.currentContext;
  if (context == null || !context.mounted) return launchUrl(apple, mode: LaunchMode.externalApplication);
  final choice = await showModalBottomSheet<Uri>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Get directions with', style: display(20)),
          ),
          ListTile(
            leading: const Icon(Icons.map_outlined, color: VigilColors.green),
            title: const Text('Apple Maps'),
            onTap: () => Navigator.pop(context, apple),
          ),
          ListTile(
            leading: const Icon(Icons.directions, color: VigilColors.green),
            title: const Text('Google Maps'),
            onTap: () => Navigator.pop(context, googleApp),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null) return true; // closed without choosing: not an error
  return launchUrl(choice, mode: LaunchMode.externalApplication);
}

/// Stops the map at the top and bottom of the world. Sideways it keeps going
/// round, like a globe, so it never gets stuck at an edge. The minimum zoom
/// keeps the world wider than the screen, so only one copy is ever in view.
final CameraConstraint vigilWorldConstraint = CameraConstraint.containLatitude(-85, 85);

/// Smallest and largest zoom used by Vigil's maps.
const double vigilMinZoom = 3;
const double vigilMaxZoom = 19;

/// Round button that switches between street and satellite view.
class MapStyleButton extends StatelessWidget {
  const MapStyleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) {
        final satellite = appSettings.satelliteMap;
        return Material(
          color: Colors.white,
          shape: const CircleBorder(),
          elevation: 2,
          child: IconButton(
            tooltip: satellite ? 'Show street map' : 'Show satellite view',
            icon: Icon(satellite ? Icons.map_outlined : Icons.satellite_alt_outlined, color: VigilColors.green),
            onPressed: () => appSettings.satelliteMap = !satellite,
          ),
        );
      },
    );
  }
}

/// Where this phone is, shown as a blue dot after "My location" is pressed.
final ValueNotifier<LatLng?> myMapPosition = ValueNotifier<LatLng?>(null);

/// Finds this phone's position: the live one if location sharing is on,
/// otherwise a fresh reading. Returns null (with a message) if location is off.
Future<LatLng?> findMyLocation(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final live = LocationService.instance.lastPosition;
  if (live != null) return LatLng(live.latitude, live.longitude);
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      messenger.showSnackBar(const SnackBar(content: Text('Turn on Location on your phone first.')));
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      messenger.showSnackBar(const SnackBar(content: Text('Allow Vigil to use your location in Settings.')));
      return null;
    }
    final last = await Geolocator.getLastKnownPosition();
    final p = last ??
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
        );
    return LatLng(p.latitude, p.longitude);
  } catch (e) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not find your location. Try again outside.')));
    return null;
  }
}

/// Round button that moves the map to where you are.
class MyLocationButton extends StatefulWidget {
  const MyLocationButton({super.key, required this.map});

  final MapController map;

  @override
  State<MyLocationButton> createState() => _MyLocationButtonState();
}

class _MyLocationButtonState extends State<MyLocationButton> with TickerProviderStateMixin {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    final point = await findMyLocation(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (point == null) return;
    myMapPosition.value = point;
    try {
      final zoom = widget.map.camera.zoom;
      unawaited(flyTo(widget.map, this, point, zoom < 16 ? 16 : zoom));
    } catch (_) {
      // Map not shown yet.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        tooltip: 'My location',
        onPressed: _busy ? null : _go,
        icon: _busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.my_location, color: VigilColors.green),
      ),
    );
  }
}

/// Blue dot for this phone, once "My location" has found it. Put it in a FlutterMap's children.
class MyLocationDot extends StatelessWidget {
  const MyLocationDot({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LatLng?>(
      valueListenable: myMapPosition,
      builder: (context, point, _) {
        if (point == null) return const SizedBox.shrink();
        return MarkerLayer(markers: [
          Marker(
            point: point,
            width: 28,
            height: 28,
            child: Semantics(
              label: 'You are here',
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2F7DE1),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  boxShadow: const [BoxShadow(color: Color(0x552F7DE1), blurRadius: 10, spreadRadius: 4)],
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// Moves the map smoothly to [target], like a short flight: it slides
/// towards the place (zooming out a little on long trips) and zooms in at
/// the end. With "reduce motion" on, it jumps straight there.
Future<void> flyTo(MapController map, TickerProvider vsync, LatLng target, double zoom) async {
  final MapCamera camera;
  try {
    camera = map.camera;
  } catch (_) {
    return; // map not shown yet
  }
  final context = appNavigatorKey.currentContext;
  final still = context != null && MediaQuery.maybeDisableAnimationsOf(context) == true;
  if (still) {
    map.move(target, zoom);
    return;
  }

  final from = camera.center;
  final fromZoom = camera.zoom;
  // Go the short way round the world.
  var dLng = target.longitude - from.longitude;
  if (dLng > 180) dLng -= 360;
  if (dLng < -180) dLng += 360;
  final dLat = target.latitude - from.latitude;

  // How far, in screen terms: zoom out more for longer trips.
  final degrees = math.sqrt(dLat * dLat + dLng * dLng);
  final pixelsAway = degrees * 256 * math.pow(2, fromZoom) / 360;
  final dip = pixelsAway > 1200 ? math.min(4.0, math.log(pixelsAway / 1200) / math.ln2 + 1) : 0.0;

  final ms = (500 + math.min(900, pixelsAway / 6)).round();
  final controller = AnimationController(vsync: vsync, duration: Duration(milliseconds: ms));
  final curve = CurvedAnimation(parent: controller, curve: Curves.easeInOutCubic);

  double wrap(double lng) => ((lng + 180) % 360 + 360) % 360 - 180;

  controller.addListener(() {
    final t = curve.value;
    final lat = from.latitude + dLat * t;
    final lng = wrap(from.longitude + dLng * t);
    // Zoom: straight line between start and end, minus a dip in the middle.
    final z = fromZoom + (zoom - fromZoom) * t - dip * math.sin(math.pi * t);
    try {
      map.move(LatLng(lat.clamp(-85.0, 85.0), lng), z.clamp(vigilMinZoom, vigilMaxZoom));
    } catch (_) {
      controller.stop();
    }
  });
  try {
    await controller.forward().orCancel;
  } catch (_) {
    // Stopped (e.g. the screen closed).
  } finally {
    controller.dispose();
  }
}
