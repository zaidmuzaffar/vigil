import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../app_navigator.dart';
import '../services/alert_service.dart';
import 'incoming_alert_screen.dart';

/// Alerts whose screen is open right now, so the same alert never opens twice
/// (for example from the pop-up and from a notification tap at the same time).
final Set<String> _openScreens = {};

/// Opens the alert screen for [alert] on top of whatever is showing.
///
/// Returns true after the user leaves the screen again, or false straight away
/// if that alert was already open.
Future<bool> openAlertScreen(CircleAlert alert) async {
  final navigator = appNavigatorKey.currentState;
  if (navigator == null || !_openScreens.add(alert.ref.path)) return false;
  try {
    await navigator.push(MaterialPageRoute(builder: (_) => IncomingAlertScreen(alert: alert)));
    return true;
  } finally {
    _openScreens.remove(alert.ref.path);
  }
}

/// Opens an alert from its Firestore path, as stored in a notification.
Future<void> openAlertByPath(String path) async {
  if (_openScreens.contains(path)) return;
  try {
    final doc = await FirebaseFirestore.instance.doc(path).get();
    if (!doc.exists) return;
    await openAlertScreen(CircleAlert.fromDoc(doc));
  } catch (e) {
    debugPrint('Could not open alert $path: $e');
  }
}
