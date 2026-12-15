import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/alert_service.dart';
import '../state/app_settings.dart';
import '../theme.dart';
import '../util/time_ago.dart';
import 'alert_opener.dart';

/// History of falls and SOS alerts in the user's circles, newest first.
/// Open alerts from other people can be tapped to see their screen again.
class ActivityTab extends StatefulWidget {
  const ActivityTab({super.key});

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<ActivityTab> {
  StreamSubscription<List<CircleAlert>>? _sub;
  List<CircleAlert>? _alerts;
  Timer? _clock;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _subscribe();
    // Keeps "5 min ago" up to date.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _subscribe() {
    _sub?.cancel();
    _sub = AlertService.instance.history().listen((list) {
      if (mounted) setState(() => _alerts = list);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _alerts = null);
    _subscribe();
  }

  Future<void> _clearAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Activity?'),
        content: const Text('All falls and SOS alerts so far are removed from this phone. '
            'Other people in your circles still see them, and alerts that are still open stay on Home.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VigilColors.sos),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (yes == true) appSettings.clearHistory(AppSettings.allHistory);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: appSettings, builder: (context, _) => _content());
  }

  Widget _content() {
    final alerts = _alerts?.where((a) => !appSettings.isCleared(AppSettings.allHistory, a.createdAt)).toList();
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            Row(
              children: [
                Expanded(child: Text('Activity', style: display(30))),
                if (alerts != null && alerts.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: VigilColors.sos),
                    onPressed: _clearAll,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text('Falls and SOS alerts in your circles',
                style: TextStyle(fontSize: 14, color: VigilColors.muted)),
            const SizedBox(height: 18),
            if (alerts == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (alerts.isEmpty)
              _empty()
            else
              for (final a in alerts) _AlertTile(alert: a, mine: a.uid == _uid),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: VigilColors.line),
      ),
      child: const Column(
        children: [
          Icon(Icons.history, size: 40, color: VigilColors.green),
          SizedBox(height: 12),
          Text('Nothing yet', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          SizedBox(height: 6),
          Text(
            'When you or someone in your circle has a fall or sends an SOS, it shows up here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.5, color: VigilColors.muted),
          ),
        ],
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.alert, required this.mine});

  final CircleAlert alert;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final isFall = a.type == AlertType.fall;
    final who = mine ? 'You' : a.name;
    final title = isFall ? (mine ? 'You may have fallen' : '$who may have fallen') : '$who sent an SOS';

    final String status;
    final coming = a.helperNames;
    if (a.active) {
      status = coming.isEmpty ? 'Open · nobody has answered yet' : 'Open · on the way: ${coming.join(', ')}';
    } else if (a.resolvedByHelper) {
      status = 'Marked safe by ${a.resolvedBy ?? 'someone'}'
          '${coming.length > 1 ? ' · came: ${coming.join(', ')}' : ''}';
    } else {
      status = coming.isEmpty ? 'Resolved · marked safe' : 'Resolved · helped by ${coming.join(', ')}';
    }

    final canOpen = a.active && !mine;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: a.active ? const Color(0xFFFFF1EA) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: canOpen ? () => openAlertScreen(a) : null,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: a.active ? const Color(0xFFF3B49A) : VigilColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: a.active ? VigilColors.sos : VigilColors.safeBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isFall ? Icons.monitor_heart_outlined : Icons.sos,
                    color: a.active ? Colors.white : VigilColors.green,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(status, style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(a.createdAt == null ? 'just now' : timeAgo(a.createdAt), style: const TextStyle(fontSize: 12, color: VigilColors.muted)),
                    if (canOpen) ...[
                      const SizedBox(height: 4),
                      const Text('Open',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VigilColors.sos)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
