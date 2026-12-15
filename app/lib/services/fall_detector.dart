import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../state/app_settings.dart';

/// Runs the trained fall model on the phone's motion sensors.
///
/// Same preparation as in the training notebook:
///   50 Hz samples of [acceleration magnitude in g, rotation magnitude in rad/s],
///   a window of 128 samples (2.56 s), checked every 25 samples (0.5 s).
/// Nothing leaves the phone; only the yes/no result is used.
class FallDetector extends ChangeNotifier {
  FallDetector._();

  static final FallDetector instance = FallDetector._();

  static const _modelAsset = 'assets/models/vigil_fall_model.tflite';
  static const _configAsset = 'assets/models/vigil_model_config.json';
  static const _gravity = 9.80665;

  // The model only runs when the window holds a real jolt. This skips almost
  // every check during normal use and saves battery.
  static const _impactGate = 1.6; // g

  // After an alert, wait before listening again.
  static const _cooldown = Duration(seconds: 60);

  Interpreter? _interpreter;
  int _window = 128;
  int _step = 25;
  double _baseThreshold = 0.5;
  String? _loadError;

  final List<List<double>> _buffer = [];
  int _sinceCheck = 0;
  double _latestGyro = 0;
  DateTime? _lastAlert;
  double? _lastProbability;

  /// While true the model is not run (e.g. while recording training data,
  /// so a practice fall onto a mattress does not alert the circle).
  bool paused = false;

  /// The 128 samples that caused the last alert, so a false alarm can be
  /// saved for retraining. Cleared once used.
  List<List<double>>? lastTriggerWindow;

  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  VoidCallback? _onFall;

  /// Whether the model is loaded and the sensors are being read.
  bool get running => _accSub != null;

  /// Error text if the model could not be loaded.
  String? get loadError => _loadError;

  /// Last model output (0 = daily activity, 1 = fall), for the Settings check.
  double? get lastProbability => _lastProbability;

  /// The alarm threshold after applying the user's sensitivity setting.
  double get threshold => switch (appSettings.sensitivity) {
        Sensitivity.low => _baseThreshold + (1 - _baseThreshold) * 0.5, // stricter
        Sensitivity.normal => _baseThreshold,
        Sensitivity.high => _baseThreshold * 0.6, // catches more
      };

  Future<void> _ensureLoaded() async {
    if (_interpreter != null) return;
    try {
      final config = jsonDecode(await rootBundle.loadString(_configAsset)) as Map<String, dynamic>;
      _window = (config['window_samples'] as num?)?.toInt() ?? 128;
      _step = (config['step_samples'] as num?)?.toInt() ?? 25;
      _baseThreshold = (config['alarm_threshold'] as num?)?.toDouble() ?? 0.5;
      _interpreter = await Interpreter.fromAsset(_modelAsset);
      _loadError = null;
    } catch (e) {
      _loadError = 'Could not load the fall model: $e';
      debugPrint(_loadError);
    }
    notifyListeners();
  }

  /// Starts listening. [onFall] is called once per detected fall.
  Future<void> start({required VoidCallback onFall}) async {
    _onFall = onFall;
    appSettings.addListener(_applySettings);
    await _ensureLoaded();
    _applySettings();
  }

  void stop() {
    appSettings.removeListener(_applySettings);
    _stopSensors();
  }

  void _applySettings() {
    if (appSettings.fallDetection && _interpreter != null) {
      _startSensors();
    } else {
      _stopSensors();
    }
  }

  void _startSensors() {
    if (_accSub != null) return;
    _buffer.clear();
    _sinceCheck = 0;
    _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
      (e) => _latestGyro = sqrt(e.x * e.x + e.y * e.y + e.z * e.z),
      onError: (Object e) => debugPrint('Gyroscope failed: $e'),
    );
    _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
      _onAccel,
      onError: (Object e) => debugPrint('Accelerometer failed: $e'),
    );
    notifyListeners();
  }

  void _stopSensors() {
    _accSub?.cancel();
    _gyroSub?.cancel();
    _accSub = null;
    _gyroSub = null;
    notifyListeners();
  }

  void _onAccel(AccelerometerEvent e) {
    final accG = sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / _gravity;
    _buffer.add([accG, _latestGyro]);
    if (_buffer.length > _window) _buffer.removeAt(0);
    _sinceCheck++;
    if (_buffer.length < _window || _sinceCheck < _step) return;
    _sinceCheck = 0;
    if (paused) return;

    final last = _lastAlert;
    if (last != null && DateTime.now().difference(last) < _cooldown) return;
    if (!_buffer.any((s) => s[0] > _impactGate)) return;

    final p = predict(_buffer);
    if (p >= threshold) {
      _lastAlert = DateTime.now();
      lastTriggerWindow = [for (final s in _buffer) List<double>.from(s)];
      _buffer.clear();
      _onFall?.call();
    }
  }

  /// Runs the model on one window of [acc g, gyro rad/s] samples.
  double predict(List<List<double>> window) {
    final interpreter = _interpreter;
    if (interpreter == null) return 0;
    final input = [window.map((s) => [s[0], s[1]]).toList()];
    final output = [
      [0.0],
    ];
    interpreter.run(input, output);
    _lastProbability = output[0][0];
    return _lastProbability!;
  }

  /// Feeds two made-up windows to the model, to check it works on this phone.
  Future<({double still, double fall})?> selfTest() async {
    await _ensureLoaded();
    if (_interpreter == null) return null;
    final r = Random(1);
    final still = List.generate(_window, (_) => [1.0 + r.nextDouble() * 0.02, r.nextDouble() * 0.05]);
    final fall = List.generate(_window, (i) {
      if (i < 40) return [1.0 + r.nextDouble() * 0.05, r.nextDouble() * 0.1]; // walking about
      if (i < 62) return [0.25 + r.nextDouble() * 0.1, 2.5 + r.nextDouble()]; // free fall, spinning
      if (i < 68) return [4.5 + r.nextDouble(), 3.5 + r.nextDouble()]; // impact
      return [1.0 + r.nextDouble() * 0.03, r.nextDouble() * 0.05]; // lying still
    });
    return (still: predict(still), fall: predict(fall));
  }
}
