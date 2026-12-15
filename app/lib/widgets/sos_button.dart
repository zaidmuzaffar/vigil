import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Big round SOS button that only fires after being held for 3 seconds,
/// so it cannot be set off by an accidental tap.
///
/// While held, a ring fills around the button and the phone ticks once a
/// second. Soft rings pulse around it when idle (not with "reduce motion").
class SosButton extends StatefulWidget {
  const SosButton({super.key, required this.onTriggered, this.subtitle = 'Sends your location to your circle'});

  final VoidCallback onTriggered;
  final String subtitle;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> with TickerProviderStateMixin {
  static const _holdTime = Duration(seconds: 3);
  static const _size = 172.0;

  late final AnimationController _hold = AnimationController(vsync: this, duration: _holdTime)
    ..addListener(_tick)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        _hold.reset();
        _lastSecond = 0;
        widget.onTriggered();
      }
    });

  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  int _lastSecond = 0;
  Offset? _downAt; // where the finger went down
  Timer? _arming; // the hold starts only after the finger rests a moment
  bool _armed = false; // the hold has started
  bool _scrolling = false; // this touch is a scroll, not a press
  Drag? _scrollDrag; // passes a scroll that started on the button on to the page

  /// A finger that rests this long starts the hold; moving before that is a scroll.
  static const _armDelay = Duration(milliseconds: 200);

  /// Movement before the hold starts that counts as scrolling.
  static const _scrollSlop = 8.0;

  /// How far the finger may wobble once the hold has started.
  static const _slack = 90.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  /// A light tick for each full second held, so the user feels it counting.
  void _tick() {
    final second = (_hold.value * _holdTime.inSeconds).floor();
    if (_hold.status == AnimationStatus.forward && second > _lastSecond) {
      _lastSecond = second;
      HapticFeedback.mediumImpact();
    }
  }

  void _down(PointerDownEvent e) {
    _downAt = e.position;
    _armed = false;
    _scrolling = false;
    _lastSecond = 0;
    _arming?.cancel();
    _arming = Timer(_armDelay, () {
      if (_downAt == null || _scrolling || !mounted) return;
      _armed = true;
      HapticFeedback.selectionClick();
      _hold.forward();
    });
  }

  void _move(PointerMoveEvent e) {
    final start = _downAt;
    if (start == null) return;
    final moved = (e.position - start).distance;
    if (!_armed && moved > _scrollSlop) {
      // Moving straight away: the user is scrolling the page, not pressing SOS.
      _scrolling = true;
      _arming?.cancel();
    } else if (_armed && moved > _slack) {
      _up(); // slid far off the button
    }
  }

  void _up() {
    _arming?.cancel();
    if (_downAt == null) return;
    _downAt = null;
    _armed = false;
    _lastSecond = 0;
    _hold.reverse();
  }

  // The button wins drags that start on it, so the page cannot steal a hold.
  // When the touch turned out to be a scroll, the drag is handed to the page.
  void _dragStart(DragStartDetails d) {
    if (_armed) return; // holding: ignore wobble, keep the page still
    _scrolling = true;
    _arming?.cancel();
    _scrollDrag = Scrollable.maybeOf(context)?.position.drag(d, () => _scrollDrag = null);
  }

  void _dragUpdate(DragUpdateDetails d) => _scrollDrag?.update(d);

  void _dragEnd(DragEndDetails d) {
    _scrollDrag?.end(d);
    _scrollDrag = null;
  }

  void _dragCancel() {
    _scrollDrag?.cancel();
    _scrollDrag = null;
  }

  @override
  void dispose() {
    _arming?.cancel();
    _scrollDrag?.cancel();
    _hold.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5EF),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFF6D5C4)),
      ),
      child: Column(
        children: [
          Text('EMERGENCY',
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: VigilColors.sos.withValues(alpha: 0.9))),
          const SizedBox(height: 14),
          Semantics(
            button: true,
            label: 'SOS. Press and hold for 3 seconds to alert your circle',
            // Raw pointer events decide press vs scroll: resting the finger
            // starts the hold, moving at once scrolls the page instead.
            child: Listener(
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerUp: (_) => _up(),
              onPointerCancel: (_) => _up(),
              child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: _dragStart,
              onVerticalDragUpdate: _dragUpdate,
              onVerticalDragEnd: _dragEnd,
              onVerticalDragCancel: _dragCancel,
              child: SizedBox.square(
                dimension: _size + 56,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_hold, _pulse]),
                  builder: (context, _) => _button(),
                ),
              ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _hold,
            builder: (context, _) {
              final holding = _hold.value > 0 && _hold.status == AnimationStatus.forward;
              final left = (_holdTime.inSeconds - _hold.value * _holdTime.inSeconds).ceil().clamp(1, 3);
              return Text(
                holding ? 'Keep holding… $left' : 'Press and hold for 3 seconds',
                style: display(18, color: VigilColors.ink),
              );
            },
          ),
          const SizedBox(height: 4),
          Text(widget.subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
        ],
      ),
    );
  }

  Widget _button() {
    final progress = _hold.value;
    final pressed = progress > 0;
    return Stack(
      alignment: Alignment.center,
      children: [
        // Soft pulsing rings while idle.
        if (!pressed)
          for (final offset in const [0.0, 0.5])
            _PulseRing(t: (_pulse.value + offset) % 1, size: _size),
        // Hold progress ring.
        SizedBox.square(
          dimension: _size + 26,
          child: CustomPaint(painter: _RingPainter(progress)),
        ),
        AnimatedScale(
          scale: pressed ? 0.94 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: _size,
            height: _size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.3, -0.4),
                radius: 1.0,
                colors: [Color(0xFFF26B2E), Color(0xFFC2410C), Color(0xFF8F2E07)],
                stops: [0.0, 0.6, 1.0],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFC2410C).withValues(alpha: pressed ? 0.55 : 0.35),
                  blurRadius: pressed ? 36 : 24,
                  spreadRadius: pressed ? 4 : 0,
                  offset: const Offset(0, 10),
                ),
              ],
              border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('SOS', style: display(46, color: Colors.white, weight: FontWeight.w800).copyWith(letterSpacing: 2)),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.touch_app, size: 14, color: Color(0xFFFFE3D6)),
                    const SizedBox(width: 4),
                    Text(pressed ? 'HOLDING' : 'HOLD 3 S',
                        style: const TextStyle(
                            color: Color(0xFFFFE3D6), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PulseRing extends StatelessWidget {
  const _PulseRing({required this.t, required this.size});

  final double t; // 0..1
  final double size;

  @override
  Widget build(BuildContext context) {
    final d = size + 56 * Curves.easeOut.transform(t);
    return IgnorePointer(
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: VigilColors.sos.withValues(alpha: 0.16 * (1 - t)),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = const Color(0xFFF6D5C4);
    canvas.drawArc(rect.deflate(3), 0, math.pi * 2, false, track);
    if (progress <= 0) return;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = VigilColors.sosDark;
    canvas.drawArc(rect.deflate(3), -math.pi / 2, math.pi * 2 * progress, false, fill);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
