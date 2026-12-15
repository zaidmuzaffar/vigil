import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/circle_service.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../widgets/circle_ui.dart';
import 'invite_screen.dart';

/// One circle, like a WhatsApp group's info page: its name, the people in
/// it, and what the user may do here (invite, rename, manage, leave).
class CircleScreen extends StatefulWidget {
  const CircleScreen({super.key, required this.circleId});

  final String circleId;

  @override
  State<CircleScreen> createState() => _CircleScreenState();
}

class _CircleScreenState extends State<CircleScreen> {
  late final Stream<Circle?> _circle = CircleService.instance.circle(widget.circleId);
  StreamSubscription<Map<String, MemberLocation>>? _locSub;
  Map<String, MemberLocation> _locations = {};
  List<CircleMember>? _members;
  String _membersKey = '';

  String? get _me => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _locSub = LocationService.instance.circleLocations().listen((locs) {
      if (mounted) setState(() => _locations = locs);
    });
  }

  @override
  void dispose() {
    _locSub?.cancel();
    super.dispose();
  }

  /// Loads names again only when the member list changed.
  void _loadMembers(Circle c) {
    final key = ([...c.memberIds]..sort()).join(',');
    if (key == _membersKey) return;
    _membersKey = key;
    CircleService.instance.membersOf(c).then((list) {
      if (mounted) setState(() => _members = list);
    }).catchError((Object _) {});
  }

  void _show(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _rename(Circle c) async {
    final controller = TextEditingController(text: c.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Circle name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(context, v),
          decoration: const InputDecoration(hintText: 'e.g. Family, Office, Cycling group'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || name.trim() == c.name) return;
    try {
      await CircleService.instance.renameCircle(c.id, name);
    } catch (_) {
      _show('Could not change the name.');
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VigilColors.sos),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _leave(Circle c) async {
    if (!await _confirm('Leave ${c.name}?',
        'You stop seeing the people in it and they stop seeing you there. Your location and path are removed from it.',
        'Leave')) {
      return;
    }
    final navigator = Navigator.of(context);
    try {
      await CircleService.instance.leaveCircle(c.id);
      navigator.pop();
      _show('You left ${c.name}.');
    } catch (_) {
      _show('Could not leave. Check your internet.');
    }
  }

  Future<void> _delete(Circle c) async {
    if (!await _confirm('Delete ${c.name}?',
        'The circle is deleted for everyone in it. People stay in your other circles.', 'Delete')) {
      return;
    }
    final navigator = Navigator.of(context);
    try {
      await CircleService.instance.deleteCircle(c.id);
      navigator.pop();
      _show('${c.name} was deleted.');
    } catch (_) {
      _show('Could not delete. Check your internet.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Circle?>(
      stream: _circle,
      builder: (context, snap) {
        final c = snap.data;
        if (snap.connectionState == ConnectionState.waiting && c == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (c == null || !c.memberIds.contains(_me)) {
          return Scaffold(
            appBar: AppBar(backgroundColor: VigilColors.ground),
            body: const Center(child: Text('You are no longer in this circle.')),
          );
        }
        _loadMembers(c);
        return _page(c);
      },
    );
  }

  Widget _page(Circle c) {
    final me = _me;
    final members = _members;
    final canRename = c.can(me, AdminPower.rename);
    final canInvite = c.can(me, AdminPower.invite);
    final role = c.isOwner(me)
        ? 'You made this circle'
        : c.isAdmin(me)
            ? 'You are an admin'
            : 'Member';

    return Scaffold(
      backgroundColor: VigilColors.ground,
      appBar: AppBar(backgroundColor: VigilColors.ground, title: Text(c.name, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
            child: Column(
              children: [
                // Picture: admins with the "name and photo" power can change it.
                GestureDetector(
                  onTap: canRename ? () => editCirclePhoto(context, c) : null,
                  child: Semantics(
                    button: canRename,
                    label: canRename ? 'Change circle picture' : null,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleIcon(circle: c, size: 88),
                        if (canRename)
                          Positioned(
                            right: -6,
                            bottom: -6,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: VigilColors.green,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3),
                              ),
                              child: const Icon(Icons.photo_camera, size: 16, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: canRename ? () => _rename(c) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(c.name, textAlign: TextAlign.center, style: display(24))),
                        if (canRename) ...[
                          const SizedBox(width: 6),
                          Semantics(
                            label: 'Change circle name',
                            child: const Icon(Icons.edit, size: 18, color: VigilColors.green),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text('${c.size} ${c.size == 1 ? 'person' : 'people'} · $role',
                    style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
                if (canInvite) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: VigilColors.green,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => InviteScreen(circleId: c.id, circleName: c.name))),
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Invite people', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text('${c.size} ${c.size == 1 ? 'PERSON' : 'PEOPLE'}',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w800, color: VigilColors.muted, letterSpacing: 1.1)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: members == null
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    children: [
                      for (final m in _ordered(c, members))
                        MemberRow(
                          member: m,
                          location: _locations[m.uid],
                          isYou: m.uid == me,
                          tag: c.isOwner(m.uid)
                              ? 'Creator'
                              : c.isAdmin(m.uid)
                                  ? 'Admin'
                                  : null,
                          onTap: m.uid == me ? null : () => openMemberSheet(context, m, _locations[m.uid], circle: c),
                        ),
                      if (c.size == 1)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(8, 4, 8, 14),
                          child: Text('Nobody else yet. Invite people so they can see you and get your alerts.',
                              style: TextStyle(fontSize: 13, color: VigilColors.muted, height: 1.4)),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 22),
          if (c.isOwner(me))
            _dangerButton(Icons.delete_outline, 'Delete circle', () => _delete(c))
          else
            _dangerButton(Icons.logout, 'Leave circle', () => _leave(c)),
        ],
      ),
    );
  }

  /// Creator first, then admins, then everyone else, each by name.
  List<CircleMember> _ordered(Circle c, List<CircleMember> list) {
    int rank(CircleMember m) => c.isOwner(m.uid) ? 0 : (c.isAdmin(m.uid) ? 1 : 2);
    return [...list]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }

  Widget _dangerButton(IconData icon, String label, VoidCallback onPressed) {
    return SizedBox(
      height: 52,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: VigilColors.sos,
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFF3B49A), width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
  }
}
