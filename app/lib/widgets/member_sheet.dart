import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../app_navigator.dart';
import '../screens/trail_screen.dart';
import '../services/alert_service.dart';
import '../services/circle_service.dart';
import '../state/app_settings.dart';
import 'settings_ui.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../util/time_ago.dart';
import 'avatar.dart';
import 'map_layers.dart';

/// Small battery label, orange when the battery is nearly empty.
class BatteryChip extends StatelessWidget {
  const BatteryChip({super.key, required this.member});

  final MemberLocation member;

  @override
  Widget build(BuildContext context) {
    final level = member.battery;
    if (level == null) return const SizedBox.shrink();
    final low = member.lowBattery;
    final icon = member.charging
        ? Icons.battery_charging_full
        : level <= 15
            ? Icons.battery_alert
            : level <= 50
                ? Icons.battery_3_bar
                : Icons.battery_full;
    final color = low ? VigilColors.sos : VigilColors.muted;
    return Semantics(
      label: 'Battery $level percent${member.charging ? ', charging' : ''}',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 2),
            Text('$level%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}

/// Opens a sheet with everything known about one circle member.
/// [onShowOnMap] is shown as a button when the caller can move a map.
Future<void> showMemberSheet(
  BuildContext context,
  MemberLocation member, {
  required (Color, Color) colors,
  VoidCallback? onShowOnMap,
  Circle? circle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true, // tall enough for the alert history
    backgroundColor: Colors.white,
    builder: (context) => _MemberSheet(member: member, colors: colors, onShowOnMap: onShowOnMap, circle: circle),
  );
}

class _MemberSheet extends StatelessWidget {
  const _MemberSheet({required this.member, required this.colors, this.onShowOnMap, this.circle});

  final MemberLocation member;
  final (Color, Color) colors;
  final VoidCallback? onShowOnMap;

  /// The circle the sheet was opened from, for remove / admin actions.
  final Circle? circle;

  Future<void> _directions() async {
    final ok = await openDirections(member.lat!, member.lng!);
    if (!ok) {
      final ctx = appNavigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Could not open a maps app.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = member;
    final (bg, fg) = colors;
    final rows = <(IconData, String)>[
      if (m.hiddenFromMe)
        (Icons.visibility_off_outlined, '${m.name} does not share their location with you')
      else if (m.updatedAt == null && !m.sharing)
        (Icons.schedule, 'Has not shared a location yet')
      else
        (Icons.schedule, m.sharing ? 'Updated ${timeAgo(m.updatedAt)}' : 'Location sharing is paused'),
      if (m.hasPosition && m.moving) (Icons.directions_walk, 'Moving at ${m.speedKmh!.round()} km/h'),
      if (m.hasPosition && !m.moving) (Icons.accessibility_new, 'Not moving'),
      if (m.hasPosition && m.accuracy != null) (Icons.gps_fixed, 'Accurate to about ${m.accuracy!.round()} m'),
      if (m.battery != null)
        (
          m.charging ? Icons.battery_charging_full : Icons.battery_std,
          'Battery ${m.battery}%${m.charging ? ', charging' : m.lowBattery ? ', almost empty' : ''}',
        ),
    ];

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Avatar(letter: m.name.isEmpty ? '?' : m.name[0].toUpperCase(), background: bg, foreground: fg, size: 52),
                const SizedBox(width: 14),
                Expanded(child: Text(m.name, style: display(24))),
              ],
            ),
            const SizedBox(height: 14),
            for (final (icon, text) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: icon == Icons.battery_std && m.lowBattery ? VigilColors.sos : VigilColors.muted),
                    const SizedBox(width: 12),
                    Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            if (!m.hiddenFromMe) SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(MaterialPageRoute(builder: (_) => TrailScreen(member: m)));
                },
                icon: const Icon(Icons.route),
                label: const Text('Where they have been'),
              ),
            ),
            const SizedBox(height: 10),
            if (m.hasPosition) ...[
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: VigilColors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _directions,
                  icon: const Icon(Icons.directions),
                  label: const Text('Directions'),
                ),
              ),
              if (onShowOnMap != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 52,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      onShowOnMap!();
                    },
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Show on map'),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 22),
            Text('What ${m.name} gets from you', style: display(18)),
            const SizedBox(height: 8),
            _SharingChoices(uid: m.uid, name: m.name),
            if (circle != null) ...[
              const SizedBox(height: 22),
              _CircleAdminActions(circle: circle!, uid: m.uid, name: m.name),
            ],
            const SizedBox(height: 22),
            _AlertHistory(uid: m.uid, name: m.name),
          ],
        ),
        ),
      ),
    );
  }
}

