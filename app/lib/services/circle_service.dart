import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'location_service.dart';

/// Someone in one of the user's circles.
class CircleMember {
  const CircleMember({required this.uid, required this.name});

  final String uid;
  final String name;
}

/// What an admin of a circle may do. The circle's creator may do everything.
enum AdminPower {
  /// Remove people from the circle.
  remove,

  /// Change the circle's name.
  rename,

  /// Make invite links and codes.
  invite,

  /// Make other people admin, change their powers, or take admin away.
  manageAdmins,
}

extension AdminPowerText on AdminPower {
  /// Field name in Firestore (circles/{id}.admins.{uid}.{key}).
  String get key => switch (this) {
        AdminPower.remove => 'remove',
        AdminPower.rename => 'rename',
        AdminPower.invite => 'invite',
        AdminPower.manageAdmins => 'makeAdmin',
      };

  String get label => switch (this) {
        AdminPower.remove => 'Remove people',
        AdminPower.rename => 'Change the name and photo',
        AdminPower.invite => 'Invite people',
        AdminPower.manageAdmins => 'Make or remove admins',
      };
}

/// A named group of people who see each other and get each other's alerts,
/// like a WhatsApp group.
class Circle {
  const Circle({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.memberIds,
    required this.admins,
    this.photo,
  });

  factory Circle.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc, {String? fallbackName}) {
    final d = doc.data() ?? const {};
    final admins = <String, Set<AdminPower>>{};
    final raw = (d['admins'] as Map?)?.cast<String, dynamic>() ?? const {};
    for (final e in raw.entries) {
      final p = (e.value as Map?)?.cast<String, dynamic>() ?? const {};
      admins[e.key] = {for (final power in AdminPower.values) if (p[power.key] == true) power};
    }
    final name = (d['name'] as String?)?.trim();
    return Circle(
      id: doc.id,
      name: name == null || name.isEmpty ? (fallbackName ?? 'Circle') : name,
      ownerId: d['ownerId'] as String? ?? doc.id,
      memberIds: List<String>.from(d['memberIds'] as List? ?? const []),
      admins: admins,
      photo: d['photo'] as String?,
    );
  }

  final String id;
  final String name;

  /// Who made the circle. They can do everything and cannot be removed.
  final String ownerId;
  final List<String> memberIds;

  /// Admins (besides the creator) and what each may do.
  final Map<String, Set<AdminPower>> admins;

  /// The circle's picture: a small JPEG as base64 text, or null.
  final String? photo;

  bool isOwner(String? uid) => uid != null && uid == ownerId;

  /// Whether [uid] is an admin (the creator always is).
  bool isAdmin(String? uid) => isOwner(uid) || (uid != null && memberIds.contains(uid) && admins.containsKey(uid));

  /// Whether [uid] may do [power] in this circle.
  bool can(String? uid, AdminPower power) =>
      isOwner(uid) || (uid != null && memberIds.contains(uid) && (admins[uid]?.contains(power) ?? false));

  /// Whether [actor] may remove [target]: not the creator, and only the
  /// creator or admin managers may remove another admin.
  bool canRemove(String? actor, String target) {
    if (actor == null || target == ownerId || target == actor) return false;
    if (isAdmin(target)) return can(actor, AdminPower.manageAdmins);
    return can(actor, AdminPower.remove);
  }

  int get size => memberIds.length;
}

/// What an invite code points to, shown before the user joins.
class InvitePreview {
  const InvitePreview({
    required this.code,
    required this.circleId,
    required this.ownerName,
    required this.circleName,
    required this.expired,
  });

  final String code;
  final String circleId;

  /// Who made the invite.
  final String ownerName;
  final String circleName;
  final bool expired;
}

