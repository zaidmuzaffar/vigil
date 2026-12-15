import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_settings.dart';
import '../theme.dart';
import 'settings_ui.dart';

/// Settings card: the emergency service number plus people to call,
/// added from the phone's contacts or typed in.
class EmergencyContactsCard extends StatelessWidget {
  const EmergencyContactsCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) {
        final contacts = appSettings.emergencyContacts;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroup(children: [
              SettingsTile(
                icon: Icons.local_hospital_outlined,
                iconColor: VigilColors.sos,
                title: 'Emergency service',
                subtitle: appSettings.emergencyNumber,
                trailing: const SizedBox(
                  height: 44,
                  child: Center(
                    child: Text('Change', style: TextStyle(color: VigilColors.green, fontWeight: FontWeight.w800)),
                  ),
                ),
                onTap: () => _editServiceNumber(context),
              ),
              for (final c in contacts)
                SettingsTile(
                  icon: Icons.person_outline,
                  title: c.name,
                  subtitle: c.number,
                  trailing: _EndIcon(
                    icon: Icons.remove_circle,
                    color: const Color(0xFFB4BCB7),
                    label: 'Remove ${c.name}',
                    onTap: () => _confirmRemove(context, c),
                  ),
                ),
              SettingsTile(
                icon: Icons.contacts_outlined,
                title: 'Add from contacts',
                subtitle: 'Choose someone saved on your phone',
                trailing: const _EndIcon(icon: Icons.add_circle, color: VigilColors.green),
                onTap: () => _addFromPhone(context),
              ),
              SettingsTile(
                icon: Icons.dialpad,
                title: 'Type a number',
                subtitle: 'Add a name and number yourself',
                trailing: const _EndIcon(icon: Icons.add_circle, color: VigilColors.green),
                onTap: () => _addByHand(context),
              ),
            ]),
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 10, 6, 0),
              child: Text(
                '"Call for help" on the help screen lets you choose who to call from this list. '
                'Fall and SOS alerts still go to everyone in your circles.',
                style: TextStyle(fontSize: 12.5, height: 1.45, color: VigilColors.muted),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Round icon at the end of a row. Every one is the same size and sits on the
/// same line, so plus and minus buttons line up.
class _EndIcon extends StatelessWidget {
  const _EndIcon({required this.icon, required this.color, this.label, this.onTap});

  final IconData icon;
  final Color color;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glyph = SizedBox(width: 44, height: 44, child: Center(child: Icon(icon, size: 26, color: color)));
    if (onTap == null) return ExcludeSemantics(child: glyph);
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(onTap: onTap, radius: 24, child: ExcludeSemantics(child: glyph)),
    );
  }
}

/// Asks before removing someone from the emergency list.
Future<void> _confirmRemove(BuildContext context, EmergencyContact c) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Remove contact?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: VigilColors.ground, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                const Icon(Icons.person_outline, color: VigilColors.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(c.number, style: const TextStyle(fontSize: 14, color: VigilColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('They will no longer be offered when you tap "Call for help".'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: VigilColors.sos),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (yes == true) appSettings.removeEmergencyContact(c);
}

/// Picks someone from the phone's contacts and adds them.
Future<void> _addFromPhone(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    // flutter_contacts 2.x: the picker needs no permission on iPhone; on Android,
    // reading the picked contact's numbers needs READ_CONTACTS.
    if (!kIsWeb && Platform.isAndroid) {
      final status = await FlutterContacts.permissions.request(PermissionType.read);
      if (status != PermissionStatus.granted && status != PermissionStatus.limited) {
        messenger.showSnackBar(const SnackBar(content: Text('Allow Vigil to read contacts, or type the number.')));
        return;
      }
    }
    final contact = await FlutterContacts.native.showPicker(
      properties: {ContactProperty.name, ContactProperty.phone},
    );
    if (contact == null) return; // closed without choosing
    final name = (contact.displayName ?? '').trim();
    final numbers = <String>{for (final p in contact.phones) p.number.trim()}.where((n) => n.isNotEmpty).toList();
    if (numbers.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text('${name.isEmpty ? 'This contact' : name} has no phone number.')));
      return;
    }
    if (!context.mounted) return;
    final number = numbers.length == 1 ? numbers.first : await _chooseNumber(context, name, numbers);
    if (number == null) return;
    appSettings.addEmergencyContact(EmergencyContact(name: name, number: number));
  } catch (e) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not open your contacts. Type the number instead.')));
  }
}

Future<String?> _chooseNumber(BuildContext context, String name, List<String> numbers) {
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('Which number for $name?'),
      children: [
        for (final n in numbers)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, n), child: Text(n, style: const TextStyle(fontSize: 16))),
      ],
    ),
  );
}

/// Adds a name and number typed by hand.
Future<void> _addByHand(BuildContext context) async {
  final name = TextEditingController();
  final number = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Add emergency contact'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name (e.g. Abbu, Dr. Khan)'),
          ),
          TextField(
            controller: number,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
      ],
    ),
  );
  if (ok == true && number.text.trim().isNotEmpty) {
    appSettings.addEmergencyContact(EmergencyContact(name: name.text, number: number.text));
  }
  name.dispose();
  number.dispose();
}

Future<void> _editServiceNumber(BuildContext context) async {
  final controller = TextEditingController(text: appSettings.emergencyNumber);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Emergency service number'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(controller: controller, keyboardType: TextInputType.phone, autofocus: true),
          const SizedBox(height: 10),
          const Text('Pakistan: 1122 (Rescue), 15 (Police), 115 (Edhi). Europe: 112.',
              style: TextStyle(fontSize: 13, color: VigilColors.muted)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
      ],
    ),
  );
  controller.dispose();
  if (result != null && result.trim().isNotEmpty) appSettings.emergencyNumber = result;
}

/// "Call for help": asks who to call when there is more than one choice,
/// then opens the phone app. Returns false if the call could not be started.
Future<bool> callForHelp(BuildContext context) async {
  final choices = [
    EmergencyContact(name: 'Emergency service', number: appSettings.emergencyNumber),
    ...appSettings.emergencyContacts,
  ];
  EmergencyContact? pick = choices.first;
  if (choices.length > 1) {
    pick = await showModalBottomSheet<EmergencyContact>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Who do you want to call?', style: display(22)),
              ),
              for (final c in choices)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: c == choices.first ? VigilColors.sos : VigilColors.safeBg,
                    child: Icon(c == choices.first ? Icons.local_hospital : Icons.person,
                        color: c == choices.first ? Colors.white : VigilColors.green),
                  ),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(c.number),
                  trailing: const Icon(Icons.call, color: VigilColors.green),
                  onTap: () => Navigator.pop(context, c),
                ),
            ],
          ),
        ),
      ),
    );
  }
  if (pick == null) return true; // closed without choosing
  return launchUrl(Uri(scheme: 'tel', path: pick.number.replaceAll(' ', '')));
}
