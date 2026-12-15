import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:vibration/vibration.dart';

import '../services/data_recorder.dart';
import '../theme.dart';
import '../util/time_ago.dart';

/// Records movement data with the phone where people really carry it, so the
/// fall model can be fine-tuned for phones (it was trained on a waist sensor).
class RecorderScreen extends StatefulWidget {
  const RecorderScreen({super.key});

  @override
  State<RecorderScreen> createState() => _RecorderScreenState();
}

enum _Phase { idle, countdown, recording }

class _RecorderScreenState extends State<RecorderScreen> {
  final _recorder = DataRecorder.instance;

  Activity _activity = DataRecorder.activities.first;
  String _placement = 'pocket';
  int _seconds = 60;

  _Phase _phase = _Phase.idle;
  int _countdown = 0;
  Timer? _timer;
  List<Recording> _files = [];

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onRecorder);
    _loadFiles();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.removeListener(_onRecorder);
    // Leaving the screen always ends a recording.
    if (_recorder.recording) unawaited(_recorder.stop());
    super.dispose();
  }

  void _onRecorder() {
    if (!mounted) return;
    setState(() {});
    if (_phase == _Phase.recording && _recorder.elapsed.inSeconds >= _seconds) {
      unawaited(_stop());
    }
  }

  Future<void> _loadFiles() async {
    final files = await _recorder.list();
    if (mounted) setState(() => _files = files);
  }

  Future<void> _buzz(int ms) async {
    try {
      await Vibration.vibrate(duration: ms);
    } catch (_) {}
  }

  /// Five seconds to put the phone in place, then recording starts.
  void _startCountdown() {
    setState(() {
      _phase = _Phase.countdown;
      _countdown = 5;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) return;
      if (_countdown <= 1) {
        t.cancel();
        await _buzz(500);
        await _recorder.start(_activity, _placement);
        if (mounted) setState(() => _phase = _Phase.recording);
        return;
      }
      setState(() => _countdown--);
    });
  }

  Future<void> _stop() async {
    _timer?.cancel();
    if (_phase == _Phase.countdown) {
      setState(() => _phase = _Phase.idle);
      return;
    }
    if (_phase != _Phase.recording) return;
    setState(() => _phase = _Phase.idle);
    await _recorder.stop();
    unawaited(_buzz(250));
    await Future<void>.delayed(const Duration(milliseconds: 350));
    unawaited(_buzz(250));
    await _loadFiles();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Recording saved.')));
    }
  }

  Future<void> _share(List<Recording> files) async {
    if (files.isEmpty) return;
    await SharePlus.instance.share(ShareParams(
      files: [for (final f in files) XFile(f.file.path, mimeType: 'text/csv')],
      text: 'Vigil movement recordings (${files.length} files)',
    ));
  }

  Future<void> _delete(Recording r) async {
    await _recorder.delete(r);
    await _loadFiles();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _phase == _Phase.idle,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: VigilColors.ground,
          title: const Text('Record movement data'),
        ),
        body: _phase == _Phase.idle ? _setup() : _running(),
      ),
    );
  }

  /// How many recordings exist for each "activity/place" pair.
  Map<String, int> get _done {
    final counts = <String, int>{};
    for (final f in _files) {
      final pair = f.pair;
      if (pair == null || f.approxSeconds < 5) continue; // ignore cancelled bits
      final key = '${pair.$1}/${pair.$2}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts;
  }

  static String _placeText(String p) => switch (p) {
        'pocket' => 'in a pocket',
        'hand' => 'in your hand',
        'bag' => 'in a bag',
        _ => 'on a table',
      };

  static String _placeLabel(String p) => switch (p) {
        'pocket' => 'Pocket',
        'hand' => 'Hand',
        'bag' => 'Bag',
        _ => 'Table',
      };

  void _pickActivity(Activity a) {
    setState(() {
      _activity = a;
      // Keep the phone place if it fits this activity; else take the first one not recorded yet.
      if (!a.placements.contains(_placement)) {
        final done = _done;
        _placement = a.placements.firstWhere((p) => (done['${a.id}/$p'] ?? 0) == 0, orElse: () => a.placements.first);
      }
      if (a.id == 'everyday' && _seconds < 300) _seconds = 300;
    });
  }

  /// "7 of 25 recorded" with a bar, so the user sees what is left.
  Widget _progress() {
    final done = _done;
    final total = DataRecorder.totalPairs;
    final finished = done.keys.where((k) {
      final parts = k.split('/');
      return DataRecorder.activities.any((a) => a.id == parts[0] && a.placements.contains(parts[1]));
    }).length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.checklist, color: VigilColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text('$finished of $total recorded',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              if (finished == total)
                const Text('All done', style: TextStyle(color: VigilColors.safeText, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : finished / total,
              minHeight: 8,
              backgroundColor: VigilColors.ground,
              color: const Color(0xFF2FB36F),
            ),
          ),
          const SizedBox(height: 6),
          const Text('Green means already recorded. You can record it again; more is better.',
              style: TextStyle(fontSize: 12.5, color: VigilColors.muted)),
        ],
      ),
    );
  }

  /// Activity chip: green with a tick when every phone place is recorded,
  /// light green with "1/3" when some are.
  Widget _activityChip(Activity a) {
    final done = _done;
    final recorded = a.placements.where((p) => (done['${a.id}/$p'] ?? 0) > 0).length;
    final all = recorded == a.placements.length;
    final some = recorded > 0 && !all;
    final selected = _activity.id == a.id;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => _pickActivity(a),
      showCheckmark: false,
      avatar: all
          ? const Icon(Icons.check_circle, size: 18, color: Color(0xFF1F7A5C))
          : (a.isFall ? const Icon(Icons.warning_amber_rounded, size: 18, color: VigilColors.sos) : null),
      label: Text(some ? '${a.title}  $recorded/${a.placements.length}' : a.title),
      backgroundColor: all ? const Color(0xFFD7F0E2) : (some ? const Color(0xFFEAF6EF) : Colors.white),
      selectedColor: all ? const Color(0xFFB9E5CC) : VigilColors.mint,
      side: BorderSide(color: selected ? VigilColors.green : (all ? const Color(0xFF8ED3B4) : VigilColors.line), width: selected ? 2 : 1),
      labelStyle: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: VigilColors.ink),
    );
  }

  /// Phone place chip: green with how many times it was recorded.
  Widget _placeChip(String p) {
    final count = _done['${_activity.id}/$p'] ?? 0;
    final selected = _placement == p;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => setState(() => _placement = p),
      showCheckmark: false,
      avatar: count > 0 ? const Icon(Icons.check_circle, size: 18, color: Color(0xFF1F7A5C)) : null,
      label: Text(count > 1 ? '${_placeLabel(p)} ×$count' : _placeLabel(p)),
      backgroundColor: count > 0 ? const Color(0xFFD7F0E2) : Colors.white,
      selectedColor: count > 0 ? const Color(0xFFB9E5CC) : VigilColors.mint,
      side: BorderSide(color: selected ? VigilColors.green : VigilColors.line, width: selected ? 2 : 1),
      labelStyle: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: VigilColors.ink),
    );
  }

  Widget _setup() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        const Text(
          'These recordings teach the fall model how a phone in a pocket, hand or bag moves. '
          'They stay on this phone until you share them. Fall detection is paused while recording.',
          style: TextStyle(fontSize: 14, height: 1.5, color: VigilColors.muted),
        ),
        const SizedBox(height: 18),
        _progress(),
        const SizedBox(height: 18),
        const _Label('What will you do?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in DataRecorder.activities) _activityChip(a),
          ],
        ),
        const SizedBox(height: 8),
        Text(_activity.hint, style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
        if (_activity.isFall)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF1EA), borderRadius: BorderRadius.circular(14)),
            child: const Text(
              'Only fall onto a thick mattress or crash mat, from kneeling or sitting first. '
              'Never fall onto a hard floor. Stop if anything hurts.',
              style: TextStyle(fontSize: 13, height: 1.45, color: VigilColors.sosDark),
            ),
          ),
        const SizedBox(height: 18),
        const _Label('Where is the phone?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final p in _activity.placements) _placeChip(p)],
        ),
        if (_activity.placements.length == 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('For this activity the phone is always ${_placeText(_activity.placements.first)}.',
                style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
          ),
        const SizedBox(height: 18),
        const _Label('How long?'),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 30, label: Text('30 s')),
            ButtonSegment(value: 60, label: Text('1 min')),
            ButtonSegment(value: 120, label: Text('2 min')),
            ButtonSegment(value: 300, label: Text('5 min')),
            ButtonSegment(value: 600, label: Text('10 min')),
          ],
          selected: {_seconds},
          onSelectionChanged: (s) => setState(() => _seconds = s.first),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: VigilColors.green,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            onPressed: _startCountdown,
            icon: const Icon(Icons.fiber_manual_record),
            label: const Text('Start recording'),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: _Label('Saved recordings (${_files.length})')),
            if (_files.isNotEmpty)
              TextButton.icon(
                onPressed: () => _share(_files),
                icon: const Icon(Icons.ios_share, size: 18),
                label: const Text('Share all'),
              ),
          ],
        ),
        if (_files.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Nothing recorded yet.', style: TextStyle(color: VigilColors.muted)),
          ),
        for (final f in _files)
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: VigilColors.line),
            ),
            child: ListTile(
              title: Text(f.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              subtitle: Text('about ${f.approxSeconds} s · ${timeAgo(f.modified)}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share), onPressed: () => _share([f])),
                  IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(f)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _running() {
    final counting = _phase == _Phase.countdown;
    final left = (_seconds - _recorder.elapsed.inSeconds).clamp(0, _seconds);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Spacer(),
            Text(_activity.title, style: display(26)),
            const SizedBox(height: 6),
            Text(_placement == 'table' ? 'Phone on a table' : 'Phone in $_placement',
                style: const TextStyle(color: VigilColors.muted)),
            const SizedBox(height: 32),
            Container(
              width: 200,
              height: 200,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: counting ? VigilColors.safeBg : const Color(0xFFFFF1EA),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(counting ? '$_countdown' : '$left', style: display(64)),
                  Text(counting ? 'get ready' : 'seconds left',
                      style: const TextStyle(fontSize: 14, color: VigilColors.muted)),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              counting
                  ? (_placement == 'hand' || _placement == 'table'
                      ? 'Get ready. It buzzes once when recording starts.'
                      : 'Put the phone in your $_placement now. It buzzes once when recording starts.')
                  : 'Recording… ${_recorder.samples} samples. It buzzes twice when it is done.\n'
                      'You can switch to other apps (WhatsApp, YouTube…); recording goes on. Come back here to stop.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: _stop,
                icon: Icon(counting ? Icons.close : Icons.stop),
                label: Text(counting ? 'Cancel' : 'Stop and save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
    );
  }
}
