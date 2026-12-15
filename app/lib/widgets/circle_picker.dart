import 'dart:async';

import 'package:flutter/material.dart';

import '../services/circle_service.dart';
import '../state/app_settings.dart';
import '../theme.dart';
import 'circle_ui.dart';

/// What the user chose in the circle picker.
class CircleChoice {
  const CircleChoice(this.circles);

  /// Chosen circle ids; empty means all circles.
  final Set<String> circles;
}

/// SOS: asks which circles to alert. Sends by itself after 10 seconds, so
/// someone in trouble never gets stuck on this question. Returns null if
/// the user cancelled the SOS.
///
/// With only one circle there is nothing to choose: it returns at once.
Future<CircleChoice?> askSosCircles(BuildContext context) async {
  final circles = await _circles();
  if (circles.length <= 1 || !context.mounted) return const CircleChoice({});
  return showModalBottomSheet<CircleChoice>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.white,
    builder: (context) => _CirclePickerSheet(circles: circles, forSos: true),
  );
}

/// Settings: which circles get fall and SOS alerts. Saves the choice.
Future<void> chooseAlertCircles(BuildContext context) async {
  final circles = await _circles();
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<CircleChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => _CirclePickerSheet(circles: circles, forSos: false),
  );
  if (choice != null) appSettings.alertCircles = choice.circles;
}

Future<List<Circle>> _circles() async {
  try {
    return await CircleService.instance.myCircles().first.timeout(const Duration(seconds: 6));
  } catch (_) {
    return const [];
  }
}

/// "All circles" or the names of the chosen ones, for Settings.
String alertCirclesSummary(List<Circle> circles) {
  final chosen = appSettings.alertCircles;
  final names = [for (final c in circles) if (chosen.contains(c.id)) c.name];
  if (chosen.isEmpty || names.isEmpty) return 'All my circles';
  return names.join(', ');
}

class _CirclePickerSheet extends StatefulWidget {
  const _CirclePickerSheet({required this.circles, required this.forSos});

  final List<Circle> circles;
  final bool forSos;

  @override
  State<_CirclePickerSheet> createState() => _CirclePickerSheetState();
}

class _CirclePickerSheetState extends State<_CirclePickerSheet> {
  static const _autoSend = 10;

  late Set<String> _chosen;
  Timer? _timer;
  int _left = _autoSend;

  @override
  void initState() {
    super.initState();
    final saved = appSettings.alertCircles.where((id) => widget.circles.any((c) => c.id == id)).toSet();
    _chosen = saved.isEmpty ? {for (final c in widget.circles) c.id} : saved;
    if (widget.forSos) {
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (_left <= 1) {
          t.cancel();
          _done();
        } else {
          setState(() => _left--);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _all => _chosen.length == widget.circles.length;

  void _done() {
    _timer?.cancel();
    // Nothing ticked: alert everyone rather than no one.
    final ids = _chosen.isEmpty || _all ? <String>{} : _chosen;
    Navigator.of(context).pop(CircleChoice(ids));
  }

  void _toggle(String id, bool on) {
    _timer?.cancel(); // the user is choosing: stop the automatic send
    setState(() {
      _left = _autoSend;
      on ? _chosen.add(id) : _chosen.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sos = widget.forSos;
    final count = _chosen.isEmpty ? widget.circles.length : _chosen.length;
    final buttonText = sos
        ? (_timer?.isActive ?? false)
            ? 'Send SOS now · sending in $_left s'
            : 'Send SOS to $count ${count == 1 ? 'circle' : 'circles'}'
        : 'Save';

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, sos ? 20 : 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sos ? 'Who should get your SOS?' : 'Who gets my alerts', style: display(22)),
              const SizedBox(height: 4),
              Text(
                sos
                    ? 'Untick a circle to leave it out. If you do nothing, it is sent in $_left seconds.'
                    : 'Fall alerts and SOS go to these circles. Untick a circle to leave it out.',
                style: const TextStyle(fontSize: 14, height: 1.4, color: VigilColors.muted),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _all,
                title: const Text('All my circles', style: TextStyle(fontWeight: FontWeight.w800)),
                onChanged: (v) {
                  _timer?.cancel();
                  setState(() => _chosen = v == true ? {for (final c in widget.circles) c.id} : <String>{});
                },
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in widget.circles)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _chosen.contains(c.id),
                        secondary: CircleIcon(circle: c, size: 40),
                        title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${c.size} ${c.size == 1 ? 'person' : 'people'}'),
                        onChanged: (v) => _toggle(c.id, v == true),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 58,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: sos ? VigilColors.sos : VigilColors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  onPressed: _done,
                  child: Text(buttonText),
                ),
              ),
              if (sos)
                TextButton(
                  onPressed: () {
                    _timer?.cancel();
                    Navigator.of(context).pop();
                  },
                  child: const Text('Cancel SOS'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
