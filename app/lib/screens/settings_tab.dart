import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../main.dart' show restartFromStartup;
import '../services/account_service.dart';
import '../services/circle_service.dart';
import '../services/fall_detector.dart';
import '../services/location_service.dart';
import '../services/trail_service.dart';
import '../state/app_settings.dart';
import '../theme.dart';
import '../widgets/circle_picker.dart';
import '../widgets/emergency_contacts.dart';
import '../widgets/settings_ui.dart';
import 'auth_screen.dart';
import 'fall_detected_screen.dart';
import 'recorder_screen.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  static const _modeHelp = {
    LocationMode.batterySaver: 'Updates every few minutes. Lowest battery use.',
    LocationMode.smart: 'Fewer updates when you are still, more when moving.',
    LocationMode.precise: 'Updates every 30 seconds. Uses the most battery.',
  };

  static const _sensitivityHelp = {
    Sensitivity.low: 'Fewer false alarms, may miss a soft fall.',
    Sensitivity.normal: 'Balanced for most people.',
    Sensitivity.high: 'Catches more falls, more false alarms.',
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([appSettings, FallDetector.instance]),
        builder: (context, _) {
          final pausedUntil = appSettings.sharingPausedUntil;
          final modelError = FallDetector.instance.loadError;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            children: [
              Text('Settings', style: display(32)),
              const SizedBox(height: 4),
              const Text('Your account, alerts and privacy', style: TextStyle(fontSize: 14, color: VigilColors.muted)),
              const SizedBox(height: 18),
              const _AccountCard(),

              const SettingsLabel('Fall detection'),
              SettingsGroup(children: [
                SettingsTile(
                  icon: Icons.tune,
                  title: 'Sensitivity',
                  subtitle: _sensitivityHelp[appSettings.sensitivity],
                  below: ChoiceBar<Sensitivity>(
                    options: const [(Sensitivity.low, 'Low'), (Sensitivity.normal, 'Normal'), (Sensitivity.high, 'High')],
                    value: appSettings.sensitivity,
                    onChanged: (v) => appSettings.sensitivity = v,
                  ),
                ),
                SettingsTile(
                  icon: Icons.timer_outlined,
                  title: 'Countdown before alert',
                  subtitle: 'Time to tap "I\'m OK" after a fall',
                  below: ChoiceBar<int>(
                    options: const [(15, '15 s'), (30, '30 s'), (60, '60 s')],
                    value: appSettings.countdownSeconds,
                    onChanged: (v) => appSettings.countdownSeconds = v,
                  ),
                ),
                SettingsTile(
                  icon: Icons.school_outlined,
                  title: 'Learn from false alarms',
                  subtitle: 'Keeps the movement when you tap "I\'m OK", to improve the model',
                  trailing: Switch.adaptive(
                    value: appSettings.learnFromFalseAlarms,
                    onChanged: (v) => appSettings.learnFromFalseAlarms = v,
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              SettingsGroup(children: [
                SettingsTile(
                  icon: Icons.play_circle_outline,
                  iconColor: VigilColors.sos,
                  title: 'Test a fall alert',
                  subtitle: 'See what happens after a fall. Nothing is sent if you tap "I\'m OK".',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FallDetectedScreen())),
                ),
                SettingsTile(
                  icon: Icons.sensors,
                  title: 'Record movement data',
                  subtitle: 'Helps train the fall model',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecorderScreen())),
                ),
                SettingsTile(
                  icon: modelError == null ? Icons.psychology_outlined : Icons.error_outline,
                  iconColor: modelError == null ? VigilColors.green : VigilColors.sos,
                  title: 'Check fall model',
                  subtitle: modelError == null ? 'Runs a quick test on this phone' : 'The model could not start. Tap for details.',
                  onTap: () => _checkModel(context),
                ),
              ]),

              const SettingsLabel('Location'),
              SettingsGroup(children: [
                SettingsTile(
                  icon: Icons.my_location,
                  title: 'Update mode',
                  subtitle: _modeHelp[appSettings.locationMode],
                  below: ChoiceBar<LocationMode>(
                    options: const [
                      (LocationMode.batterySaver, 'Saver'),
                      (LocationMode.smart, 'Smart'),
                      (LocationMode.precise, 'Precise'),
                    ],
                    value: appSettings.locationMode,
                    onChanged: (v) => appSettings.locationMode = v,
                  ),
                ),
                SettingsTile(
                  icon: Icons.route,
                  title: 'Location history',
                  subtitle: 'Your circle sees where you were in the last 7 days. Off deletes it.',
                  trailing: Switch.adaptive(
                    value: appSettings.locationHistory,
                    onChanged: (v) {
                      appSettings.locationHistory = v;
                      if (!v) TrailService.instance.deleteAllMine(LocationService.instance.circleIds);
                    },
                  ),
                ),
                if (pausedUntil == null)
                  SettingsTile(
                    icon: Icons.pause_circle_outline,
                    title: 'Pause sharing for 1 hour',
                    subtitle: 'Your circle sees your last place until then',
                    onTap: () => appSettings.pauseSharing(const Duration(hours: 1)),
                  )
                else
                  SettingsTile(
                    icon: Icons.play_circle_outline,
                    iconColor: VigilColors.sos,
                    title: 'Sharing paused',
                    subtitle: 'Until ${TimeOfDay.fromDateTime(pausedUntil).format(context)}. Tap to share again now.',
                    trailing: const Text('Resume',
                        style: TextStyle(color: VigilColors.green, fontWeight: FontWeight.w800)),
                    onTap: appSettings.resumeSharing,
                  ),
              ]),

              const SettingsLabel('Who gets my alerts'),
              const _AlertTargets(),

              const SettingsLabel('Emergency contacts'),
              const EmergencyContactsCard(),

              const SizedBox(height: 24),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, size: 16, color: VigilColors.muted),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Only people in your circle can see your location. Movement data for fall detection stays on your phone.',
                      style: TextStyle(fontSize: 12, height: 1.5, color: VigilColors.muted),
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

/// Which circles get fall and SOS alerts, and whether SOS asks each time.
class _AlertTargets extends StatefulWidget {
  const _AlertTargets();

  @override
  State<_AlertTargets> createState() => _AlertTargetsState();
}

class _AlertTargetsState extends State<_AlertTargets> {
  // One subscription for the life of the page (not a new one per rebuild).
  late final Stream<List<Circle>> _stream = CircleService.instance.myCircles();

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the settings change too, so the switch moves when tapped.
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) => StreamBuilder<List<Circle>>(
      stream: _stream,
      builder: (context, snap) {
        final circles = snap.data ?? const <Circle>[];
        return SettingsGroup(children: [
          SettingsTile(
            icon: Icons.groups_outlined,
            title: 'Alert these circles',
            subtitle: alertCirclesSummary(circles),
            onTap: () => chooseAlertCircles(context),
          ),
          SettingsTile(
            icon: Icons.sos_outlined,
            iconColor: VigilColors.sos,
            title: 'Ask me when I press SOS',
            subtitle: appSettings.askCirclesOnSos
                ? 'Choose the circles each time. It sends by itself after 10 s.'
                : 'SOS goes straight to the circles above',
            trailing: Switch.adaptive(
              value: appSettings.askCirclesOnSos,
              onChanged: (v) => appSettings.askCirclesOnSos = v,
            ),
          ),
        ]);
      },
    ),
    );
  }
}

