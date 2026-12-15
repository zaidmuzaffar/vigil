import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../state/app_settings.dart';

/// One saved point of someone's path.
class TrailPoint {
  const TrailPoint(this.lat, this.lng, this.time);

  final double lat;
  final double lng;
  final DateTime time;
}

/// Location history: where circle members have been in the last days.
///
/// Data: circles/{circleId}/trails/{uid}_{yyyymmdd}
///   { uid, day: "yyyymmdd", points: [{lat, lng, t}] }
/// One document per person per day, so a whole day is read at once. A point is
/// only added after moving about 75 m or every 5 minutes, which keeps the
/// number of writes inside Firebase's free plan. Days older than [keepDays]
/// are deleted by the owner's phone.
class TrailService {
  TrailService._();

  static final TrailService instance = TrailService._();

  static const keepDays = 7;
  static const _minMetres = 75.0;
  static const _minGap = Duration(minutes: 5);

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  double? _lastLat, _lastLng;
  DateTime? _lastTime;
  bool _cleaned = false;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  static String dayKey(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  /// Adds the position to today's path if the person moved enough or enough
  /// time passed. Called by LocationService after each upload.
  Future<void> record(Position p, Iterable<String> circleIds) async {
    final uid = _uid;
    if (uid == null || circleIds.isEmpty || !appSettings.locationHistory) return;
    final now = DateTime.now();
    final last = _lastTime;
    if (last != null && _lastLat != null) {
      final moved = Geolocator.distanceBetween(_lastLat!, _lastLng!, p.latitude, p.longitude);
      if (moved < _minMetres && now.difference(last) < _minGap) return;
    }
    _lastLat = p.latitude;
    _lastLng = p.longitude;
    _lastTime = now;

    final day = dayKey(now);
    final data = {
      'uid': uid,
      'day': day,
      'points': FieldValue.arrayUnion([
        {'lat': p.latitude, 'lng': p.longitude, 't': Timestamp.fromDate(now)},
      ]),
    };
    for (final cid in circleIds) {
      try {
        await _db.collection('circles').doc(cid).collection('trails').doc('${uid}_$day').set(data, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Saving the path to $cid failed: $e');
      }
    }
    if (!_cleaned) {
      _cleaned = true;
      unawaited(_deleteOld(circleIds.toList()));
    }
  }

  /// Removes this user's days older than [keepDays].
  Future<void> _deleteOld(List<String> circleIds) async {
    final uid = _uid;
    if (uid == null) return;
    final cutoff = dayKey(DateTime.now().subtract(const Duration(days: keepDays)));
    for (final cid in circleIds) {
      try {
        final snap = await _db.collection('circles').doc(cid).collection('trails').where('uid', isEqualTo: uid).get();
        for (final d in snap.docs) {
          if ((d.data()['day'] as String? ?? '').compareTo(cutoff) < 0) await d.reference.delete();
        }
      } catch (e) {
        debugPrint('Cleaning old paths in $cid failed: $e');
      }
    }
  }

  /// Deletes all of this user's saved paths (when they switch history off).
  Future<void> deleteAllMine(Iterable<String> circleIds) async {
    final uid = _uid;
    if (uid == null) return;
    for (final cid in circleIds) {
      try {
        final snap = await _db.collection('circles').doc(cid).collection('trails').where('uid', isEqualTo: uid).get();
        for (final d in snap.docs) {
          await d.reference.delete();
        }
      } catch (e) {
        debugPrint('Deleting paths in $cid failed: $e');
      }
    }
  }

  /// The path of [uid] on [day], merged from every shared circle, oldest first.
  Future<List<TrailPoint>> load(String uid, DateTime day, Iterable<String> circleIds) async {
    final seen = <int>{};
    final points = <TrailPoint>[];
    for (final cid in circleIds) {
      try {
        final doc = await _db.collection('circles').doc(cid).collection('trails').doc('${uid}_${dayKey(day)}').get();
        for (final raw in (doc.data()?['points'] as List? ?? const [])) {
          final m = raw as Map;
          final t = (m['t'] as Timestamp?)?.toDate();
          final lat = (m['lat'] as num?)?.toDouble();
          final lng = (m['lng'] as num?)?.toDouble();
          if (t == null || lat == null || lng == null || !seen.add(t.millisecondsSinceEpoch)) continue;
          points.add(TrailPoint(lat, lng, t));
        }
      } catch (e) {
        debugPrint('Reading the path from $cid failed: $e');
      }
    }
    points.sort((a, b) => a.time.compareTo(b.time));
    return points;
  }
}
