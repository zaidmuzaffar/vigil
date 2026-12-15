import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:vibration/vibration.dart';

/// Strong vibration plus a looping siren, used for fall alerts and SOS.
/// One shared instance, so the alarm keeps going when the screen changes
/// from the countdown to the help screen.
///
/// Like an alarm clock, the siren plays on the phone's alarm channel at full
/// volume, and pressing the volume buttons does not make it quieter. It ends
/// only from the app (I'm OK, Silence alarm, I'm safe, I'm on my way). The
/// user's volume is put back afterwards.
class AlarmService {
  AlarmService._();

  static final AlarmService instance = AlarmService._();

  final AudioPlayer _player = AudioPlayer();
  bool _running = false;
  double? _volumeBefore;
  StreamSubscription<double>? _volumeWatch;
  Timer? _buzzTimer;

  /// Whether the alarm is sounding right now.
  bool get isRunning => _running;

  static AudioStream get _stream => AudioStream.alarm; // Android; ignored on iPhone

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _startVibration();
    await _forceFullVolume();
    try {
      await _player.setAudioContext(AudioContext(
        // Android: the alarm channel, like the clock app (not media volume).
        android: const AudioContextAndroid(
          usageType: AndroidUsageType.alarm,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.gainTransient,
          stayAwake: true,
        ),
        // iPhone: "playback" also sounds when the side switch is on silent.
        iOS: AudioContextIOS(category: AVAudioSessionCategory.playback),
      ));
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(1.0);
      await _player.play(AssetSource('sounds/alarm.wav'));
    } catch (e) {
      debugPrint('Alarm sound failed: $e');
    }
  }

  bool get _ios => !kIsWeb && Platform.isIOS;

  /// Strong buzzing until [stop].
  ///
  /// Android plays a repeating pattern itself. iPhone ignores patterns and
  /// "repeat" (one short buzz only), so there a timer buzzes every second.
  Future<void> _startVibration() async {
    try {
      if (_ios) {
        _buzz();
        _buzzTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) {
          if (_running) _buzz();
        });
      } else {
        // Long buzzes with short gaps; repeat: 1 loops the pattern from the first buzz.
        await Vibration.vibrate(pattern: [0, 900, 300, 900, 300], intensities: [0, 255, 0, 255, 0], repeat: 1);
      }
    } catch (e) {
      debugPrint('Vibration failed: $e');
    }
  }

  void _buzz() {
    try {
      unawaited(Vibration.vibrate(duration: 800));
    } catch (_) {}
    unawaited(HapticFeedback.heavyImpact());
  }

  /// One strong buzz, e.g. to confirm an SOS was sent (no sound).
  Future<void> buzzOnce() async {
    try {
      if (_ios) {
        _buzz();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        _buzz();
      } else {
        await Vibration.vibrate(pattern: [0, 500, 150, 500], intensities: [0, 255, 0, 255]);
      }
    } catch (e) {
      debugPrint('Vibration failed: $e');
    }
  }

  /// Turns the volume all the way up and keeps it there while the alarm runs.
  Future<void> _forceFullVolume() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      FlutterVolumeController.updateShowSystemUI(false);
      _volumeBefore = await FlutterVolumeController.getVolume(stream: _stream);
      await FlutterVolumeController.setVolume(1.0, stream: _stream);
      _volumeWatch = FlutterVolumeController.addListener(
        (volume) {
          // Volume buttons pressed during the alarm: turn it back up.
          if (_running && volume < 0.99) {
            unawaited(FlutterVolumeController.setVolume(1.0, stream: _stream));
          }
        },
        stream: _stream,
        emitOnStart: false,
      );
    } catch (e) {
      debugPrint('Could not set the alarm volume: $e');
    }
  }

  Future<void> _restoreVolume() async {
    try {
      await _volumeWatch?.cancel();
      _volumeWatch = null;
      FlutterVolumeController.removeListener();
      final before = _volumeBefore;
      _volumeBefore = null;
      if (before != null) await FlutterVolumeController.setVolume(before, stream: _stream);
      FlutterVolumeController.updateShowSystemUI(true);
    } catch (e) {
      debugPrint('Could not restore the volume: $e');
    }
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _buzzTimer?.cancel();
    _buzzTimer = null;
    try {
      await Vibration.cancel();
    } catch (e) {
      debugPrint('Stopping vibration failed: $e');
    }
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('Stopping alarm sound failed: $e');
    }
    await _restoreVolume();
  }
}
