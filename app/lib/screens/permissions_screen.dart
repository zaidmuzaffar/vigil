import 'package:flutter/material.dart';

import '../theme.dart';
import 'main_shell.dart';

class _Permission {
  const _Permission(this.icon, this.title, this.description, this.background, this.foreground);

  final IconData icon;
  final String title;
  final String description;
  final Color background;
  final Color foreground;
}

/// Onboarding step that explains each permission before asking for it.
/// The buttons are a preview; the real system prompts are wired up in week 4.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  static const _items = [
    _Permission(Icons.location_on_outlined, 'Location · Always',
        'Lets your circle see you, even when the app is closed', Color(0xFFE4EEF7), Color(0xFF173E5E)),
    _Permission(Icons.monitor_heart_outlined, 'Motion sensors',
        'Detects falls. Movement data never leaves your phone', VigilColors.safeBg, VigilColors.safeText),
    _Permission(Icons.notifications_none, 'Notifications',
        'So you hear about falls and SOS right away', Color(0xFFFDF0DC), Color(0xFF8A4B05)),
    _Permission(Icons.battery_charging_full, 'Battery optimization off',
        'Stops your phone from closing Vigil in the background', Color(0xFFF2E8E2), Color(0xFF9A3412)),
  ];

  final Set<String> _granted = {};

  @override
  Widget build(BuildContext context) {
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
                  Text('A few permissions keep you safe', style: display(28).copyWith(height: 1.15)),
                  const SizedBox(height: 6),
                  const Text('You can change any of these later in Settings.',
                      style: TextStyle(fontSize: 14, color: VigilColors.muted)),
                  const SizedBox(height: 18),
                  for (final p in _items) ...[
                    _tile(p),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const MainShell()),
                    (route) => false,
                  ),
                  child: const Text('Continue'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(_Permission p) {
    final done = _granted.contains(p.title);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: VigilColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(14)),
            child: Icon(p.icon, color: p.foreground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(p.description, style: const TextStyle(fontSize: 13, height: 1.4, color: VigilColors.muted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          done
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check, size: 18, color: VigilColors.safeText),
                    SizedBox(width: 4),
                    Text('Done', style: TextStyle(fontWeight: FontWeight.w700, color: VigilColors.safeText)),
                  ],
                )
              : FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => setState(() => _granted.add(p.title)),
                  child: const Text('Allow'),
                ),
        ],
      ),
    );
  }
}
