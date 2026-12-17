import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/user_profile.dart';
import 'fumble_code_repository.dart';

/// Another account already saved this phone number.
class PhoneAlreadyUsedException implements Exception {
  const PhoneAlreadyUsedException();
}

/// Private `users` profile documents (create / update / delete / tokens).
class UserRepository {
  UserRepository({
    FirebaseFirestore? firestore,
    FumbleCodeRepository? fumbleCodes,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        _codes = fumbleCodes ??
            FumbleCodeRepository(firestore: firestore ?? FirebaseFirestore.instance);

  final FirebaseFirestore _db;
  final FumbleCodeRepository _codes;
  static const _uuid = Uuid();

  DocumentReference<Map<String, dynamic>> _userRef(String uid) =>
      _db.collection('users').doc(uid);

  static String normalizePhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    return '+$digits';
  }

  /// Reserves [phone] for [uid], or releases it when [phone] is empty.
  Future<String> claimPhone({
    required String uid,
    required String phone,
  }) async {
    final normalized = normalizePhone(phone);
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('claimProfilePhone')
          .call<Map<String, dynamic>>({'phone': normalized});
      final saved = result.data['phone'];
      if (saved is String) return saved;
      return normalized;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'already-exists') {
        throw const PhoneAlreadyUsedException();
      }
      rethrow;
    }
  }

  Future<UserProfile?> loadUserProfile(String uid) async {
    final snap = await _userRef(uid).get();
    if (!snap.exists || snap.data() == null) return null;
    return UserProfile.fromMap(uid, snap.data()!);
  }

  Stream<UserProfile?> watchUserProfile(String uid) {
    return _userRef(uid).snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) return null;
      return UserProfile.fromMap(uid, snap.data()!);
    });
  }

  Future<UserProfile> createUserProfile({
    required String uid,
    required String name,
    required String email,
  }) async {
    final fumbleCode = _uuid
        .v4()
        .replaceAll('-', '')
        .substring(0, 12)
        .toUpperCase();
    final profile = UserProfile(
      uid: uid,
      name: name.trim(),
      email: email.trim().toLowerCase(),
      fumbleCode: fumbleCode,
      gender: UserProfile.genderMale,
    );

    await _userRef(uid).set(profile.toCreateMap());
    await _codes.createPublicProfile(profile);
    return profile;
  }

  Future<void> updateUserProfile({
    required String uid,
    String? name,
    String? photoUrl,
    String? bio,
    String? aboutMe,
    String? location,
    String? phone,
    String? whatsApp,
    bool? sharePhone,
    bool? shareEmail,
    bool? shareWhatsApp,
    String? gender,
    // aiCoins / voiceCloneId are Functions/Admin-only — never accept from
    // client callers except sample URL + ready flag after a successful clone.
    bool? voiceCloneReady,
    String? voiceSampleUrl,
    String? voicePreviewUrl,
  }) async {
    final userSnap = await _userRef(uid).get();
    if (!userSnap.exists || userSnap.data() == null) return;
    final current = UserProfile.fromMap(uid, userSnap.data()!);

    final data = <String, dynamic>{
      'lastActiveAt': FieldValue.serverTimestamp(),
    };
    if (name != null) data['name'] = name.trim();
    if (photoUrl != null) {
      data['photoUrl'] = photoUrl.isEmpty ? null : photoUrl;
    }
    if (bio != null) data['bio'] = bio.trim();
    if (aboutMe != null) data['aboutMe'] = aboutMe.trim();
    if (location != null) data['location'] = location.trim();
    if (phone != null) {
      final normalized = normalizePhone(phone);
      final currentPhone = normalizePhone(current.phone ?? '');
      if (normalized != currentPhone) {
        await claimPhone(uid: uid, phone: normalized);
        data['phone'] = normalized;
      }
    }
    if (whatsApp != null) data['whatsApp'] = whatsApp.trim();
    if (sharePhone != null) data['sharePhone'] = sharePhone;
    if (shareEmail != null) data['shareEmail'] = shareEmail;
    if (shareWhatsApp != null) data['shareWhatsApp'] = shareWhatsApp;
    if (gender != null) data['gender'] = gender;
    if (voiceCloneReady != null) data['voiceCloneReady'] = voiceCloneReady;
    if (voiceSampleUrl != null) {
      data['voiceSampleUrl'] =
          voiceSampleUrl.isEmpty ? null : voiceSampleUrl.trim();
    }
    if (voicePreviewUrl != null) {
      data['voicePreviewUrl'] =
          voicePreviewUrl.isEmpty ? null : voicePreviewUrl.trim();
    }

    final nextName = name?.trim() ?? current.name;
    final nextPhoto = photoUrl != null
        ? (photoUrl.isEmpty ? null : photoUrl)
        : current.photoUrl;
    final nextBio = bio?.trim() ?? current.bio;
    final nextAboutMe = aboutMe?.trim() ?? current.aboutMe;
    final nextLocation = location?.trim() ?? current.location;
    final nextPhone = data['phone'] as String? ?? current.phone;
    final nextWhatsApp = whatsApp?.trim() ?? current.whatsApp;
    final nextSharePhone = sharePhone ?? current.sharePhone;
    final nextShareEmail = shareEmail ?? current.shareEmail;
    final nextShareWhatsApp = shareWhatsApp ?? current.shareWhatsApp;
    final publicEmail = nextShareEmail ? current.email.trim() : '';
    final publicPhone =
        nextSharePhone && nextPhone != null && nextPhone.trim().isNotEmpty
            ? nextPhone.trim()
            : null;
    final publicWhatsApp = nextShareWhatsApp &&
            nextWhatsApp != null &&
            nextWhatsApp.trim().isNotEmpty
        ? nextWhatsApp.trim()
        : null;

    // Save the owner profile first so a peer fan-out failure cannot
    // roll back the photo / profile update.
    await _userRef(uid).update(data);

    await _codes.updatePublicProfile(
      code: current.fumbleCode,
      uid: uid,
      name: nextName,
      email: publicEmail,
      photoUrl: nextPhoto,
      bio: nextBio,
      aboutMe: nextAboutMe,
      location: nextLocation,
      phone: publicPhone,
      whatsApp: publicWhatsApp,
      sharePhone: nextSharePhone,
      shareEmail: nextShareEmail,
      shareWhatsApp: nextShareWhatsApp,
      createdAt: current.createdAt,
    );

    // Best-effort: sync visible card fields onto peers' connection docs.
    try {
      final connections = await _userRef(uid).collection('connections').get();
      if (connections.docs.isEmpty) return;

      final batch = _db.batch();
      for (final doc in connections.docs) {
        final peerUid = doc.id;
        batch.set(_userRef(peerUid).collection('connections').doc(uid), {
          'peerUid': uid,
          'name': nextName,
          'email': publicEmail,
          'photoUrl': nextPhoto,
          'bio': nextBio,
          'aboutMe': nextAboutMe,
          'location': nextLocation,
          'phone': publicPhone,
          'whatsApp': publicWhatsApp,
          'sharePhone': nextSharePhone,
          'shareEmail': nextShareEmail,
          'shareWhatsApp': nextShareWhatsApp,
        }, SetOptions(merge: true));
      }
      await batch.commit();
    } catch (e, st) {
      debugPrint('[UserRepository] peer card sync failed: $e\n$st');
    }
  }

  Future<void> updateUserLastActive(String uid) async {
    await _userRef(uid).set({
      'lastActiveAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> deleteUserProfile(String uid) async {
    final userSnap = await _userRef(uid).get();
    final code = userSnap.data()?['fumbleCode'] as String?;
    final phone = (userSnap.data()?['phone'] as String?)?.trim() ?? '';
    if (phone.isNotEmpty) {
      try {
        await claimPhone(uid: uid, phone: '');
      } catch (e, st) {
        debugPrint('[UserRepository] phone release failed: $e\n$st');
      }
    }

    final connections = await _userRef(uid).collection('connections').get();
    final batch = _db.batch();
    for (final doc in connections.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_userRef(uid));
    await batch.commit();

    if (code != null && code.isNotEmpty) {
      await _codes.deletePublicProfile(code);
    }
  }
}
