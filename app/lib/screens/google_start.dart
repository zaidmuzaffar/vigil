import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../main.dart' show restartFromStartup;
import '../services/account_service.dart';
import '../services/circle_service.dart';
import '../services/deep_links.dart';

/// What happened after "Continue with Google" during sign-up.
enum GoogleStart {
  /// The user closed the Google account picker.
  cancelled,

  /// The Google account already had a Vigil account: the app restarts on Home.
  existingAccount,

  /// A Google account that is new to Vigil: the caller asks for a name next.
  newAccount,
}

/// Signs in with Google before or during sign-up.
///
/// An existing account goes straight to Home (and to Join, if an invite link
/// is waiting). A new one stays signed in with Google, so the circle made next
/// is saved with Google from the start.
Future<GoogleStart> continueWithGoogle(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (!await AccountService.instance.signInWithGoogle()) return GoogleStart.cancelled;
    final name = await CircleService.instance.myName();
    if (name != null) {
      DeepLinks.instance.resume(); // a waiting invite opens after the restart
      restartFromStartup();
      return GoogleStart.existingAccount;
    }
    return GoogleStart.newAccount;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(AccountService.explain(e))));
    return GoogleStart.cancelled;
  }
}

/// The name on the Google account, used to fill in the name field.
String? googleDisplayName() => FirebaseAuth.instance.currentUser?.displayName;
