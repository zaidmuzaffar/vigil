import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/avatar.dart';
import 'name_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _points = [
    'Automatic fall alerts, for everyone',
    'Live location you can pause anytime',
    'One-tap SOS to your whole circle',
  ];

  @override
  Widget build(BuildContext context) {
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    const buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);

    return Scaffold(
      backgroundColor: VigilColors.green,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: VigilColors.mint, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.radio_button_checked, size: 18, color: VigilColors.green),
                  ),
                  const SizedBox(width: 8),
                  Text('Vigil', style: display(18, color: Colors.white)),
                ],
              ),
              // FittedBox shrinks the drawing on small phones instead of overflowing
              const Expanded(child: Center(child: FittedBox(child: _CircleIllustration()))),
              Text('Safety that stays with your people',
                  style: display(34, color: Colors.white).copyWith(height: 1.1)),
              const SizedBox(height: 16),
              for (final point in _points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.check, size: 18, color: VigilColors.mint),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(point, style: const TextStyle(color: Color(0xFFDCEEE5), fontSize: 15)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.mint,
                    foregroundColor: const Color(0xFF0F2E25),
                    shape: buttonShape,
                    textStyle: buttonText,
                  ),
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const NameScreen(next: AfterName.createCircle))),
                  child: const Text('Create a circle'),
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
                    shape: buttonShape,
                    textStyle: buttonText,
                  ),
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const NameScreen(next: AfterName.joinCircle))),
                  child: const Text('Join with an invite code'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleIllustration extends StatelessWidget {
  const _CircleIllustration();

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, Color color) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 1.5)),
        );

    return SizedBox(
      width: 280,
      height: 280,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ring(280, const Color(0xFF2E6A58)),
          ring(190, const Color(0xFF3C7E6A)),
          Container(
            width: 100,
            height: 100,
            decoration: const BoxDecoration(color: VigilColors.greenMid, shape: BoxShape.circle),
            child: const Icon(Icons.verified_user_outlined, size: 44, color: VigilColors.mint),
          ),
          const Positioned(
            left: 20,
            top: 56,
            child: Avatar(letter: 'A', background: Color(0xFFF0DFC2), foreground: Color(0xFF5A3E12), size: 48, ring: VigilColors.green),
          ),
          const Positioned(
            right: 28,
            top: 26,
            child: Avatar(letter: 'Z', background: Color(0xFFCFE2F2), foreground: Color(0xFF173E5E), size: 48, ring: VigilColors.green),
          ),
          const Positioned(
            right: 14,
            bottom: 52,
            child: Avatar(letter: 'S', background: Color(0xFFD7E7CF), foreground: Color(0xFF2D4A1F), size: 48, ring: VigilColors.green),
          ),
        ],
      ),
    );
  }
}
