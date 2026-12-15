import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../app_navigator.dart';
import '../screens/join_screen.dart';
import '../screens/name_screen.dart';
import 'circle_service.dart';

/// Opens Vigil from an invite link and goes straight to joining that circle.
///
/// Works with https://vigil-7fa6b.web.app/join/CODE (Android opens the app
/// directly; on iPhone the page has an "Open in Vigil" button) and with
/// vigil://join/CODE. The link can arrive before the app has decided whether
/// to show Welcome or Home, so the code waits until [ready] is called.
class DeepLinks {
  DeepLinks._();

  static final DeepLinks instance = DeepLinks._();

  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _sub;
  String? _pending;
  bool? _signedUp;
  bool _routed = false; // the waiting code has already been sent to a screen

  /// Starts listening (the first event is the link that opened the app, if any).
  void start() {
    _sub ??= _appLinks.uriLinkStream.listen(
      (uri) {
        final code = CircleService.extractCode(uri.toString());
        if (code == null) return;
        _pending = code;
        _routed = false;
        _route();
      },
      onError: (Object e) => debugPrint('Invite link failed: $e'),
    );
  }

  /// Called once the first screen is shown. [signedUp] is false on Welcome.
  void ready({required bool signedUp}) {
    _signedUp = signedUp;
    _route();
  }

  /// Call before the app restarts (e.g. after signing in with Google) so a
  /// waiting invite code is offered again on the new first screen.
  void resume() {
    _routed = false;
    _signedUp = null;
  }

  /// Whether an invite code from a link is waiting.
  bool get hasPending => _pending != null;

  /// The invite code from a link, if one is waiting. Used by the Join screen
  /// after a new user has typed their name.
  String? takePending() {
    final code = _pending;
    _pending = null;
    return code;
  }

  void _route() {
    final code = _pending;
    final signedUp = _signedUp;
    final navigator = appNavigatorKey.currentState;
    if (code == null || signedUp == null || navigator == null || _routed) return;
    // Not signed in yet: the login page comes first; the code waits and is
    // used after sign-up (Welcome sends the user to Join).
    if (!signedUp && FirebaseAuth.instance.currentUser == null) return;
    _routed = true;
    if (signedUp) {
      _pending = null;
      navigator.push(MaterialPageRoute(builder: (_) => JoinScreen(initialCode: code)));
    } else {
      // New user: ask for a name first; the Join screen then picks up the code.
      navigator.push(MaterialPageRoute(builder: (_) => const NameScreen(next: AfterName.joinCircle)));
    }
  }
}
