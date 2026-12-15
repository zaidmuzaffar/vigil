import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';

/// What happened when the user tried to save their account with Google.
enum LinkResult {
  /// The account on this phone is now tied to Google. Nothing else changed.
  linked,

  /// That Google account already belongs to another Vigil account.
  alreadyUsed,

  /// The user closed the Google page.
  cancelled,
}

/// Google sign-in on top of the anonymous account.
///
/// Everyone starts with an anonymous account (no sign-up form). Saving it with
/// Google keeps the same user id, so the circle, invites and history all stay.
/// After a reinstall or on a new phone the user signs in with the same Google
/// account and gets everything back.
///
/// Uses the phone's own Google account picker (google_sign_in), then hands the
/// Google token to Firebase. This avoids the browser page, which fails on some
/// phones with "missing initial state".
class AccountService {
  AccountService._();

  static final AccountService instance = AccountService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool _googleReady = false;

  // Kept when linking fails because the Google account is already used,
  // so switching to that account does not ask the user to pick it again.
  AuthCredential? _pending;

  /// Whether the account is saved with Google.
  bool get isGoogle => _auth.currentUser?.providerData.any((p) => p.providerId == 'google.com') ?? false;

  /// Whether the account has an email and password.
  bool get isEmail => _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  /// Whether the account is kept after a reinstall (Google or email), not only on this phone.
  bool get isSaved => isGoogle || isEmail;

  /// "Google" or "Email", for the Settings card.
  String get providerName => isGoogle ? 'Google' : 'Email';

  /// Creates an email account. If the user already uses Vigil without an
  /// account, it is kept (same circle) and the email is added to it.
  /// Returns false when that email already has an account (then sign in instead).
  Future<bool> createWithEmail(String email, String password) async {
    final credential = EmailAuthProvider.credential(email: email.trim(), password: password);
    final user = _auth.currentUser;
    try {
      if (user != null && user.isAnonymous) {
        await user.linkWithCredential(credential);
        await user.reload();
      } else {
        await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      }
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use' || e.code == 'credential-already-in-use') return false;
      rethrow;
    }
  }

  /// Signs in to an existing email account, replacing the account on this phone.
  Future<void> signInWithEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  /// Sends a "reset your password" email.
  Future<void> sendPasswordReset(String email) => _auth.sendPasswordResetEmail(email: email.trim());

  /// The Google email, if the account is saved with Google.
  String? get email {
    final user = _auth.currentUser;
    if (user == null) return null;
    if (user.email != null) return user.email;
    for (final p in user.providerData) {
      if (p.providerId == 'google.com' && p.email != null) return p.email;
    }
    return null;
  }

  Future<void> _initGoogle() async {
    if (_googleReady) return;
    if (googleWebClientId.startsWith('PASTE')) {
      throw const AccountException('Add your Web client ID in lib/config.dart first.');
    }
    await GoogleSignIn.instance.initialize(serverClientId: googleWebClientId);
    _googleReady = true;
  }

  /// Shows the Google account picker. Returns null if the user closed it.
  Future<AuthCredential?> _pickGoogleAccount() async {
    await _initGoogle();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw const AccountException('Google did not return a sign-in token.');
      return GoogleAuthProvider.credential(idToken: idToken);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Ties the current (anonymous) account to a Google account.
  Future<LinkResult> saveWithGoogle() async {
    final user = _auth.currentUser;
    if (user == null) throw const AccountException('Please sign in first.');
    final credential = await _pickGoogleAccount();
    if (credential == null) return LinkResult.cancelled;
    try {
      await user.linkWithCredential(credential);
      await user.reload();
      return LinkResult.linked;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' || e.code == 'email-already-in-use') {
        _pending = e.credential ?? credential;
        return LinkResult.alreadyUsed;
      }
      rethrow;
    }
  }

  /// Signs in with Google, replacing the account on this phone.
  /// Returns false if the user closed the account picker.
  Future<bool> signInWithGoogle() async {
    final credential = _pending ?? await _pickGoogleAccount();
    _pending = null;
    if (credential == null) return false;
    await _auth.signInWithCredential(credential);
    return true;
  }

  Future<void> signOut() async {
    try {
      await _initGoogle();
      await GoogleSignIn.instance.signOut(); // so the picker shows next time
    } catch (_) {
      // Not signed in with Google on this phone: nothing to do.
    }
    await _auth.signOut();
  }

  /// A short message for errors the user may hit.
  static String explain(Object e) {
    if (e is AccountException) return e.message;
    if (e is GoogleSignInException) {
      switch (e.code) {
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return 'Google sign-in is not set up yet. Check the SHA-1 fingerprint and Web client ID.';
        default:
          return 'Google sign-in failed (${e.code.name}). ${e.description ?? ''}'.trim();
      }
    }
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'network-request-failed':
          return 'No internet connection. Try again.';
        case 'operation-not-allowed':
          return 'This sign-in method is not switched on in Firebase yet (Authentication → Sign-in method).';
        case 'invalid-credential':
        case 'wrong-password':
        case 'user-not-found':
          return 'Wrong email or password.';
        case 'invalid-email':
          return 'That email address does not look right.';
        case 'weak-password':
          return 'Use a password with at least 6 characters.';
        case 'email-already-in-use':
          return 'This email already has an account. Sign in instead.';
        case 'too-many-requests':
          return 'Too many tries. Wait a few minutes and try again.';
        case 'user-disabled':
          return 'This account has been turned off.';
        default:
          return 'Sign-in failed (${e.code}).';
      }
    }
    return 'Sign-in failed.';
  }
}

/// A sign-in problem with a message that can be shown as-is.
class AccountException implements Exception {
  const AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}
