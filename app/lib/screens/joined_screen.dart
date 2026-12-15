import 'package:flutter/material.dart';

import '../theme.dart';
import 'invite_screen.dart';
import 'main_shell.dart';

/// Confirmation after joining a circle (or after skipping the join step).
class JoinedScreen extends StatelessWidget {
  const JoinedScreen({super.key, this.ownerName, this.circleName});

  /// Whose circle was joined; null when the user skipped joining.
  final String? ownerName;

  /// Name of the circle just joined.
  final String? circleName;

  void _toApp(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainShell()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final joined = ownerName != null;
    return Scaffold(
      backgroundColor: VigilColors.green,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
          child: Column(
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: const BoxDecoration(color: VigilColors.mint, shape: BoxShape.circle),
                child: Icon(joined ? Icons.check : Icons.verified_user_outlined, size: 44, color: VigilColors.green),
              ),
              const SizedBox(height: 32),
              Text(
                joined ? "You're in ${circleName ?? "$ownerName's circle"}" : "You're all set",
                textAlign: TextAlign.center,
                style: display(32, color: Colors.white).copyWith(height: 1.1),
              ),
              const SizedBox(height: 12),
              Text(
                joined
                    ? 'You can now see each other, and falls will alert both of you.'
                    : 'Fall detection is on. Invite someone so your alerts can reach them.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFDCEEE5), fontSize: 15, height: 1.5),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.mint,
                    foregroundColor: const Color(0xFF0F2E25),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => _toApp(context),
                  child: const Text('Open Vigil'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF4C8A76), width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () {
                    // Same navigator for both steps: open the app, then the invite page on top.
                    final navigator = Navigator.of(context);
                    navigator.pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const MainShell()),
                      (route) => false,
                    );
                    navigator.push(MaterialPageRoute(builder: (_) => const InviteScreen()));
                  },
                  child: Text(joined ? 'Invite someone else' : 'Invite someone'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
