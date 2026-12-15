import 'package:flutter/material.dart';

import '../theme.dart';

/// Small coloured square with an icon, at the start of a settings row.
class SettingsIcon extends StatelessWidget {
  const SettingsIcon(this.icon, {super.key, this.color = VigilColors.green, this.background});

  final IconData icon;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

/// Upper-case label above a group of rows.
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: VigilColors.muted, letterSpacing: 1.1),
      ),
    );
  }
}

/// White rounded card holding rows, with thin lines between them.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(const Divider(height: 1, thickness: 1, indent: 66, color: VigilColors.line));
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x0D14201C), blurRadius: 18, offset: Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items),
    );
  }
}

/// One row: icon, title, optional subtitle, and something at the end
/// (a switch, a value, or an arrow when [onTap] opens something).
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor = VigilColors.green,
    this.titleColor,
    this.below,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color iconColor;
  final Color? titleColor;

  /// Extra content under the title row, e.g. a choice bar.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final end = trailing ?? (onTap != null ? const Icon(Icons.chevron_right, color: Color(0xFFA4ADA8)) : null);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SettingsIcon(icon, color: iconColor),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w700, color: titleColor ?? VigilColors.ink)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: const TextStyle(fontSize: 13, height: 1.35, color: VigilColors.muted)),
                        ],
                      ],
                    ),
                  ),
                  if (end != null) ...[const SizedBox(width: 8), end],
                ],
              ),
              if (below != null) ...[
                const SizedBox(height: 12),
                Padding(padding: const EdgeInsets.only(left: 52), child: below!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped choice between a few options, with a sliding white thumb.
class ChoiceBar<T> extends StatelessWidget {
  const ChoiceBar({super.key, required this.options, required this.value, required this.onChanged});

  /// Value and label for each option, in order.
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final index = options.indexWhere((o) => o.$1 == value).clamp(0, options.length - 1);
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: VigilColors.ground, borderRadius: BorderRadius.circular(14)),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: still ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: const [BoxShadow(color: Color(0x1F14201C), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (v, label) in options)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: v == value,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(11),
                          onTap: () => onChanged(v),
                          child: Center(
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: v == value ? FontWeight.w800 : FontWeight.w600,
                                color: v == value ? VigilColors.green : VigilColors.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
