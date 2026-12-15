import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Colours of the opening screen: a deep, almost black teal, so it feels calm
/// and premium rather than "bright green".
class SplashColors {
  static const top = Color(0xFF0F1B1E);
  static const bottom = Color(0xFF070C0D);
  static const glow = Color(0xFF1F5C4C);
  static const accent = Color(0xFFE8590C); // the orange from the app icon
  static const tagline = Color(0xFF8FA9A2);
}

/// The opening animation: a "V" appears in the middle, then slides left
/// while "i", "g", "i", "l" come out of it one by one, left to right. A dot
/// and the tagline follow. With "reduce motion" on, the word simply fades in.
class VigilSplash extends StatefulWidget {
  const VigilSplash({super.key});

  /// How long the whole animation takes.
  static const duration = Duration(milliseconds: 2600);

  @override
  State<VigilSplash> createState() => _VigilSplashState();
}

class _VigilSplashState extends State<VigilSplash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: VigilSplash.duration);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 0..1 progress of the part of the animation between [from] and [to].
  double _part(double from, double to, [Curve curve = Curves.easeOutCubic]) {
    final t = ((_c.value - from) / (to - from)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SplashColors.bottom,
      body: Semantics(
        label: 'Vigil. Safety that stays with your people.',
        child: ExcludeSemantics(
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [SplashColors.top, SplashColors.bottom],
              ),
            ),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) => Stack(
                // Fill the whole screen; the logo sits in its centre.
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  // Soft glow behind the word.
                  Center(child: Opacity(
                    opacity: 0.55 * _part(0.0, 0.5),
                    child: Container(
                      width: 420,
                      height: 420,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [SplashColors.glow.withValues(alpha: 0.55), SplashColors.glow.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  )),
                  Center(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _word(context),
                      const SizedBox(height: 14),
                      Opacity(
                        opacity: _part(0.78, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, 8 * (1 - _part(0.78, 1.0))),
                          child: const Text(
                            'Safety that stays with your people',
                            style: TextStyle(
                              color: SplashColors.tagline,
                              fontSize: 14,
                              letterSpacing: 0.4,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )),
                  // A thin loading line at the bottom, only after the logo is in.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: MediaQuery.paddingOf(context).bottom + 48,
                    child: Center(child: Opacity(
                      opacity: _part(0.85, 1.0),
                      child: const SizedBox(
                        width: 42,
                        child: LinearProgressIndicator(
                          minHeight: 2.5,
                          color: SplashColors.accent,
                          backgroundColor: Color(0x22FFFFFF),
                        ),
                      ),
                    )),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "V" alone in the centre first; then the rest of the word comes out of it.
  Widget _word(BuildContext context) {
    final style = display(64, color: Colors.white, weight: FontWeight.w800).copyWith(letterSpacing: -1, height: 1);
    // Measure the "V" and the whole word, to start with the V in the middle.
    double width(String s) =>
        (TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout()).width;
    final vWidth = width('V');
    final restWidth = width('igil');
    const dotSize = 11.0;
    const dotGap = 5.0;
    final fullWidth = vWidth + restWidth + dotGap + dotSize;

    // 1) The V pops in (0 → 0.28).
    // A short empty moment first, so the V clearly appears rather than being there already.
    final vIn = _part(0.1, 0.34, Curves.easeOutBack);
    final vFade = _part(0.1, 0.24);
    // 2) The V slides from the centre to its place (0.28 → 0.62).
    final slide = _part(0.38, 0.64, Curves.easeInOutCubic);
    final startShift = (fullWidth - vWidth) / 2;
    final shift = startShift * (1 - slide);

    const letters = ['i', 'g', 'i', 'l'];
    return SizedBox(
      width: fullWidth,
      height: 76,
      child: Transform.translate(
        offset: Offset(shift, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Transform.scale(
              scale: 0.3 + 0.7 * vIn,
              child: Opacity(opacity: vFade, child: Text('V', style: style)),
            ),
            // The letters are clipped at the V's edge, so they seem to come out of it.
            ClipRect(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < letters.length; i++)
                    Builder(builder: (context) {
                      // 3) Each letter in turn, left to right (0.42 → 0.86).
                      final start = 0.46 + i * 0.07;
                      final t = _part(start, math.min(start + 0.16, 1.0));
                      return Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(-28 * (1 - t), 0),
                          child: Text(letters[i], style: style),
                        ),
                      );
                    }),
                ],
              ),
            ),
            const SizedBox(width: dotGap),
            // 4) The orange dot lands last.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Transform.scale(
                scale: _part(0.78, 0.9, Curves.easeOutBack),
                child: Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: const BoxDecoration(color: SplashColors.accent, shape: BoxShape.circle),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
