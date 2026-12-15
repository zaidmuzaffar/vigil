import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../config.dart';
import '../services/circle_service.dart';
import '../theme.dart';

/// Shows a circle's invite link and code so the user can share it.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key, this.circleId, this.circleName});

  /// Which circle to invite to; the user's first circle if not given.
  final String? circleId;
  final String? circleName;

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  String? _code;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load(reset: false);
  }

  Future<void> _load({required bool reset}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = widget.circleId ?? FirebaseAuth.instance.currentUser!.uid;
      final code = reset
          ? await CircleService.instance.resetInviteCode(id)
          : await CircleService.instance.currentInviteCode(id);
      if (mounted) setState(() => _code = code);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load your invite. Check your internet.\n($e)');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _link(String code) => '$inviteLinkBase$code';

  String _message(String code) =>
      'Join ${widget.circleName == null ? 'my circle' : '"${widget.circleName}"'} on Vigil so we can keep each other safe.\n'
      'Tap this link to open Vigil and join:\n${_link(code)}\n'
      'Or enter the code $code in Vigil (valid for 48 hours).';

  Future<void> _copy(String code) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _link(code)));
    messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
  }

  Future<void> _share(String code) async {
    await SharePlus.instance.share(ShareParams(text: _message(code)));
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return Scaffold(
      appBar: AppBar(backgroundColor: VigilColors.ground),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(widget.circleName == null ? 'Invite to your circle' : 'Invite to ${widget.circleName}', style: display(28)),
            const SizedBox(height: 6),
            const Text('Send this link to family or friends. When they tap it, Vigil opens and they can join your circle.',
                style: TextStyle(fontSize: 14, height: 1.5, color: VigilColors.muted)),
            const SizedBox(height: 20),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Column(
                children: [
                  Text(_error!, style: const TextStyle(color: Color(0xFF9A3412))),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: () => _load(reset: false), child: const Text('Try again')),
                ],
              )
            else if (code != null) ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: VigilColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Your invite link',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VigilColors.muted)),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: VigilColors.ground,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: VigilColors.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(_link(code),
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _copy(code),
                            icon: const Icon(Icons.copy, size: 16),
                            label: const Text('Copy'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 56,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: VigilColors.green,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        onPressed: () => _share(code),
                        icon: const Icon(Icons.ios_share),
                        label: const Text('Share link'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('or share the code',
                        style: TextStyle(fontSize: 13, color: VigilColors.muted, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 16),
              Semantics(
                label: 'Invite code ${code.split('').join(' ')}',
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      for (final ch in code.split(''))
                        Expanded(
                          child: Container(
                            height: 56,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: VigilColors.line),
                            ),
                            child: Text(ch, style: display(26)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: VigilColors.safeBg, borderRadius: BorderRadius.circular(18)),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.schedule, size: 20, color: VigilColors.green),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'This link expires in 48 hours. Anyone with it can join your circle, so only send it to people you trust.',
                        style: TextStyle(fontSize: 13, height: 1.5, color: VigilColors.green),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _load(reset: true),
                child: const Text('Reset link', style: TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w700)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
