import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/services/ai/video_generation_watch.dart';
import 'package:fumble/utils/constant.dart';

/// Client for AI Video Memory Cloud Functions.
///
/// Never talks to Fal.ai directly — all generation runs on the backend.
class AiVideoMemoryService {
  AiVideoMemoryService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<AiVideoGenerationResult> generate({
    required String peerUid,
  }) async {
    debugPrint('[AiVideoMemory] generate start peerUid=$peerUid');
    try {
      final callable = _functions.httpsCallable(
        'generateAiVideoMemory',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 2)),
      );
      final result = await callable.call(<String, dynamic>{
        'peerUid': peerUid,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      final parsed = AiVideoGenerationResult.fromMap(data);
      if (parsed.status != 'running' && parsed.status != 'pending') {
        return parsed;
      }
      return await _awaitGeneration(
        peerUid: peerUid,
        generationId: parsed.generationId,
        fallback: parsed,
      );
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[AiVideoMemory] generate FirebaseFunctionsException '
        'code=${e.code} message=${e.message} details=${e.details}',
      );
      throw AiVideoMemoryException(_mapError(e));
    } on AiVideoMemoryException {
      rethrow;
    } catch (e, st) {
      debugPrint('AiVideoMemoryService.generate failed: $e\n$st');
      throw AiVideoMemoryException(AppConstant.aiVideoFailedGeneric);
    }
  }

  Future<AiVideoGenerationResult> _awaitGeneration({
    required String peerUid,
    required String generationId,
    required AiVideoGenerationResult fallback,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || generationId.isEmpty) {
      throw AiVideoMemoryException(AppConstant.pleaseSignInAgain);
    }
    final doc = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('connections')
        .doc(peerUid)
        .collection('aiVideoGenerations')
        .doc(generationId);
    try {
      final data = await VideoGenerationWatch.untilTerminal(doc);
      final status = (data['status'] as String?)?.trim() ?? '';
      if (status != 'succeeded') {
        final message = (data['errorMessage'] as String?)?.trim() ?? '';
        throw AiVideoMemoryException(
          message.isNotEmpty ? message : AppConstant.aiVideoFailedGeneric,
        );
      }
      final url = (data['videoUrl'] as String?)?.trim() ?? '';
      return AiVideoGenerationResult(
        generationId: generationId,
        status: 'succeeded',
        videoUrl: url.isEmpty ? null : url,
        storagePath: data['storagePath'] as String?,
        tokenCost: (data['tokenCost'] as num?)?.toInt() ?? fallback.tokenCost,
        modelId: data['modelId'] as String? ?? fallback.modelId,
        locked: data['locked'] == true,
      );
    } on AiVideoMemoryException {
      rethrow;
    } on TimeoutException {
      throw AiVideoMemoryException(
        'Video generation is taking longer than expected. Please try again.',
      );
    }
  }

  Future<AiVideoGenerationResult> status({
    required String peerUid,
    required String generationId,
  }) async {
    try {
      final callable = _functions.httpsCallable('getAiVideoGenerationStatus');
      final result = await callable.call(<String, dynamic>{
        'peerUid': peerUid,
        'generationId': generationId,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      return AiVideoGenerationResult.fromMap(data);
    } on FirebaseFunctionsException catch (e) {
      throw AiVideoMemoryException(_mapError(e));
    } catch (e, st) {
      debugPrint('AiVideoMemoryService.status failed: $e\n$st');
      throw AiVideoMemoryException('Could not load generation status.');
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = (e.message ?? '').trim();
    final lower = message.toLowerCase();
    if (lower.contains('no credit') ||
        lower.contains('exhausted balance') ||
        lower.contains('provider billing') ||
        lower.contains('user is locked')) {
      return AppConstant.aiVideoProviderNoCredit;
    }
    if (lower.contains('lock an ai image')) {
      return AppConstant.aiVideoNeedLockedImage;
    }
    if (lower.contains('record a memory')) {
      return AppConstant.aiVideoGenerateNeedMemory;
    }
    if (lower.contains('clear description') ||
        lower.contains('real words') ||
        lower.contains('random letters')) {
      return AppConstant.aiPromptNeedMeaningful;
    }
    // Never surface provider jargon ("rejected", "prompt", etc.).
    if (lower.contains('rejected') ||
        lower.contains('provider') ||
        lower.contains('string_too_long') ||
        lower.contains('couldn\'t create this video') ||
        lower.contains('could not create this video')) {
      return AppConstant.aiVideoUnavailable;
    }
    if (message.isNotEmpty &&
        !lower.contains('fal') &&
        !lower.contains('kling')) {
      return message;
    }
    return switch (e.code) {
      'unauthenticated' => AppConstant.pleaseSignInAgain,
      'permission-denied' => 'You do not have access to this encounter.',
      'failed-precondition' => AppConstant.aiVideoUnavailable,
      'resource-exhausted' => 'Too many requests. Try again shortly.',
      'deadline-exceeded' =>
        'Video generation is taking longer than expected. Please try again.',
      'internal' => AppConstant.aiVideoFailedGeneric,
      _ => AppConstant.aiVideoFailedGeneric,
    };
  }
}

class AiVideoMemoryException implements Exception {
  AiVideoMemoryException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AiVideoGenerationResult {
  const AiVideoGenerationResult({
    required this.generationId,
    required this.status,
    this.videoUrl,
    this.storagePath,
    this.tokenCost,
    this.modelId,
    this.locked = false,
  });

  final String generationId;
  final String status;
  final String? videoUrl;
  final String? storagePath;
  final int? tokenCost;
  final String? modelId;
  final bool locked;

  bool get succeeded => status == 'succeeded';

  factory AiVideoGenerationResult.fromMap(Map<String, dynamic> data) {
    return AiVideoGenerationResult(
      generationId: data['generationId'] as String? ?? '',
      status: data['status'] as String? ?? 'failed',
      videoUrl: data['videoUrl'] as String?,
      storagePath: data['storagePath'] as String?,
      tokenCost: (data['tokenCost'] as num?)?.toInt(),
      modelId: data['modelId'] as String?,
      locked: data['locked'] == true,
    );
  }
}
