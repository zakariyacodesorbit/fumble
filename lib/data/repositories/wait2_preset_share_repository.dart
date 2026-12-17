import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:fumble/data/models/wait2_preset_share.dart';
import 'package:fumble/data/repositories/wait2_preset_repository.dart';
import 'package:fumble/utils/constant.dart';

class Wait2PresetShareException implements Exception {
  Wait2PresetShareException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Client writes for Wait 2 preset shares (Firebase catalog; Firestore metadata).
class Wait2PresetShareRepository {
  Wait2PresetShareRepository({
    FirebaseFirestore? firestore,
    Wait2PresetRepository? presets,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _presets = presets ?? Wait2PresetRepository();

  final FirebaseFirestore _db;
  final Wait2PresetRepository _presets;

  CollectionReference<Map<String, dynamic>> get _shares =>
      _db.collection('wait2PresetShares');

  /// Deterministic id so repeat shares update instead of duplicating.
  static String shareDocId({
    required String senderUid,
    required String recipientUid,
    required String presetId,
  }) {
    return '${senderUid}_${recipientUid}_${presetId.trim().toLowerCase()}';
  }

  /// Creates or refreshes a share from [senderUid] to a connected [recipientUid].
  Future<Wait2PresetShare> sharePreset({
    required String senderUid,
    required String senderName,
    required String recipientUid,
    required String recipientName,
    required String connectionId,
    required String presetId,
    required String outputVideoUrl,
  }) async {
    final preset = await _presets.getById(presetId);
    if (preset == null) {
      throw Wait2PresetShareException(AppConstant.wait2PresetUnavailable);
    }
    final peer = recipientUid.trim();
    final owner = senderUid.trim();
    if (owner.isEmpty || peer.isEmpty || owner == peer) {
      throw Wait2PresetShareException(AppConstant.somethingWrong);
    }
    final videoUrl = outputVideoUrl.trim();
    if (!videoUrl.startsWith('https://')) {
      throw Wait2PresetShareException(AppConstant.shareNeedGeneratedVideo);
    }

    // Must be an existing Fumble connection on the sender's list.
    final connectionSnap =
        await _db.collection('users').doc(owner).collection('connections').doc(peer).get();
    if (!connectionSnap.exists) {
      throw Wait2PresetShareException(AppConstant.wait2ShareNeedConnection);
    }

    final id = shareDocId(
      senderUid: owner,
      recipientUid: peer,
      presetId: preset.id,
    );
    final ref = _shares.doc(id);
    final existing = await ref.get();
    final payload = <String, dynamic>{
      'presetId': preset.id,
      'senderUid': owner,
      'recipientUid': peer,
      'connectionId': connectionId.trim().isEmpty ? peer : connectionId.trim(),
      'status': 'shared',
      'senderName': senderName.trim(),
      'recipientName': recipientName.trim(),
      'presetTitle': preset.title,
      'outputVideoUrl': videoUrl,
      'updatedAt': FieldValue.serverTimestamp(),
      if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
    };
    await ref.set(payload, SetOptions(merge: true));
    final snap = await ref.get();
    return Wait2PresetShare.fromDoc(snap);
  }

  Stream<List<Wait2PresetShare>> watchIncoming(String recipientUid) {
    final uid = recipientUid.trim();
    if (uid.isEmpty) {
      return Stream.value(const <Wait2PresetShare>[]);
    }
    return _shares
        .where('recipientUid', isEqualTo: uid)
        .where('status', isEqualTo: 'shared')
        .orderBy('updatedAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) => snap.docs.map(Wait2PresetShare.fromDoc).toList(),
        );
  }

  Stream<List<Wait2PresetShare>> watchOutgoing(String senderUid) {
    final uid = senderUid.trim();
    if (uid.isEmpty) {
      return Stream.value(const <Wait2PresetShare>[]);
    }
    return _shares
        .where('senderUid', isEqualTo: uid)
        .where('status', isEqualTo: 'shared')
        .orderBy('updatedAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) => snap.docs.map(Wait2PresetShare.fromDoc).toList(),
        );
  }
}