Future<void> _checkModel(BuildContext context) async {
  final detector = FallDetector.instance;
  final result = await detector.selfTest();
  if (!context.mounted) return;
  final String text;
  if (result == null) {
    text = detector.loadError ??
        'The model is not loaded. Check that both model files are in assets/models and listed in pubspec.yaml.';
  } else {
    final t = detector.threshold;
    String verdict(double p) => p >= t ? 'FALL' : 'no fall';
    text = 'The model runs on this phone.\n\n'
        'Made-up still phone: ${(result.still * 100).toStringAsFixed(1)}% → ${verdict(result.still)}\n'
        'Made-up fall: ${(result.fall * 100).toStringAsFixed(1)}% → ${verdict(result.fall)}\n\n'
        'Alarm threshold (${appSettings.sensitivity.name}): ${(t * 100).toStringAsFixed(1)}%\n'
        'Sensors running: ${detector.running ? 'yes' : 'no'}';
  }
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Fall model check'),
      content: Text(text),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
}

/// Account at the top of Settings: who is signed in, or a prompt to create
/// an account so the circle is not lost after a reinstall.
class _AccountCard extends StatefulWidget {
  const _AccountCard();

  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  AccountService get _account => AccountService.instance;

  Future<void> _openAuth() async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const AuthScreen(purpose: AuthPurpose.save)));
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _editName(String current) async {
    final controller = TextEditingController(text: current == 'You' ? '' : current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.pop(context, v),
          decoration: const InputDecoration(helperText: 'This is how people in your circle see you.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || name.trim() == current) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await CircleService.instance.updateName(name);
      if (mounted) setState(() {});
      messenger.showSnackBar(SnackBar(content: Text('Your circle now sees you as ${name.trim()}.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not change your name. Check your internet.')));
    }
  }

  Future<void> _signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Fall detection and location sharing stop on this phone. Sign in again to get your circle back.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (yes != true) return;
    await _account.signOut();
    restartFromStartup();
  }

  @override
  Widget build(BuildContext context) {
    final saved = _account.isSaved;
    final user = FirebaseAuth.instance.currentUser;
    final name = (LocationService.instance.myName == 'Member' ? null : LocationService.instance.myName) ??
        user?.displayName ??
        'You';
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E5A49), VigilColors.green, Color(0xFF0F3329)],
        ),
        boxShadow: const [BoxShadow(color: Color(0x3317473A), blurRadius: 24, offset: Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: VigilColors.mint, shape: BoxShape.circle),
                child: Text(initial, style: display(24, color: VigilColors.green)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _editName(name),
                      child: Semantics(
                        button: true,
                        label: 'Change your name, $name',
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(name,
                                    style: display(20, color: Colors.white),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.edit, size: 16, color: VigilColors.mint),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      saved ? (_account.email ?? '${_account.providerName} account') : 'Only on this phone',
                      style: const TextStyle(color: VigilColors.mintText, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: saved ? const Color(0x338ED3B4) : const Color(0x33F26B2E),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(saved ? Icons.verified : Icons.warning_amber_rounded,
                        size: 14, color: saved ? VigilColors.mint : const Color(0xFFFFB38A)),
                    const SizedBox(width: 4),
                    Text(saved ? _account.providerName : 'Not saved',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: saved ? VigilColors.mint : const Color(0xFFFFB38A))),
                  ],
                ),
              ),
            ],
          ),
          if (!saved) ...[
            const SizedBox(height: 14),
            const Text(
              'If you reinstall Vigil or change phones, your circle is lost. Create an account to keep it.',
              style: TextStyle(color: VigilColors.mintText, fontSize: 13, height: 1.45),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: saved
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0x668ED3B4), width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout, size: 20),
                    label: const Text('Sign out', style: TextStyle(fontWeight: FontWeight.w700)),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: VigilColors.mint,
                      foregroundColor: VigilColors.green,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _openAuth,
                    icon: const Icon(Icons.person_add_alt_1, size: 20),
                    label: const Text('Sign in or create account', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
          ),
        ],
      ),
    );
  }
}
