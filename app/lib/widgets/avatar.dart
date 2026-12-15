import 'package:flutter/material.dart';

/// Round avatar with a person's initial.
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.letter,
    required this.background,
    required this.foreground,
    this.size = 44,
    this.ring,
  });

  final String letter;
  final Color background;
  final Color foreground;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        shape: BoxShape.circle,
        border: ring == null ? null : Border.all(color: ring!, width: 3),
      ),
      child: Text(
        letter,
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * 0.36, color: foreground),
      ),
    );
  }
}
