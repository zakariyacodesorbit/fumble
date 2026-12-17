import 'package:cloud_firestore/cloud_firestore.dart';

/// Firestore record for sharing a **local** Wait 2 preset with a Fumble.
///
/// Preset media stays in the app; only [presetId] identifies which local
/// Firebase `wait2_presets` entry both sides should open.
class Wait2PresetShare {
  const Wait2PresetShare({
    required this.id,
    required this.presetId,
    required this.senderUid,
    required this.recipientUid,
    required this.connectionId,
    required this.status,
    this.senderName,
    this.recipientName,
    this.presetTitle,
    this.outputVideoUrl,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String presetId;
  final String senderUid;
  final String recipientUid;
  /// Connection doc id on the sender's list (usually [recipientUid]).
  final String connectionId;
  final String status;
  final String? senderName;
  final String? recipientName;
  final String? presetTitle;
  /// Generated clip the sender shared. Empty for older metadata-only shares.
  final String? outputVideoUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isShared => status == 'shared';

  factory Wait2PresetShare.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return Wait2PresetShare.fromMap(doc.id, data);
  }

  factory Wait2PresetShare.fromMap(String id, Map<String, dynamic> data) {
    return Wait2PresetShare(
      id: id,
      presetId: (data['presetId'] as String?)?.trim() ?? '',
      senderUid: (data['senderUid'] as String?)?.trim() ?? '',
      recipientUid: (data['recipientUid'] as String?)?.trim() ?? '',
      connectionId: (data['connectionId'] as String?)?.trim() ?? '',
      status: (data['status'] as String?)?.trim() ?? 'shared',
      senderName: _blankToNull(data['senderName'] as String?),
      recipientName: _blankToNull(data['recipientName'] as String?),
      presetTitle: _blankToNull(data['presetTitle'] as String?),
      outputVideoUrl: _blankToNull(data['outputVideoUrl'] as String?),
      createdAt: _asDateTime(data['createdAt']),
      updatedAt: _asDateTime(data['updatedAt']),
    );
  }

  Map<String, dynamic> toCreateMap() => {
        'presetId': presetId,
        'senderUid': senderUid,
        'recipientUid': recipientUid,
        'connectionId': connectionId,
        'status': status,
        if (senderName != null) 'senderName': senderName,
        if (recipientName != null) 'recipientName': recipientName,
        if (presetTitle != null) 'presetTitle': presetTitle,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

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
