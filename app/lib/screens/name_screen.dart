import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/circle_service.dart';
import '../theme.dart';
import 'google_start.dart';
import 'join_screen.dart';
import 'permissions_screen.dart';

/// Where the user goes after entering their name.
enum AfterName { createCircle, joinCircle }

/// Asks for the name shown to the user's circle, then signs in.
class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.next});

  final AfterName next;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;

  /// Focuses the field and makes sure the keyboard really shows. On iPhone,
  /// focusing during the page animation, or right after coming back from
  /// Safari (invite link), can leave the field focused with no keyboard.
  void _openKeyboard() {
    if (!mounted) return;
    _focus.requestFocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.show');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _focus.hasFocus) {
      Future<void>.delayed(const Duration(milliseconds: 300), _openKeyboard);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await CircleService.instance.signInWithName(name);
      if (!mounted) return;
      navigator.push(MaterialPageRoute(
        builder: (_) => widget.next == AfterName.createCircle
            ? const PermissionsScreen()
            : const JoinScreen(fromOnboarding: true),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not sign in. Check your internet and try again.\n($e)');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Open the keyboard once the page has finished sliding in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 450), _openKeyboard);
    });
    // Signed in with Google: start with the name on the account.
    final name = googleDisplayName();
    if (name != null && name.trim().isNotEmpty) _controller.text = name.trim();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: VigilColors.ground),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("What's your name?", style: display(28)),
              const SizedBox(height: 6),
              const Text('This is how people in your circle will see you.',
                  style: TextStyle(fontSize: 14, color: VigilColors.muted)),
              const SizedBox(height: 20),
              TextField(
                controller: _controller,
                focusNode: _focus,
                onTap: () => SystemChannels.textInput.invokeMethod<void>('TextInput.show'),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _continue(),
                decoration: InputDecoration(
                  labelText: 'Your name',
                  filled: true,
                  fillColor: Colors.white,
                  errorText: _error,
                  errorMaxLines: 4,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  onPressed: _busy ? null : _continue,
                  child: _busy
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Text('Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
