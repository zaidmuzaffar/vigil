import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'fall_detector.dart';

/// One kind of movement the user can record.
class Activity {
  const Activity(this.id, this.title, this.hint, {this.isFall = false, this.placements = const ['pocket', 'hand', 'bag']});

  /// Short name used in the file name and the training data, e.g. "walking".
  final String id;
  final String title;
  final String hint;

  /// Whether this counts as a fall (class 1) for training.
  final bool isFall;

  /// Where the phone can sensibly be for this activity (the first is the usual one).
  final List<String> placements;
}

/// A saved CSV file with sensor data.
class Recording {
  const Recording({required this.file, required this.bytes, required this.modified});

  final File file;
  final int bytes;
  final DateTime modified;

  String get name => file.uri.pathSegments.last;

  /// The activity and phone place from the file name ("sit_hard_pocket_…csv"),
  /// or null for files saved by the app itself (false alarms).
  (String, String)? get pair {
    final ids = [for (final a in DataRecorder.activities) a.id]..sort((a, b) => b.length.compareTo(a.length));
    for (final id in ids) {
      if (!name.startsWith('${id}_')) continue;
      final place = name.substring(id.length + 1).split('_').first;
      if (DataRecorder.placements.contains(place)) return (id, place);
    }
    return null;
  }

  /// About how many seconds of data the file holds (one line per 20 ms).
  int get approxSeconds => (bytes / 70 / 50).round();
}

/// Records the phone's motion sensors to CSV files, to collect our own
/// training data with the phone in a pocket, hand or bag.
///
/// The fall model was trained on SisFall, where the sensor sits on the waist.
/// A phone in a trouser pocket moves differently, so these recordings are used
/// to fine-tune the model for real phones.
///
/// Each file has a few "#" lines describing the recording, then one row per
/// sample: time, raw acceleration and rotation on 3 axes, and the two
/// magnitudes the model uses (acceleration in g, rotation in rad/s).
/// Files stay on the phone until the user shares them.
class DataRecorder extends ChangeNotifier {
  DataRecorder._();

  static final DataRecorder instance = DataRecorder._();

  static const _gravity = 9.80665;

  static const activities = [
    Activity('walking', 'Walking', 'Walk normally for a minute'),
    Activity('stairs', 'Stairs', 'Walk up and down stairs'),
    Activity('jogging', 'Jogging', 'Jog or run on the spot', placements: ['pocket', 'hand']),
    Activity('sitting', 'Sit and stand', 'Sit down and stand up a few times', placements: ['pocket', 'hand']),
    Activity('sit_hard', 'Sit down hard', 'Drop onto a sofa or bed seat', placements: ['pocket', 'hand']),
    Activity('lie_down', 'Lie down', 'Lie down on a bed and get up', placements: ['pocket', 'hand']),
    Activity('phone_drop', 'Drop the phone', 'Drop it onto a bed or cushion', placements: ['hand']),
    Activity('fall_mattress', 'Practice fall', 'Fall onto a mattress, safely', isFall: true),
    // Everyday phone handling: the movements that set off false alarms most.
    Activity('phone_use', 'Using the phone', 'Text, scroll, type, take a call, watch a video, like every day.',
        placements: ['hand']),
    Activity('phone_pickup', 'Pick up and put down',
        'Pick the phone up from a table and put it down again, sometimes a bit hard.', placements: ['table']),
    Activity('phone_toss', 'Toss onto bed or sofa', 'Throw the phone gently onto a bed or sofa, pick it up, repeat.',
        placements: ['hand']),
    Activity('everyday', 'Normal day', 'Keep the phone with you and just go about your day (5–10 min).'),
  ];

  /// How many activity + phone place pairs there are to record.
  static int get totalPairs => activities.fold(0, (n, a) => n + a.placements.length);

  static const placements = ['pocket', 'hand', 'bag', 'table'];

  IOSink? _sink;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  double _gx = 0, _gy = 0, _gz = 0;
  DateTime? _startedAt;
  int _samples = 0;
  Activity? _activity;

  /// Whether a recording is running.
  bool get recording => _sink != null;

  /// Samples written so far in the current recording.
  int get samples => _samples;

