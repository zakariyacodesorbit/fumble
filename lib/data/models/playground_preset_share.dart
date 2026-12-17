import 'package:cloud_firestore/cloud_firestore.dart';

/// A Playground adventure clip one Fumble sent to another.
class PlaygroundPresetShare {
  const PlaygroundPresetShare({
    required this.id,
    required this.adventureId,
    required this.senderUid,
    required this.recipientUid,
    required this.connectionId,
    required this.status,
    this.senderName,
    this.recipientName,
    this.adventureTitle,
    this.outputVideoUrl,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String adventureId;
  final String senderUid;
  final String recipientUid;
  final String connectionId;
  final String status;
  final String? senderName;
  final String? recipientName;
  final String? adventureTitle;
  final String? outputVideoUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isShared => status == 'shared';

  factory PlaygroundPresetShare.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return PlaygroundPresetShare.fromMap(doc.id, data);
  }

  factory PlaygroundPresetShare.fromMap(String id, Map<String, dynamic> data) {
    return PlaygroundPresetShare(
      id: id,
      adventureId: (data['adventureId'] as String?)?.trim() ?? '',
      senderUid: (data['senderUid'] as String?)?.trim() ?? '',
      recipientUid: (data['recipientUid'] as String?)?.trim() ?? '',
      connectionId: (data['connectionId'] as String?)?.trim() ?? '',
      status: (data['status'] as String?)?.trim() ?? 'shared',
      senderName: _blankToNull(data['senderName'] as String?),
      recipientName: _blankToNull(data['recipientName'] as String?),
      adventureTitle: _blankToNull(data['adventureTitle'] as String?),
      outputVideoUrl: _blankToNull(data['outputVideoUrl'] as String?),
      createdAt: _asDateTime(data['createdAt']),
      updatedAt: _asDateTime(data['updatedAt']),
    );
  }

  static String? _blankToNull(String? value) {
    final t = value?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  static DateTime? _asDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
