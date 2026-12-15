import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/circle_service.dart';
import '../services/deep_links.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import 'joined_screen.dart';

/// Paste an invite link (or type a code) to join someone's circle.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, this.fromOnboarding = false, this.initialCode});

  /// Code from an invite link that opened the app; filled in automatically.
  final String? initialCode;

  /// Whether this was opened during sign-up (then "Skip" leads to the app).
  final bool fromOnboarding;

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final _controller = TextEditingController();
  InvitePreview? _preview;
  String? _error;
  bool _checking = false;
  bool _joining = false;
  String? _lastChecked;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    final code = widget.initialCode ?? DeepLinks.instance.takePending();
    if (code != null) _controller.text = code; // checks the invite right away
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onChanged() {
    final code = CircleService.extractCode(_controller.text);
    if (code == null) {
      if (_preview != null || _error != null) {
        setState(() {
          _preview = null;
          _error = null;
          _lastChecked = null;
        });
      }
      return;
    }
    if (code != _lastChecked) _check(code);
  }

  Future<void> _check(String code) async {
    setState(() {
      _lastChecked = code;
      _checking = true;
      _error = null;
      _preview = null;
    });
    try {
      final preview = await CircleService.instance.previewInvite(code);
      if (!mounted || _lastChecked != code) return;
      setState(() {
        _preview = preview;
        if (preview.expired) _error = 'This invite has expired. Ask for a new link.';
      });
    } on CircleException catch (e) {
      if (mounted && _lastChecked == code) setState(() => _error = e.message);
    } catch (e) {
      if (mounted && _lastChecked == code) setState(() => _error = 'Could not check the invite. Check your internet.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null) _controller.text = text.trim();
  }

  Future<void> _join() async {
    final preview = _preview;
    if (preview == null) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await CircleService.instance.join(preview);
      if (!mounted) return;
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => JoinedScreen(ownerName: preview.ownerName, circleName: preview.circleName)),
        (route) => false,
      );
    } on CircleException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not join. Check your internet and try again.');
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final canJoin = preview != null && !preview.expired && !_joining;

    return Scaffold(
      appBar: AppBar(backgroundColor: VigilColors.ground),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                children: [
                  Text('Join a circle', style: display(28)),
                  const SizedBox(height: 6),
                  const Text('Paste the invite link someone sent you, or type their 6-letter code.',
                      style: TextStyle(fontSize: 14, height: 1.5, color: VigilColors.muted)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _controller,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Invite link or code',
                      filled: true,
                      fillColor: Colors.white,
                      prefixIcon: const Icon(Icons.link),
                      suffixIcon: TextButton(onPressed: _paste, child: const Text('Paste')),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_checking)
                    const Row(
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 8),
                        Text('Checking invite…', style: TextStyle(color: VigilColors.muted)),
                      ],
                    ),
                  if (_error != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline, size: 18, color: Color(0xFF9A3412)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFF9A3412)))),
                      ],
                    ),
                  if (preview != null && !preview.expired) ...[
                    const Row(
                      children: [
                        Icon(Icons.check, size: 18, color: VigilColors.safeText),
                        SizedBox(width: 6),
                        Text('Valid invite found',
                            style: TextStyle(color: VigilColors.safeText, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _previewCard(preview),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: VigilColors.green,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      onPressed: canJoin ? _join : null,
                      child: _joining
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : const Text('Join circle'),
                    ),
                  ),
                  if (widget.fromOnboarding)
                    TextButton(
                      onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const JoinedScreen()),
                        (route) => false,
                      ),
                      child: const Text('Skip for now'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _previewCard(InvitePreview preview) {
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: VigilColors.green),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: Color(0xFF3D4843)))),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: VigilColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(
                letter: preview.ownerName.isEmpty ? '?' : preview.ownerName[0].toUpperCase(),
                background: const Color(0xFFD7E7CF),
                foreground: const Color(0xFF2D4A1F),
                size: 52,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("${preview.ownerName} invites you to",
                        style: const TextStyle(fontSize: 13, color: VigilColors.muted, fontWeight: FontWeight.w600)),
                    Text(preview.circleName, style: display(20)),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          point(Icons.location_on_outlined, 'People in ${preview.circleName} will see your live location'),
          point(Icons.monitor_heart_outlined, 'Your fall alerts will reach them'),
          point(Icons.pause, 'You can pause sharing anytime'),
        ],
      ),
    );
  }
}
