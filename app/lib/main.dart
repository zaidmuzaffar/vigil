import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'app_navigator.dart';
import 'firebase_options.dart';
import 'services/circle_service.dart';
import 'services/deep_links.dart';
import 'state/app_settings.dart';
import 'screens/auth_screen.dart';
import 'screens/main_shell.dart';
import 'screens/splash.dart';
import 'screens/welcome_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Lets the background service talk to the app.
  FlutterForegroundTask.initCommunicationPort();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } on UnsupportedError {
    // iPhone set up with GoogleService-Info.plist only (no iOS entry in firebase_options.dart).
    await Firebase.initializeApp();
  }
  // Saved settings first, so the app opens with the user's choices.
  await appSettings.load();
  // Invite links (https://vigil-7fa6b.web.app/join/CODE) that open the app.
  DeepLinks.instance.start();
  runApp(const VigilApp());
}

class VigilApp extends StatelessWidget {
  const VigilApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Vigil',
      debugShowCheckedModeBanner: false,
      theme: VigilTheme.light(),
      home: const StartupGate(),
    );
  }
}

/// Starts the app over from the beginning, e.g. after signing in to another account.
/// Closing the main frame stops all services; the new one starts them for the new account.
void restartFromStartup() {
  appNavigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const StartupGate()),
    (_) => false,
  );
}

/// What the first screen should be.
enum _Start {
  /// Not signed in (or only half-started without an account): login page.
  signIn,

  /// Signed in, but not in a circle yet (no name saved): Welcome, to create or join one.
  setUp,

  /// Already set up: straight to Home.
  home,
}

/// Login first. Someone who is already set up goes straight to Home;
/// after a new sign-up comes Welcome (create or join a circle).
class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  /// The opening animation plays once per app launch, not again after signing in.
  static bool _splashShown = false;

  late final Future<_Start> _start = _withSplash();

  /// Decides the first screen while the animation plays, and waits for both.
  Future<_Start> _withSplash() async {
    if (_splashShown) return _decide();
    _splashShown = true;
    final results = await Future.wait<Object>([
      _decide(),
      Future<void>.delayed(VigilSplash.duration + const Duration(milliseconds: 350)).then((_) => true),
    ]);
    return results.first as _Start;
  }

  Future<_Start> _decide() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return _Start.signIn;
    String? name;
    try {
      name = await CircleService.instance.myName();
    } catch (_) {
      // Offline: someone already signed in gets Home rather than the login page.
      return _Start.home;
    }
    // People who used Vigil before accounts existed (no sign-in, but a name
    // and circle) keep going straight to Home.
    if (name != null) return _Start.home;
    return user.isAnonymous ? _Start.signIn : _Start.setUp;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Start>(
      future: _start,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const VigilSplash();
        }
        final start = snapshot.data ?? _Start.signIn;
        // An invite link may be waiting: it opens once the user is signed in.
        WidgetsBinding.instance.addPostFrameCallback((_) => DeepLinks.instance.ready(signedUp: start == _Start.home));
        return switch (start) {
          _Start.home => const MainShell(),
          _Start.setUp => const WelcomeScreen(),
          _Start.signIn => const AuthScreen(purpose: AuthPurpose.start),
        };
      },
    );
  }
}
