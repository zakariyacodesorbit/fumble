import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:fumble/data/models/playground_preset_share.dart';
import 'package:fumble/data/repositories/playground_preset_repository.dart';
import 'package:fumble/data/repositories/wait2_preset_share_repository.dart';
import 'package:fumble/utils/constant.dart';

/// Client writes for Playground adventure shares.
class PlaygroundPresetShareRepository {
  PlaygroundPresetShareRepository({
    FirebaseFirestore? firestore,
    PlaygroundPresetRepository? presets,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _presets = presets ?? PlaygroundPresetRepository();

  final FirebaseFirestore _db;
  final PlaygroundPresetRepository _presets;

  CollectionReference<Map<String, dynamic>> get _shares =>
      _db.collection('playgroundPresetShares');

  static String shareDocId({
    required String senderUid,
    required String recipientUid,
    required String adventureId,
  }) {
    return '${senderUid}_${recipientUid}_${adventureId.trim().toLowerCase()}';
  }

  Future<PlaygroundPresetShare> shareAdventure({
    required String senderUid,
    required String senderName,
    required String recipientUid,
    required String recipientName,
    required String connectionId,
    required String adventureId,
    required String outputVideoUrl,
  }) async {
    final adventure = await _presets.getById(adventureId);
    if (adventure == null) {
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

    final connectionSnap = await _db
        .collection('users')
        .doc(owner)
        .collection('connections')
        .doc(peer)
        .get();
    if (!connectionSnap.exists) {
      throw Wait2PresetShareException(AppConstant.wait2ShareNeedConnection);
    }

    final id = shareDocId(
      senderUid: owner,
      recipientUid: peer,
      adventureId: adventure.id,
    );
    final ref = _shares.doc(id);
    final existing = await ref.get();
    final payload = <String, dynamic>{
      'adventureId': adventure.id,
      'senderUid': owner,
      'recipientUid': peer,
      'connectionId': connectionId.trim().isEmpty ? peer : connectionId.trim(),
      'status': 'shared',
      'senderName': senderName.trim(),
      'recipientName': recipientName.trim(),
      'adventureTitle': adventure.title,
      'outputVideoUrl': videoUrl,
      'updatedAt': FieldValue.serverTimestamp(),
      if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
    };
    await ref.set(payload, SetOptions(merge: true));
    final snap = await ref.get();
    return PlaygroundPresetShare.fromDoc(snap);
  }

  Stream<List<PlaygroundPresetShare>> watchIncoming(String recipientUid) {
    final uid = recipientUid.trim();
    if (uid.isEmpty) {
      return Stream.value(const <PlaygroundPresetShare>[]);
    }
    return _shares
        .where('recipientUid', isEqualTo: uid)
        .where('status', isEqualTo: 'shared')
        .orderBy('updatedAt', descending: true)
        .limit(40)
        .snapshots()
        .map((snap) => snap.docs.map(PlaygroundPresetShare.fromDoc).toList());
  }
}