/// The person's recent falls and SOS alerts: when, who came, who marked them safe.
class _AlertHistory extends StatelessWidget {
  const _AlertHistory({required this.uid, required this.name});

  final String uid;
  final String name;

  Future<void> _clear(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear this history?'),
        content: Text("$name's falls and SOS alerts are removed from this phone. "
            'Other people in the circle still see them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VigilColors.sos),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (yes == true) appSettings.clearHistory(uid);
  }

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  String _when(BuildContext context, DateTime? t) {
    if (t == null) return 'Just now';
    final time = TimeOfDay.fromDateTime(t).format(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today, $time';
    if (diff == 1) return 'Yesterday, $time';
    return '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}, $time';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) => StreamBuilder<List<CircleAlert>>(
        stream: AlertService.instance.historyOf(uid, limit: 20),
        builder: (context, snap) {
          final all = snap.data;
          final list = all?.where((a) => !appSettings.isCleared(uid, a.createdAt)).take(5).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Falls and SOS', style: display(18))),
                  if (list != null && list.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: VigilColors.sos),
                      onPressed: () => _clear(context),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                      label: const Text('Clear'),
                    ),
                ],
              ),
              if (list == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child:
                      Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))),
                )
              else if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No falls or SOS alerts.', style: TextStyle(fontSize: 14, color: VigilColors.muted)),
                )
              else
                for (final a in list) _item(context, a),
            ],
          );
        },
      ),
    );
  }

  Widget _item(BuildContext context, CircleAlert a) {
    final isFall = a.type == AlertType.fall;
    final lines = <String>[];
    if (a.helpers.isNotEmpty) {
      lines.add('Came: ${[for (final h in a.helpers) h.arrived ? '${h.name} (reached)' : h.name].join(', ')}');
    } else if (a.responders.isNotEmpty) {
      lines.add('Came: ${a.responders.join(', ')}');
    } else if (!a.active) {
      lines.add('Nobody needed to come');
    }
    if (a.active) {
      lines.add('Still open');
    } else {
      final at = a.resolvedAt == null ? '' : ' at ${TimeOfDay.fromDateTime(a.resolvedAt!).format(context)}';
      lines.add(a.resolvedByHelper
          ? 'Marked safe by ${a.resolvedBy ?? 'someone'}$at'
          : 'Marked themselves safe$at');
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: a.active ? const Color(0xFFFFF1EA) : VigilColors.ground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isFall ? Icons.monitor_heart_outlined : Icons.sos, color: a.active ? VigilColors.sos : VigilColors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${isFall ? 'Fall' : 'SOS'} · ${_when(context, a.createdAt)}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(l, style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// Two switches: whether this person sees the user's location, and whether
/// they get the user's fall and SOS alerts.
class _SharingChoices extends StatelessWidget {
  const _SharingChoices({required this.uid, required this.name});

  final String uid;
  final String name;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSettings,
      builder: (context, _) {
        final location = appSettings.sharesLocationWith(uid);
        final alerts = appSettings.sendsAlertsTo(uid);
        return Container(
          decoration: BoxDecoration(color: VigilColors.ground, borderRadius: BorderRadius.circular(20)),
          child: Column(
            children: [
              SettingsTile(
                icon: location ? Icons.location_on_outlined : Icons.location_off_outlined,
                title: 'Sees my location',
                subtitle: location ? 'On the map and in your path' : 'Hidden from $name',
                trailing: Switch.adaptive(
                  value: location,
                  onChanged: (v) {
                    appSettings.setShareLocationWith(uid, v);
                    LocationService.instance.applyHiddenFrom();
                  },
                ),
              ),
              const Divider(height: 1, indent: 66, color: VigilColors.line),
              SettingsTile(
                icon: alerts ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
                iconColor: alerts ? VigilColors.green : VigilColors.sos,
                title: 'Gets my fall and SOS alerts',
                subtitle: alerts ? 'Their phone rings if you need help' : '$name is not alerted',
                trailing: Switch.adaptive(
                  value: alerts,
                  onChanged: (v) => appSettings.setSendAlertsTo(uid, v),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// What the user may do to this person in [circle]: make them admin or
/// change their powers, take admin away, or remove them.
class _CircleAdminActions extends StatelessWidget {
  const _CircleAdminActions({required this.circle, required this.uid, required this.name});

  final Circle circle;
  final String uid;
  final String name;

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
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

  Future<void> _run(BuildContext context, Future<void> Function() action, String done, {bool close = true}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await action();
      if (close) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('That did not work. You may not be allowed, or you are offline.')));
    }
  }

  /// Checkboxes for what an admin may do.
  Future<Set<AdminPower>?> _pickPowers(BuildContext context, Set<AdminPower> start, {required bool isNew}) {
    return showDialog<Set<AdminPower>>(
      context: context,
      builder: (context) {
        var chosen = {...start};
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(isNew ? 'Make $name admin' : "$name's admin powers"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('What may $name do in ${circle.name}?',
                    style: const TextStyle(fontSize: 14, color: VigilColors.muted)),
                const SizedBox(height: 8),
                for (final p in AdminPower.values)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: chosen.contains(p),
                    title: Text(p.label),
                    onChanged: (v) => setState(() => v == true ? chosen.add(p) : chosen.remove(p)),
                  ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, chosen), child: Text(isNew ? 'Make admin' : 'Save')),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;
    final c = circle;
    final targetIsOwner = c.isOwner(uid);
    final targetIsAdmin = c.isAdmin(uid);
    final canManage = c.can(me, AdminPower.manageAdmins) && !targetIsOwner && uid != me;
    final canRemove = c.canRemove(me, uid);
    final role = targetIsOwner
        ? 'Made ${c.name}'
        : targetIsAdmin
            ? 'Admin of ${c.name}'
            : 'Member of ${c.name}';
    final powers = c.admins[uid] ?? const <AdminPower>{};

    final tiles = <Widget>[
      SettingsTile(
        icon: targetIsOwner || targetIsAdmin ? Icons.shield_outlined : Icons.person_outline,
        title: role,
        subtitle: targetIsAdmin && !targetIsOwner
            ? (powers.isEmpty ? 'No admin powers yet' : powers.map((p) => p.label).join(' · '))
            : null,
      ),
      if (canManage && !targetIsAdmin)
        SettingsTile(
          icon: Icons.add_moderator_outlined,
          title: 'Make admin',
          subtitle: 'Choose what $name may do',
          onTap: () async {
            final picked = await _pickPowers(context, {AdminPower.invite}, isNew: true);
            if (picked == null || !context.mounted) return;
            await _run(context, () => CircleService.instance.setAdmin(c.id, uid, picked), '$name is now an admin.');
          },
        ),
      if (canManage && targetIsAdmin && !targetIsOwner) ...[
        SettingsTile(
          icon: Icons.tune,
          title: 'Change admin powers',
          onTap: () async {
            final picked = await _pickPowers(context, powers, isNew: false);
            if (picked == null || !context.mounted) return;
            await _run(context, () => CircleService.instance.setAdmin(c.id, uid, picked), "$name's powers were saved.");
          },
        ),
        SettingsTile(
          icon: Icons.remove_moderator_outlined,
          iconColor: VigilColors.sos,
          title: 'Remove as admin',
          subtitle: '$name stays in the circle',
          onTap: () async {
            if (!await _confirm(context, 'Remove $name as admin?', '$name stays in ${c.name} as a member.', 'Remove admin')) {
              return;
            }
            if (!context.mounted) return;
            await _run(context, () => CircleService.instance.removeAdmin(c.id, uid), '$name is no longer an admin.');
          },
        ),
      ],
      if (canRemove)
        SettingsTile(
          icon: Icons.person_remove_outlined,
          iconColor: VigilColors.sos,
          title: 'Remove from ${c.name}',
          titleColor: VigilColors.sos,
          onTap: () async {
            if (!await _confirm(
              context,
              'Remove $name?',
              '$name will no longer be in ${c.name}, and their location and path are removed from it. '
                  'They can only come back with a new invite.',
              'Remove',
            )) {
              return;
            }
            if (!context.mounted) return;
            await _run(context, () => CircleService.instance.removeMember(c, uid), '$name was removed from ${c.name}.');
          },
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('In ${c.name}', style: display(18)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(color: VigilColors.ground, borderRadius: BorderRadius.circular(20)),
          child: Column(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 66, color: VigilColors.line),
                tiles[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
