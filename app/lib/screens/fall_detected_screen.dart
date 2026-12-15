import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/alarm_service.dart';
import '../services/alert_service.dart';
import '../services/data_recorder.dart';
import '../services/fall_detector.dart';
import '../state/app_settings.dart';
import '../theme.dart';
import 'help_sent_screen.dart';

/// Shown right after a possible fall. If nobody taps "I'm OK" before the
/// countdown ends, help is sent automatically.
class FallDetectedScreen extends StatefulWidget {
  const FallDetectedScreen({super.key});

  @override
  State<FallDetectedScreen> createState() => _FallDetectedScreenState();
}

class _FallDetectedScreenState extends State<FallDetectedScreen> {
  static const _background = Color(0xFF7C2D12);

  /// On iPhone with the app in the background the user only gets a
  /// notification (no full screen), so they get at least a minute to answer.
  late final int _total = (!kIsWeb &&
          Platform.isIOS &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed &&
          appSettings.countdownSeconds < 60)
      ? 60
      : appSettings.countdownSeconds;
  late int _left = _total;
  Timer? _timer;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    AlarmService.instance.start();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (!mounted || _finished) return;
    if (_left <= 1) {
      _sendHelp();
      return;
    }
    setState(() => _left--);
  }

  /// Keeps the movement that set off this alert, so the model can learn from it.
  void _saveTrigger(String label) {
    final window = FallDetector.instance.lastTriggerWindow;
    FallDetector.instance.lastTriggerWindow = null;
    if (window == null || !appSettings.learnFromFalseAlarms) return;
    unawaited(DataRecorder.instance.saveWindow(window, label: label));
  }

  void _sendHelp() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    _saveTrigger('no_response');
    // The siren is only for the countdown; once help is asked for, this phone goes quiet.
    AlarmService.instance.stop();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HelpSentScreen(type: AlertType.fall)),
    );
  }

  void _imOk() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    _saveTrigger('false_alarm');
    AlarmService.instance.stop();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(const SnackBar(content: Text("Glad you're okay. No alert was sent.")));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The back button is disabled so the alert can only be answered on purpose.
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFF9A3412), borderRadius: BorderRadius.circular(20)),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.monitor_heart_outlined, size: 16, color: Colors.white),
                      SizedBox(width: 8),
                      Text('POSSIBLE FALL DETECTED',
                          style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text('Are you okay?', textAlign: TextAlign.center, style: display(40, color: Colors.white)),
                const SizedBox(height: 10),
                const Text(
                  "If you don't respond, we'll alert your circle with your location.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: VigilColors.sosText, fontSize: 16, height: 1.5),
                ),
                const Spacer(),
                Semantics(
                  liveRegion: true,
                  label: '$_left seconds left',
                  child: SizedBox(
                    width: 220,
                    height: 220,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.expand(
                          child: CircularProgressIndicator(
                            value: _left / _total,
                            strokeWidth: 14,
                            color: Colors.white,
                            backgroundColor: const Color(0xFF9A3412),
                          ),
                        ),
                        ExcludeSemantics(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$_left', style: display(76, color: Colors.white)),
                              const Text('seconds',
                                  style: TextStyle(color: VigilColors.sosText, fontSize: 14, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 76,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _background,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      textStyle: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    onPressed: _imOk,
                    icon: const Icon(Icons.check, size: 28),
                    label: const Text("I'm OK"),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 60,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFF3B49A), width: 2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    onPressed: _sendHelp,
                    child: const Text('Send help now'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