/// A problem the user can understand and fix (shown on screen as-is).
class CircleException implements Exception {
  const CircleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Accounts, circles and invites, stored in Firebase.
///
/// Data layout in Firestore:
///   users/{uid}         { name }
///   circles/{circleId}  { name, ownerId, memberIds: [...], inviteCode, lastJoinCode,
///                         admins: { uid: { remove, rename, invite, makeAdmin } } }
///   invites/{code}      { circleId, circleName, ownerName, createdBy, expiresAt }
///
/// Everyone starts with one circle whose id is their own uid (older app
/// versions only had this one). More circles get random ids.
class CircleService {
  CircleService._();

  static final CircleService instance = CircleService._();

  static const inviteLifetime = Duration(hours: 48);

  // No 0/O or 1/I, so codes are easy to read out loud.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) throw const CircleException('Please sign in first.');
    return user.uid;
  }

  CollectionReference<Map<String, dynamic>> get _circles => _db.collection('circles');

  /// The user's saved name, or null if they have not set one yet.
  Future<String?> myName() async {
    if (currentUser == null) return null;
    final doc = await _db.collection('users').doc(_uid).get();
    return doc.data()?['name'] as String?;
  }

  /// Signs in (an anonymous account if not signed in yet), saves the name and
  /// makes sure the user's first circle exists.
  Future<void> signInWithName(String name) async {
    if (_auth.currentUser == null) {
      await _auth.signInAnonymously();
    }
    await _db.collection('users').doc(_uid).set({'name': name.trim()}, SetOptions(merge: true));
    await _ensureFirstCircle(name.trim());
  }

