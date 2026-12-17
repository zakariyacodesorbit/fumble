import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Waits for a video generation document the webhook updates.
/// This is a Firestore listener, not a long Cloud Function call.
class VideoGenerationWatch {
  static Future<Map<String, dynamic>> untilTerminal(
    DocumentReference<Map<String, dynamic>> doc, {
    Duration timeout = const Duration(minutes: 12),
  }) async {
    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> sub;
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Video generation is taking longer than expected.'),
        );
      }
    });
    sub = doc.snapshots().listen(
      (snap) {
        final data = snap.data();
        if (data == null) return;
        final status = (data['status'] as String?)?.trim() ?? '';
        if (status == 'succeeded' ||
            status == 'failed' ||
            status == 'refunded') {
          if (!completer.isCompleted) completer.complete(data);
        }
      },
      onError: (Object error) {
        if (!completer.isCompleted) completer.completeError(error);
      },
    );
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  /// Latest failed creation that still has a personalized still.
  static Future<String?> failedStillId({
    required String collection,
    required bool Function(Map<String, dynamic> data) isSameJob,
    bool stillIsOutputImage = true,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection(collection)
          .orderBy('createdAt', descending: true)
          .limit(12)
          .get();
      for (final doc in snap.docs) {
        final data = doc.data();
        if (!isSameJob(data)) continue;
        final status = (data['status'] as String?)?.trim() ?? '';
        if (status == 'succeeded' ||
            status == 'running' ||
            status == 'pending') {
          return null;
        }
        final prompt = (data['videoPrompt'] as String?)?.trim() ?? '';
        final still = stillIsOutputImage
            ? (data['outputImageUrl'] as String?)?.trim() ?? ''
            : _firstUrl(data['sourceMediaUrls']);
        if (prompt.isNotEmpty && still.startsWith('http')) return doc.id;
        return null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String _firstUrl(dynamic value) {
    if (value is! List || value.isEmpty) return '';
    return value.first?.toString().trim() ?? '';
  }
}
