import 'package:cloud_firestore/cloud_firestore.dart';

/// Private Wait 2 Fumble creation (AI image or gallery video).
class Wait2Creation {
  const Wait2Creation({
    required this.id,
    required this.ownerUid,
    required this.creationType,
    required this.sourceMode,
    required this.prompt,
    required this.status,
    this.presetId,
    this.referenceImageUrls = const [],
    this.sourceMediaUrls = const [],
    this.outputImageUrl,
    this.outputVideoUrl,
    this.storagePath,
    this.tokenCost,
    this.modelId,
    this.refunded = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String ownerUid;
  final String creationType; // ai_image | gallery_video | preset_video
  final String sourceMode; // generate_with_ai | from_gallery | preset
  final String prompt;
  final String status;
  final String? presetId;
  final List<String> referenceImageUrls;
  final List<String> sourceMediaUrls;
  final String? outputImageUrl;
  final String? outputVideoUrl;
  final String? storagePath;
  final int? tokenCost;
  final String? modelId;
  final bool refunded;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isImage => creationType == 'ai_image';
  bool get isVideo =>
      creationType == 'gallery_video' || creationType == 'preset_video';
  bool get isPresetVideo => creationType == 'preset_video';
  bool get succeeded => status == 'succeeded';
  bool get isRunning => status == 'pending' || status == 'running';

  /// A video whose coins were returned. Hidden from the Wait 2 list.
  bool get isRefundedVideo => isVideo && (refunded || status == 'refunded');

  String? get primaryOutputUrl => (outputVideoUrl?.trim().isNotEmpty ?? false)
      ? outputVideoUrl
      : outputImageUrl;

  factory Wait2Creation.fromDoc(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? const {};
    return Wait2Creation.fromMap(doc.id, data);
  }

  factory Wait2Creation.fromMap(String id, Map<String, dynamic> data) {
    DateTime? ts(dynamic v) {
      if (v is Timestamp) return v.toDate();
      return null;
    }

    List<String> urls(dynamic v) {
      if (v is! List) return const [];
      return v
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return Wait2Creation(
      id: id,
      ownerUid: (data['ownerUid'] as String?)?.trim() ?? '',
      creationType: (data['creationType'] as String?)?.trim() ?? '',
      sourceMode: (data['sourceMode'] as String?)?.trim() ?? '',
      prompt: (data['prompt'] as String?)?.trim() ?? '',
      status: (data['status'] as String?)?.trim() ?? 'pending',
      presetId: (data['presetId'] as String?)?.trim(),
      referenceImageUrls: urls(data['referenceImageUrls']),
      sourceMediaUrls: urls(data['sourceMediaUrls']),
      outputImageUrl: (data['outputImageUrl'] as String?)?.trim(),
      outputVideoUrl: (data['outputVideoUrl'] as String?)?.trim(),
      storagePath: (data['storagePath'] as String?)?.trim(),
      tokenCost: (data['tokenCost'] as num?)?.toInt(),
      modelId: (data['modelId'] as String?)?.trim(),
      refunded: data['refunded'] == true,
      createdAt: ts(data['createdAt']),
      updatedAt: ts(data['updatedAt']),
    );
  }
}