  /// The activity being recorded, if any.
  Activity? get activity => _activity;

  /// Time since the current recording started.
  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  Future<Directory> _folder() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/recordings');
    await dir.create(recursive: true);
    return dir;
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Starts writing sensor samples to a new file.
  Future<void> start(Activity activity, String placement) async {
    if (recording) return;
    final now = DateTime.now();
    final file = File('${(await _folder()).path}/${activity.id}_${placement}_${_stamp(now)}.csv');
    final sink = file.openWrite();
    sink
      ..writeln('# Vigil movement recording')
      ..writeln('# activity=${activity.id}')
      ..writeln('# class=${activity.isFall ? 'fall' : 'daily'}')
      ..writeln('# placement=$placement')
      ..writeln('# started=${now.toIso8601String()}')
      ..writeln('# device=${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
      ..writeln('# units: ax..az m/s^2, gx..gz rad/s, acc_g = |a| / 9.80665, gyro = |g| rad/s')
      ..writeln('t_ms,ax,ay,az,gx,gy,gz,acc_g,gyro');
    _sink = sink;
    _activity = activity;
    _startedAt = now;
    _samples = 0;
    // A practice fall must not send a real alert to the circle.
    FallDetector.instance.paused = true;

    _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      _gx = e.x;
      _gy = e.y;
      _gz = e.z;
    });
    _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(_onAccel);
    notifyListeners();
  }

  void _onAccel(AccelerometerEvent e) {
    final sink = _sink;
    final start = _startedAt;
    if (sink == null || start == null) return;
    final t = DateTime.now().difference(start).inMilliseconds;
    final accG = sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / _gravity;
    final gyro = sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    String f(double v) => v.toStringAsFixed(4);
    sink.writeln('$t,${f(e.x)},${f(e.y)},${f(e.z)},${f(_gx)},${f(_gy)},${f(_gz)},${f(accG)},${f(gyro)}');
    _samples++;
    if (_samples % 25 == 0) notifyListeners(); // twice a second is enough for the screen
  }

  /// Stops and saves the current recording. Returns the file, or null if
  /// nothing was recording.
  Future<File?> stop() async {
    final sink = _sink;
    if (sink == null) return null;
    await _accSub?.cancel();
    await _gyroSub?.cancel();
    _accSub = null;
    _gyroSub = null;
    _sink = null;
    _activity = null;
    _startedAt = null;
    await sink.flush();
    await sink.close();
    FallDetector.instance.paused = false;
    notifyListeners();
    final files = await list();
    return files.isEmpty ? null : files.first.file;
  }

  /// Saves the 2.56 s of movement that set off an alert, e.g. when the user
  /// tapped "I'm OK" (a false alarm). Only the two model inputs are known here.
  Future<void> saveWindow(List<List<double>> window, {required String label}) async {
    try {
      final now = DateTime.now();
      final file = File('${(await _folder()).path}/${label}_auto_${_stamp(now)}.csv');
      final b = StringBuffer()
        ..writeln('# Vigil alert window')
        ..writeln('# activity=$label')
        ..writeln('# class=${label == 'false_alarm' ? 'daily' : 'unknown'}')
        ..writeln('# placement=unknown')
        ..writeln('# started=${now.toIso8601String()}')
        ..writeln('# units: acc_g = |a| / 9.80665, gyro = |g| rad/s, 50 Hz')
        ..writeln('t_ms,acc_g,gyro');
      for (var i = 0; i < window.length; i++) {
        b.writeln('${i * 20},${window[i][0].toStringAsFixed(4)},${window[i][1].toStringAsFixed(4)}');
      }
      await file.writeAsString(b.toString());
      notifyListeners();
    } catch (e) {
      debugPrint('Saving the alert window failed: $e');
    }
  }

  /// All saved recordings, newest first.
  Future<List<Recording>> list() async {
    final dir = await _folder();
    final files = <Recording>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.csv')) {
        final stat = await entity.stat();
        files.add(Recording(file: entity, bytes: stat.size, modified: stat.modified));
      }
    }
    files.sort((a, b) => b.modified.compareTo(a.modified));
    return files;
  }

  Future<void> delete(Recording r) async {
    await r.file.delete();
    notifyListeners();
  }
}