  /// Changes the name the circle sees.
  Future<void> updateName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || currentUser == null) return;
    await _db.collection('users').doc(_uid).set({'name': clean}, SetOptions(merge: true));
    await LocationService.instance.rename(clean);
  }

  Future<void> _ensureFirstCircle(String name) async {
    final ref = _circles.doc(_uid);
    final snap = await ref.get();
    if (snap.exists) return;
    await ref.set({
      'name': name.isEmpty ? 'My circle' : "$name's circle",
      'ownerId': _uid,
      'memberIds': [_uid],
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------- circles

  /// Every circle the user is in, newest name order. Circles without a name
  /// (from older versions) are called after their creator.
  Stream<List<Circle>> myCircles() {
    final uid = _uid;
    return _circles.where('memberIds', arrayContains: uid).snapshots().asyncMap((snap) async {
      final list = <Circle>[];
      for (final doc in snap.docs) {
        String? fallback;
        if ((doc.data()['name'] as String?)?.trim().isEmpty ?? true) {
          final owner = doc.data()['ownerId'] as String? ?? doc.id;
          fallback = owner == uid ? 'My circle' : "${await _nameOf(owner)}'s circle";
        }
        list.add(Circle.fromDoc(doc, fallbackName: fallback));
      }
      // The user's first circle first, then by name.
      list.sort((a, b) {
        if (a.id == uid) return -1;
        if (b.id == uid) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return list;
    });
  }

  /// One circle, live.
  Stream<Circle?> circle(String circleId) => _circles.doc(circleId).snapshots().asyncMap((doc) async {
        if (!doc.exists) return null;
        String? fallback;
        if ((doc.data()?['name'] as String?)?.trim().isEmpty ?? true) {
          final owner = doc.data()?['ownerId'] as String? ?? doc.id;
          fallback = owner == currentUser?.uid ? 'My circle' : "${await _nameOf(owner)}'s circle";
        }
        return Circle.fromDoc(doc, fallbackName: fallback);
      });

  final Map<String, String> _names = {};

  Future<String> _nameOf(String uid) async {
    final cached = _names[uid];
    if (cached != null) return cached;
    try {
      final doc = await _db.collection('users').doc(uid).get();
      final name = doc.data()?['name'] as String? ?? 'Someone';
      _names[uid] = name;
      return name;
    } catch (_) {
      return 'Someone';
    }
  }

  /// The people in [circle] (including the user), sorted by name.
  Future<List<CircleMember>> membersOf(Circle circle) async {
    final docs = await Future.wait(circle.memberIds.map((id) => _db.collection('users').doc(id).get()));
    final list = [for (final d in docs) CircleMember(uid: d.id, name: d.data()?['name'] as String? ?? 'Member')];
    for (final m in list) {
      _names[m.uid] = m.name;
    }
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Makes a new circle with the user as its creator.
  Future<String> createCircle(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const CircleException('Give the circle a name.');
    final ref = _circles.doc();
    await ref.set({
      'name': clean,
      'ownerId': _uid,
      'memberIds': [_uid],
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> renameCircle(String circleId, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const CircleException('Give the circle a name.');
    await _circles.doc(circleId).update({'name': clean});
  }

  /// Sets the circle's picture (a small JPEG, see [CirclePhoto]) or removes it.
  ///
  /// Kept as text inside the circle itself: Firebase file storage needs a
  /// paid plan, and a 320 px photo is only about 20 KB.
  Future<void> setPhoto(String circleId, List<int>? jpeg) async {
    await _circles.doc(circleId).update({
      'photo': jpeg == null ? FieldValue.delete() : base64Encode(jpeg),
    });
  }

  /// Makes [uid] an admin with [powers] (or changes their powers).
  Future<void> setAdmin(String circleId, String uid, Set<AdminPower> powers) async {
    await _circles.doc(circleId).update({
      'admins.$uid': {for (final p in AdminPower.values) p.key: powers.contains(p)},
    });
  }

  Future<void> removeAdmin(String circleId, String uid) async {
    await _circles.doc(circleId).update({'admins.$uid': FieldValue.delete()});
  }

  /// Removes [uid] from [circle]. Their location and saved path in it are
  /// deleted first, so nobody there sees them any more. Removing an admin
  /// also takes their admin powers away (needs the "manage admins" power).
  Future<void> removeMember(Circle circle, String uid) async {
    final ref = _circles.doc(circle.id);
    await _deleteTraces(ref, uid);
    await ref.update({
      'memberIds': FieldValue.arrayRemove([uid]),
      if (circle.admins.containsKey(uid)) 'admins.$uid': FieldValue.delete(),
    });
  }

  /// Leaves [circleId]. The creator cannot leave (they can delete it instead).
  Future<void> leaveCircle(String circleId) async {
    final me = _uid;
    final ref = _circles.doc(circleId);
    await _deleteTraces(ref, me);
    await ref.update({
      'memberIds': FieldValue.arrayRemove([me]),
    });
  }

  /// Creator only: deletes the circle for everyone.
  Future<void> deleteCircle(String circleId) async {
    final ref = _circles.doc(circleId);
    await _deleteTraces(ref, _uid);
    await ref.delete();
  }

  Future<void> _deleteTraces(DocumentReference<Map<String, dynamic>> circle, String person) async {
    try {
      await circle.collection('locations').doc(person).delete();
    } catch (e) {
      debugPrint('Deleting location of $person failed: $e');
    }
    try {
      final trails = await circle.collection('trails').where('uid', isEqualTo: person).get();
      for (final d in trails.docs) {
        await d.reference.delete();
      }
    } catch (e) {
      debugPrint('Deleting path of $person failed: $e');
    }
  }

  // ---------------------------------------------------------------- invites

  String _newCode() {
    final random = Random.secure();
    return List.generate(6, (_) => _alphabet[random.nextInt(_alphabet.length)]).join();
  }

  /// The circle's current invite code, made new if there is none or it expired.
  Future<String> currentInviteCode(String circleId) async {
    if (circleId == currentUser?.uid) await _ensureFirstCircle(await myName() ?? '');
    final circle = await _circles.doc(circleId).get();
    final existing = circle.data()?['inviteCode'] as String?;
    if (existing != null) {
      final invite = await _db.collection('invites').doc(existing).get();
      final expiresAt = (invite.data()?['expiresAt'] as Timestamp?)?.toDate();
      if (invite.exists && expiresAt != null && expiresAt.isAfter(DateTime.now())) {
        return existing;
      }
    }
    return _createInvite(circle, oldCode: existing);
  }

  /// Makes a fresh code; the old one stops working immediately.
  Future<String> resetInviteCode(String circleId) async {
    final circle = await _circles.doc(circleId).get();
    return _createInvite(circle, oldCode: circle.data()?['inviteCode'] as String?);
  }

  Future<String> _createInvite(DocumentSnapshot<Map<String, dynamic>> circle, {String? oldCode}) async {
    final code = _newCode();
    final me = await myName() ?? 'Someone';
    final circleName = (circle.data()?['name'] as String?)?.trim();
    final batch = _db.batch();
    if (oldCode != null) {
      batch.delete(_db.collection('invites').doc(oldCode));
    }
    batch.set(_db.collection('invites').doc(code), {
      'circleId': circle.id,
      'circleName': circleName == null || circleName.isEmpty ? "$me's circle" : circleName,
      'ownerName': me,
      'createdBy': _uid,
      'expiresAt': Timestamp.fromDate(DateTime.now().add(inviteLifetime)),
    });
    batch.update(circle.reference, {'inviteCode': code});
    await batch.commit();
    return code;
  }

  /// Finds a 6-character code inside a pasted link or message.
  static String? extractCode(String text) {
    final upper = text.toUpperCase();
    final fromLink = RegExp(r'JOIN/([A-Z0-9]{6})').firstMatch(upper);
    if (fromLink != null) return fromLink.group(1);
    final standalone = RegExp(r'\b([A-Z0-9]{6})\b').allMatches(upper).toList();
    return standalone.isEmpty ? null : standalone.last.group(1);
  }

  /// Looks up a code without joining yet.
  Future<InvitePreview> previewInvite(String code) async {
    final doc = await _db.collection('invites').doc(code).get();
    final data = doc.data();
    if (data == null) {
      throw const CircleException('This invite was not found. Check the code, or ask for a new link.');
    }
    final expiresAt = (data['expiresAt'] as Timestamp).toDate();
    final owner = data['ownerName'] as String? ?? 'Someone';
    return InvitePreview(
      code: code,
      circleId: data['circleId'] as String,
      ownerName: owner,
      circleName: data['circleName'] as String? ?? "$owner's circle",
      expired: expiresAt.isBefore(DateTime.now()),
    );
  }

  /// Joins the circle an invite belongs to.
  Future<void> join(InvitePreview invite) async {
    if (invite.expired) {
      throw const CircleException('This invite has expired. Ask for a new link.');
    }
    try {
      final circle = await _circles.doc(invite.circleId).get();
      final members = List<String>.from(circle.data()?['memberIds'] as List? ?? const []);
      if (members.contains(_uid)) {
        throw CircleException('You are already in ${invite.circleName}.');
      }
    } on CircleException {
      rethrow;
    } catch (_) {
      // Not allowed to read it yet: the user is not a member, which is expected.
    }
    await _circles.doc(invite.circleId).update({
      'memberIds': FieldValue.arrayUnion([_uid]),
      'lastJoinCode': invite.code,
    });
  }

  /// Everyone the user shares any circle with (not including the user).
  /// Updates live when someone joins.
  Stream<List<CircleMember>> members() {
    final uid = _uid;
    return _circles.where('memberIds', arrayContains: uid).snapshots().asyncMap((snapshot) async {
      final ids = <String>{};
      for (final circle in snapshot.docs) {
        ids.addAll(List<String>.from(circle.data()['memberIds'] as List));
      }
      ids.remove(uid);
      final docs = await Future.wait(ids.map((id) => _db.collection('users').doc(id).get()));
      final list = [
        for (final d in docs) CircleMember(uid: d.id, name: d.data()?['name'] as String? ?? 'Member'),
      ];
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }
}
