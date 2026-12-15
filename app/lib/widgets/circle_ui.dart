import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_navigator.dart';
import '../screens/home_tab.dart' show avatarColorsFor;
import '../services/circle_service.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../util/time_ago.dart';
import 'avatar.dart';
import 'member_sheet.dart';

/// Colour pairs for circle icons; each circle always gets the same one.
const _circleColors = [
  (Color(0xFFDCEEE5), Color(0xFF17473A)),
  (Color(0xFFFFE8D9), Color(0xFF8A3A0A)),
  (Color(0xFFE4EEF7), Color(0xFF173E5E)),
  (Color(0xFFF2E0E8), Color(0xFF6B2340)),
  (Color(0xFFE6E0F5), Color(0xFF3B2A6B)),
];

(Color, Color) circleColorsFor(String id) => _circleColors[id.hashCode.abs() % _circleColors.length];

/// Up to two letters from a circle name: "Family" -> "F", "Office Team" -> "OT".
String circleInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty && w != "'s").toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) return words.first[0].toUpperCase();
  return (words[0][0] + words[1][0]).toUpperCase();
}

/// Rounded square with the circle's initials.
class CircleIcon extends StatelessWidget {
  const CircleIcon({super.key, required this.circle, this.size = 52});

  final Circle circle;
  final double size;

  // Decoded pictures, so the same photo is not decoded on every rebuild.
  static final Map<String, Uint8List> _decoded = {};

  static Uint8List? _bytes(String? photo) {
    if (photo == null || photo.isEmpty) return null;
    final key = '${photo.length}:${photo.hashCode}';
    return _decoded[key] ??= () {
      try {
        if (_decoded.length > 40) _decoded.clear();
        return base64Decode(photo);
      } catch (_) {
        return Uint8List(0);
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = circleColorsFor(circle.id);
    final bytes = _bytes(circle.photo);
    final radius = BorderRadius.circular(size * 0.32);
    if (bytes != null && bytes.isNotEmpty) {
      return Semantics(
        image: true,
        label: '${circle.name} picture',
        child: ClipRRect(
          borderRadius: radius,
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          ),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, borderRadius: radius),
      child: Text(circleInitials(circle.name), style: display(size * 0.36, color: fg)),
    );
  }
}

/// One line about where someone is: "Updated 2 min ago", "Moving · 12 km/h"...
String memberStatus(MemberLocation? loc) {
  if (loc == null) return 'Has not shared a location yet';
  if (loc.hiddenFromMe) return 'Not sharing location with you';
  if (!loc.sharing) return 'Location paused · ${timeAgo(loc.updatedAt)}';
  if (loc.moving) return 'Moving · ${loc.speedKmh!.round()} km/h · ${timeAgo(loc.updatedAt)}';
  return 'Updated ${timeAgo(loc.updatedAt)}';
}

/// Opens the sheet about one person. With [circle], it also shows what the
/// user may do to them in that circle (remove, make admin).
void openMemberSheet(BuildContext context, CircleMember m, MemberLocation? found, {Circle? circle}) {
  final loc = (found == null || found.hiddenFromMe)
      ? MemberLocation(uid: m.uid, name: m.name, sharing: false, hiddenFromMe: found?.hiddenFromMe ?? false)
      : found;
  showMemberSheet(
    context,
    loc,
    colors: avatarColorsFor(m.uid),
    circle: circle,
    onShowOnMap: loc.hasPosition
        ? () {
            Navigator.of(context).popUntil((r) => r.isFirst);
            mapFocusUid.value = m.uid;
            shellTab.value = 1; // Map
          }
        : null,
  );
}

/// A person in a list: avatar with a coloured dot (green = sharing,
/// blue = moving, orange = not updated recently, grey = paused or hidden),
/// name, a small role tag, last update and battery.
class MemberRow extends StatelessWidget {
  const MemberRow({super.key, required this.member, this.location, this.tag, this.onTap, this.isYou = false});

  final CircleMember member;
  final MemberLocation? location;

  /// "Creator" or "Admin".
  final String? tag;
  final VoidCallback? onTap;
  final bool isYou;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final loc = location;
    final (bg, fg) = avatarColorsFor(m.uid);
    final fresh = loc?.updatedAt != null && DateTime.now().difference(loc!.updatedAt!) < const Duration(minutes: 15);
    final Color dot;
    final String state;
    if (isYou) {
      dot = const Color(0xFF2FB36F);
      state = 'you';
    } else if (loc == null || !loc.sharing) {
      dot = const Color(0xFFB4BCB7);
      state = loc == null ? 'not shared yet' : (loc.hiddenFromMe ? 'not sharing with you' : 'paused');
    } else if (loc.moving) {
      dot = const Color(0xFF2F7DE1);
      state = 'moving';
    } else {
      dot = fresh ? const Color(0xFF2FB36F) : const Color(0xFFE0A030);
      state = fresh ? 'sharing' : 'not updated recently';
    }
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Semantics(
        label: '${m.name}${tag == null ? '' : ', $tag'}, $state',
        button: onTap != null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Avatar(letter: m.name.isEmpty ? '?' : m.name[0].toUpperCase(), background: bg, foreground: fg, size: 48),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 15,
                        height: 15,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(isYou ? '${m.name} (you)' : m.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          ),
                          if (tag != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: VigilColors.safeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(tag!,
                                  style: const TextStyle(
                                      fontSize: 11, fontWeight: FontWeight.w800, color: VigilColors.safeText)),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(isYou ? 'This phone' : memberStatus(loc),
                          style: const TextStyle(fontSize: 13, color: VigilColors.muted)),
                    ],
                  ),
                ),
                if (!isYou && loc != null) ...[BatteryChip(member: loc), const SizedBox(width: 4)],
                if (onTap != null) const Icon(Icons.chevron_right, color: Color(0xFFA4ADA8)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// Lets an admin take or choose a picture for the circle, or remove it.
/// The photo is made small (320 px, JPEG) before it is saved.
Future<void> editCirclePhoto(BuildContext context, Circle circle) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Circle picture', style: display(20)),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined, color: VigilColors.green),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(context, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: VigilColors.green),
            title: const Text('Choose from photos'),
            onTap: () => Navigator.pop(context, 'gallery'),
          ),
          if (circle.photo != null)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: VigilColors.sos),
              title: const Text('Remove picture', style: TextStyle(color: VigilColors.sos)),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null) return;
  try {
    if (choice == 'remove') {
      await CircleService.instance.setPhoto(circle.id, null);
      messenger.showSnackBar(const SnackBar(content: Text('Picture removed.')));
      return;
    }
    final file = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 320,
      maxHeight: 320,
      imageQuality: 72,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (file == null) return; // closed without choosing
    final bytes = await file.readAsBytes();
    if (bytes.length > 150000) {
      messenger.showSnackBar(const SnackBar(content: Text('That picture is too big. Try another one.')));
      return;
    }
    await CircleService.instance.setPhoto(circle.id, bytes);
    messenger.showSnackBar(const SnackBar(content: Text('Picture saved.')));
  } catch (e) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not change the picture. Allow photo access, or check your internet.')));
  }
}
