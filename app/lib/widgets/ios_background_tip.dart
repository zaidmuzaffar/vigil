import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../state/app_settings.dart';
import '../theme.dart';

/// iPhone only: explains what keeps alerts working while Vigil is in the
/// background, and links to the setting. iOS pauses apps in the background
/// unless they are using location, so "Always" location plus Live location
/// keeps fall detection and circle alerts running.
class IosBackgroundTip extends StatefulWidget {
  const IosBackgroundTip({super.key});

  @override
  State<IosBackgroundTip> createState() => _IosBackgroundTipState();
}

class _IosBackgroundTipState extends State<IosBackgroundTip> with WidgetsBindingObserver {
  LocationPermission? _permission;

  bool get _isIos => !kIsWeb && Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (!_isIos) return;
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    if (_isIos) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the Settings app: look again.
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final p = await Geolocator.checkPermission();
    if (mounted) setState(() => _permission = p);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isIos || _permission == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) {
        final always = _permission == LocationPermission.always;
        final locationOn = appSettings.liveLocation && !appSettings.sharingPaused;
        if (always && locationOn) return const SizedBox.shrink();
        final text = !locationOn
            ? 'Live location is off. On iPhone, Vigil only keeps running in the background while it shares '
                'location, so alerts from your circle and fall detection stop when you leave the app.'
            : 'Set location to "Always" so alerts from your circle and fall detection keep working when '
                'Vigil is in the background.';
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1EA),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFF3B49A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_paused_outlined, color: VigilColors.sosDark),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      locationOn ? 'Alerts may not reach you in the background' : 'Background alerts are off',
                      style: const TextStyle(fontWeight: FontWeight.w700, color: VigilColors.sosDark),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(text, style: const TextStyle(fontSize: 13, height: 1.45)),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: locationOn
                    ? TextButton(onPressed: Geolocator.openAppSettings, child: const Text('Open Settings'))
                    : TextButton(
                        onPressed: () {
                          appSettings.liveLocation = true;
                          if (appSettings.sharingPaused) appSettings.resumeSharing();
                        },
                        child: const Text('Turn on Live location'),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
