import 'package:flutter/material.dart';

import '../theme.dart';

/// Temporary screen for parts of the app that are built in later weeks.
class PlaceholderTab extends StatelessWidget {
  const PlaceholderTab({super.key, required this.icon, required this.title, required this.note});

  final IconData icon;
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: VigilColors.safeBg, shape: BoxShape.circle),
                child: Icon(icon, size: 34, color: VigilColors.green),
              ),
              const SizedBox(height: 16),
              Text(title, style: display(24), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(note,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, height: 1.5, color: VigilColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Same placeholder, as a full page with a back button.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: VigilColors.ground),
      body: PlaceholderTab(icon: Icons.construction_outlined, title: title, note: note),
    );
  }
}
