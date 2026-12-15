import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart' show restartFromStartup;
import '../services/account_service.dart';
import '../services/deep_links.dart';
import '../theme.dart';
import '../widgets/settings_ui.dart';
import 'google_start.dart';

/// Why the sign-in page was opened.
enum AuthPurpose {
  /// From Welcome: sign in to an existing account, or create a new one.
  start,

  /// From Settings: the user already uses Vigil on this phone and wants to
  /// keep their circle with an account (or switch to an account they had).
  save,
}

/// Sign in or create an account with email and password, or with Google.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.purpose, this.startWithSignUp = false});

  final AuthPurpose purpose;
  final bool startWithSignUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  GlobalKey<FormState> _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _emailShake = GlobalKey<_ShakeState>();
  final _passwordShake = GlobalKey<_ShakeState>();
  late bool _signUp = widget.startWithSignUp || widget.purpose == AuthPurpose.save;
  bool _hidePassword = true;
  bool _busy = false;
  bool _tried = false; // check fields while typing only after the first tap on the button

  /// Problems from the server, shown under the field they belong to.
  String? _emailError;
  String? _passwordError;

  /// Anything else (no internet, too many tries…), shown above the button.
  String? _error;

  AccountService get _account => AccountService.instance;
  bool get _saving => widget.purpose == AuthPurpose.save;

  @override
  void initState() {
    super.initState();
    // Typing again clears the server's complaint about that field.
    _email.addListener(() {
      if (_emailError != null) setState(() => _emailError = null);
    });
    _password.addListener(() {
      if (_passwordError != null) setState(() => _passwordError = null);
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Red border + message under the field + a short shake + a buzz.
  void _flag({String? email, String? password, String? other}) {
    setState(() {
      _emailError = email;
      _passwordError = password;
      _error = other;
    });
    HapticFeedback.heavyImpact();
    if (email != null) _emailShake.currentState?.shake();
    if (password != null) _passwordShake.currentState?.shake();
  }

  /// Puts a sign-in error on the right field.
  void _showAuthError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return _flag(email: 'Invalid email address.');
        case 'user-not-found':
          return _flag(email: 'No account with this email.');
        case 'email-already-in-use':
          return _flag(email: 'This email already has an account. Sign in instead.');
        case 'wrong-password':
          return _flag(password: 'Wrong password.');
        case 'invalid-credential':
          // Firebase does not say which one is wrong (it protects emails from
          // being guessed). The password is the usual mistake, so only it is marked.
          return _flag(password: 'Wrong password. If it is right, check the email above.');
        case 'weak-password':
          return _flag(password: 'Use at least 6 characters.');
      }
    }
    _flag(other: AccountService.explain(e));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) _showAuthError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// After signing in or signing up: the start screen decides what comes
  /// next (Home if the account already has a circle, otherwise Welcome).
  /// A waiting invite link is used after that.
  void _continueToApp() {
    DeepLinks.instance.resume();
    restartFromStartup();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _tried = true;
      _emailError = null;
      _passwordError = null;
      _error = null;
    });
    final emailProblem = _checkEmail(_email.text);
    final passwordProblem = _checkPassword(_password.text);
    if (emailProblem != null || passwordProblem != null) {
      _form.currentState?.validate(); // red borders and messages
      HapticFeedback.heavyImpact();
      if (emailProblem != null) _emailShake.currentState?.shake();
      if (passwordProblem != null) _passwordShake.currentState?.shake();
      return;
    }
    final email = _email.text.trim();
    final password = _password.text;
    await _run(() async {
      if (_signUp) {
        final created = await _account.createWithEmail(email, password);
        if (!mounted) return;
        if (!created) {
          setState(() => _signUp = false);
          _flag(email: 'This email already has an account. Enter its password to sign in.');
          return;
        }
        if (_saving) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Account created. Your circle is now saved with this email.')),
          );
          Navigator.of(context).pop(true);
        } else {
          _continueToApp();
        }
      } else {
        if (_saving && !await _confirmLeaveCircle()) return;
        await _account.signInWithEmail(email, password);
        _continueToApp();
      }
    });
  }

  Future<void> _google() async {
    if (!_saving) {
      setState(() => _busy = true);
      final result = await continueWithGoogle(context);
      if (!mounted) return;
      setState(() => _busy = false);
      if (result == GoogleStart.newAccount) _continueToApp();
      return;
    }
    await _run(() async {
      final result = await _account.saveWithGoogle();
      if (!mounted) return;
      switch (result) {
        case LinkResult.linked:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Signed in. Your circle is now saved with Google.')),
          );
          Navigator.of(context).pop(true);
        case LinkResult.cancelled:
          break;
        case LinkResult.alreadyUsed:
          if (await _confirmLeaveCircle() && await _account.signInWithGoogle()) restartFromStartup();
      }
    });
  }

  /// Signing in to another account leaves the circle made on this phone behind.
  Future<bool> _confirmLeaveCircle() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Switch to your other account?'),
        content: const Text(
          'You already have a Vigil account. Signing in to it leaves the circle you made on '
          'this phone without an account behind.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Switch')),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    final problem = _checkEmail(email);
    if (problem != null) {
      _flag(email: problem == 'Enter your email.' ? 'Type your email first, then tap "Forgot password?".' : problem);
      return;
    }
    await _run(() async {
      await _account.sendPasswordReset(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('We sent a link to $email to set a new password.')),
        );
      }
    });
  }

  String? _checkEmail(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter your email.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) return 'Invalid email address.';
    final fix = _suggestEmail(t);
    if (fix != null) return 'Did you mean $fix?';
    return null;
  }

  static const _knownDomains = [
    'gmail.com', 'googlemail.com', 'yahoo.com', 'hotmail.com', 'outlook.com', 'live.com',
    'icloud.com', 'me.com', 'aol.com', 'proton.me', 'protonmail.com', 'gmx.com', 'gmx.de',
    'web.de', 'yandex.com', 'mail.com', 'msn.com', 'email.com', 'gmx.net', 'ymail.com',
    'rocketmail.com', 'mail.ru', 'yahoo.co.uk', 'hotmail.co.uk', 'live.co.uk', 'outlook.de',
  ];

  /// A likely typo in a common email domain ("gmai.com", "gmial.com",
  /// "hotmial.com") and its fix, or null.
  static String? _suggestEmail(String email) {
    final at = email.lastIndexOf('@');
    if (at < 1) return null;
    final domain = email.substring(at + 1).toLowerCase();
    if (_knownDomains.contains(domain)) return null;
    String? best;
    var bestDistance = 2; // only one letter off: a typo, not a different real domain
    for (final d in _knownDomains) {
      final dist = _distance(domain, d);
      if (dist < bestDistance) {
        bestDistance = dist;
        best = d;
      }
    }
    return best == null ? null : '${email.substring(0, at)}@$best';
  }

  /// Number of single-letter edits (add, remove, change, swap) between two words.
  static int _distance(String a, String b) {
    final rows = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
    for (var i = 0; i <= a.length; i++) {
      rows[i][0] = i;
    }
    for (var j = 0; j <= b.length; j++) {
      rows[0][j] = j;
    }
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var v = [rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost].reduce(math.min);
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) v = math.min(v, rows[i - 2][j - 2] + 1);
        rows[i][j] = v;
      }
    }
    return rows[a.length][b.length];
  }

  String? _checkPassword(String? v) {
    final t = v ?? '';
    if (t.isEmpty) return 'Enter your password.';
    if (_signUp && t.length < 6) return 'At least 6 characters.';
    return null;
  }

  InputDecoration _field(String label, IconData icon, {Widget? suffix}) {
    OutlineInputBorder border(Color c, double w) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: suffix,
      filled: true,
      fillColor: VigilColors.ground,
      errorMaxLines: 2,
      border: border(Colors.transparent, 0),
      enabledBorder: border(Colors.transparent, 0),
      focusedBorder: border(VigilColors.green, 1.6),
      // Red border and red text when something is wrong.
      errorBorder: border(const Color(0xFFD32F2F), 1.6),
      focusedErrorBorder: border(const Color(0xFFD32F2F), 2),
    );
  }

  /// Server error for a field: a message, or a blank line to only turn the border red.
  String? _forced(String? e) => e == null ? null : (e.trim().isEmpty ? ' ' : e);

  @override
  Widget build(BuildContext context) {
    final title = _saving
        ? 'Save your circle'
        : _signUp
            ? 'Join Vigil'
            : 'Welcome back';
    final subtitle = _saving
        ? 'Keep your circle after a reinstall.'
        : _signUp
            ? 'Keep your circle on any phone.'
            : 'Sign in to get your circle back.';
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final canGoBack = Navigator.of(context).canPop();

    // One scrolling page on a white background, so no coloured strip shows
    // under the form (also with the keyboard open).
    return Scaffold(
      backgroundColor: Colors.white,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: same size and position on both tabs.
              Container(
                color: VigilColors.green,
                padding: EdgeInsets.fromLTRB(24, top + (canGoBack ? 4 : 28), 24, 56),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (canGoBack)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: IconButton(
                          tooltip: 'Back',
                          padding: EdgeInsets.zero,
                          alignment: AlignmentDirectional.centerStart,
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
                        ),
                      ),
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(color: VigilColors.mint, borderRadius: BorderRadius.circular(16)),
                      child: const Icon(Icons.shield_outlined, color: VigilColors.green, size: 28),
                    ),
                    const SizedBox(height: 18),
                    Text(title, style: display(32, color: Colors.white).copyWith(height: 1.1)),
                    const SizedBox(height: 8),
                    Text(subtitle, style: const TextStyle(color: VigilColors.mintText, fontSize: 15, height: 1.45)),
                  ],
                ),
              ),
              // White sheet with rounded top, sitting over the green.
              Transform.translate(
                offset: const Offset(0, -28),
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  padding: EdgeInsets.fromLTRB(22, 24, 22, 24 + bottom),
                  child: _formBody(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formBody() {
    return Form(
      key: _form,
      autovalidateMode: _tried ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceBar<bool>(
              options: const [(false, 'Sign in'), (true, 'Create account')],
              value: _signUp,
              onChanged: (v) => setState(() {
                _signUp = v;
                _error = null;
                _emailError = null;
                _passwordError = null;
                _tried = false;
                // New form state clears old messages but keeps what was typed
                // (reset() would also empty the fields).
                _form = GlobalKey<FormState>();
              }),
            ),
            const SizedBox(height: 20),
            _Shake(
              key: _emailShake,
              child: TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                validator: _checkEmail,
                forceErrorText: _forced(_emailError),
                decoration: _field('Email', Icons.mail_outline),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _email,
              builder: (context, value, _) {
                final fix = _suggestEmail(value.text.trim());
                if (fix == null) return const SizedBox.shrink();
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () {
                      _email.text = fix;
                      _email.selection = TextSelection.collapsed(offset: fix.length);
                    },
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: Text('Use $fix', overflow: TextOverflow.ellipsis),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            _Shake(
              key: _passwordShake,
              child: TextFormField(
                controller: _password,
                focusNode: _passwordFocus,
                obscureText: _hidePassword,
                textInputAction: TextInputAction.done,
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                onFieldSubmitted: (_) {
                  if (!_busy) _submit();
                },
                validator: _checkPassword,
                forceErrorText: _forced(_passwordError),
                decoration: _field(
                  _signUp ? 'Password (6+ characters)' : 'Password',
                  Icons.lock_outline,
                  suffix: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                  ),
                ),
              ),
            ),
            if (!_signUp)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: _busy ? null : _forgotPassword,
                  child: const Text('Forgot password?'),
                ),
              )
            else
              const SizedBox(height: 16),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF1EA), borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: VigilColors.sos, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_error!, style: const TextStyle(color: Color(0xFF7C2D12), fontSize: 14, height: 1.4)),
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 56,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: VigilColors.green,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : Text(_signUp ? 'Create account' : 'Sign in'),
              ),
            ),
            const SizedBox(height: 20),
            const Row(
              children: [
                Expanded(child: Divider(color: VigilColors.line)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or', style: TextStyle(color: VigilColors.muted)),
                ),
                Expanded(child: Divider(color: VigilColors.line)),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 56,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: VigilColors.ink,
                  side: const BorderSide(color: VigilColors.line, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onPressed: _busy ? null : _google,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [_GoogleMark(), SizedBox(width: 12), Text('Continue with Google')],
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Your location is only shared with people in your circle.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: VigilColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shakes its child sideways a few times, like a "no" head shake.
/// Skipped when the phone asks for reduced motion.
class _Shake extends StatefulWidget {
  const _Shake({super.key, required this.child});

  final Widget child;

  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  void shake() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        // Three swings that fade out.
        final t = _c.value;
        final dx = math.sin(t * math.pi * 6) * 10 * (1 - t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// Simple round "G" badge for the Google button (no logo file needed).
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VigilColors.line, width: 1.5)),
      child: const Text('G', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF4285F4))),
    );
  }
}
