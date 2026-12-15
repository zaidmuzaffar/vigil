import 'package:flutter/material.dart';

/// Lets services (fall detector, incoming alerts) open a screen from anywhere.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// The tab shown in the main frame (0 Home, 1 Map, 2 Activity, 3 Settings).
/// Other screens set it, e.g. to return to Home after closing an alert.
final ValueNotifier<int> shellTab = ValueNotifier(0);

/// A circle member the Map tab should zoom to (set from Home, cleared by the map).
final ValueNotifier<String?> mapFocusUid = ValueNotifier(null);
