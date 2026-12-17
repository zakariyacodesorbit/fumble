import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/data/models/wait2_preset.dart';
import 'package:fumble/services/ai/video_generation_watch.dart';
import 'package:fumble/services/ai/wait_2_ai_image_service.dart';
import 'package:fumble/utils/constant.dart';

class Wait2AiVideoService {
  Wait2AiVideoService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<Wait2GenerationResult> generate({
    required String prompt,
    required List<String> sourceMediaUrls,
  }) async {
    debugPrint(
      '[Wait2AiVideo] generate sources=${sourceMediaUrls.length} '
      'promptLen=${prompt.trim().length}',
    );
    try {
      final retryCreationId = await VideoGenerationWatch.failedStillId(
        collection: 'wait2Creations',
        stillIsOutputImage: false,
        isSameJob: (data) =>
            (data['creationType'] as String?)?.trim() == 'gallery_video',
      );
      final callable = _functions.httpsCallable(
        'generateWait2AiVideo',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 3)),
      );
      final result = await callable.call(<String, dynamic>{
        'prompt': prompt,
        'sourceMediaUrls': sourceMediaUrls,
        'retryCreationId': ?retryCreationId,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      final parsed = Wait2GenerationResult.fromMap(data);
      if (parsed.status != 'running' && parsed.status != 'pending') {
        return parsed;
      }
      return await _awaitCreation(parsed, AppConstant.wait2VideoFailed);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[Wait2AiVideo] FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw Wait2AiException(_mapError(e));
    } on Wait2AiException {
      rethrow;
    } catch (e, st) {
      debugPrint('Wait2AiVideoService.generate failed: $e\n$st');
      if (e is TimeoutException) {
        throw Wait2AiException(AppConstant.wait2VideoTimeout);
      }
      throw Wait2AiException(AppConstant.wait2VideoFailed);
    }
  }

  Future<Wait2GenerationResult> _awaitCreation(
    Wait2GenerationResult fallback,
    String failedMessage,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || fallback.creationId.isEmpty) {
      throw Wait2AiException(AppConstant.pleaseSignInAgain);
    }
    final data = await VideoGenerationWatch.untilTerminal(
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('wait2Creations')
          .doc(fallback.creationId),
    );
    final status = (data['status'] as String?)?.trim() ?? '';
    if (status != 'succeeded') {
      final message = (data['errorMessage'] as String?)?.trim() ?? '';
      throw Wait2AiException(message.isNotEmpty ? message : failedMessage);
    }
    return Wait2GenerationResult(
      creationId: fallback.creationId,
      status: 'succeeded',
      outputImageUrl:
          data['outputImageUrl'] as String? ?? fallback.outputImageUrl,
      outputVideoUrl: data['outputVideoUrl'] as String?,
      storagePath: data['storagePath'] as String?,
      tokenCost: (data['tokenCost'] as num?)?.toInt() ?? fallback.tokenCost,
      modelId: data['modelId'] as String? ?? fallback.modelId,
    );
  }

  /// Preset path — personalize preset still, then animate to video (1 charge).
  /// Server resolves preset media from Firestore by [preset.id].
  Future<Wait2GenerationResult> generateFromPreset({
    required Wait2Preset preset,
  }) async {
    final presetId = preset.id.trim();
    if (presetId.isEmpty) {
      throw Wait2AiException(AppConstant.wait2PresetUnavailable);
    }
    debugPrint('[Wait2AiVideo] generateFromPreset id=$presetId');
    try {
      final retryCreationId = await VideoGenerationWatch.failedStillId(
        collection: 'wait2Creations',
        isSameJob: (data) {
          final type = (data['creationType'] as String?)?.trim() ?? '';
          final id = (data['presetId'] as String?)?.trim() ?? '';
          return type == 'preset_video' && id == presetId;
        },
      );
      final callable = _functions.httpsCallable(
        'generateWait2PresetAiVideo',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 4)),
      );
      final result = await callable.call(<String, dynamic>{
        'presetId': presetId,
        'retryCreationId': ?retryCreationId,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      final parsed = Wait2GenerationResult.fromMap(data);
      if (parsed.status != 'running' && parsed.status != 'pending') {
        return parsed;
      }
      return await _awaitCreation(parsed, AppConstant.wait2VideoFailed);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[Wait2AiVideo] preset FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw Wait2AiException(_mapError(e));
    } catch (e, st) {
      debugPrint('Wait2AiVideoService.generateFromPreset failed: $e\n$st');
      if (e is Wait2AiException) rethrow;
      if (e is TimeoutException) {
        throw Wait2AiException(AppConstant.wait2VideoTimeout);
      }
      throw Wait2AiException(AppConstant.wait2VideoFailed);
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = (e.message ?? '').trim();
    final lower = message.toLowerCase();
    if (lower.contains('no credit') ||
        lower.contains('exhausted balance') ||
        lower.contains('user is locked')) {
      return AppConstant.aiVideoProviderNoCredit;
    }
    if (lower.contains('not enough ai coins')) {
      return AppConstant.notEnoughAiCoins;
    }
    if (lower.contains('reference image')) {
      return AppConstant.wait2NeedReferenceOrProfile;
    }
    if (lower.contains('profile photo')) {
      return AppConstant.wait2PresetNeedProfilePhoto;
    }
    if (lower.contains('no source image') ||
        lower.contains('has no source image') ||
        lower.contains('no source video') ||
        lower.contains('has no source video')) {
      return AppConstant.wait2PresetNeedSourceImage;
    }
    if (lower.contains('unknown wait 2 preset')) {
      return AppConstant.wait2PresetUnavailable;
    }
    if (lower.contains('at least one photo')) {
      return AppConstant.wait2NeedGalleryPhotos;
    }
    if (lower.contains('write a short story')) {
      return AppConstant.wait2NeedPrompt;
    }
    if (lower.contains('clear description') ||
        lower.contains('real words') ||
        lower.contains('random letters')) {
      return AppConstant.aiPromptNeedMeaningful;
    }
    if (lower.contains('rejected') || lower.contains('provider')) {
      return AppConstant.aiVideoUnavailable;
    }
    if (message.isNotEmpty) return message;
    return switch (e.code) {
      'unauthenticated' => AppConstant.pleaseSignInAgain,
      'deadline-exceeded' => AppConstant.wait2VideoTimeout,
      'resource-exhausted' => 'Too many requests. Try again shortly.',
      'internal' => AppConstant.wait2VideoFailed,
      _ => AppConstant.somethingWrong,
    };
  }
}
