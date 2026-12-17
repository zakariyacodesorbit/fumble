import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/services/ai/ai_image_memory_service.dart';
import 'package:fumble/utils/constant.dart';

/// Client for Half Fumble AI Image Memory Cloud Functions.
///
/// Uses only the Fumbler's profile photo — never invents the invitee.
class HalfFumbleAiImageService {
  HalfFumbleAiImageService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<AiImageGenerationResult> generate({
    required String halfFumbleId,
    /// Composition: `self` (include the person) or `scene` (location only).
    /// Sent to the backend prompt builder. Not the server `lock` mode.
    String mode = 'self',
  }) async {
    debugPrint(
      '[HalfFumbleAiImage] generate start halfFumbleId=$halfFumbleId mode=$mode',
    );
    try {
      final callable = _functions.httpsCallable(
        'generateHalfFumbleAiImageMemory',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 5)),
      );
      final result = await callable.call(<String, dynamic>{
        'halfFumbleId': halfFumbleId,
        'mode': mode,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      debugPrint('[HalfFumbleAiImage] generate success data=$data');
      return AiImageGenerationResult.fromMap(data);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[HalfFumbleAiImage] FirebaseFunctionsException '
        'code=${e.code} message=${e.message} details=${e.details}',
      );
      throw AiImageMemoryException(_mapError(e));
    } catch (e, st) {
      debugPrint('HalfFumbleAiImageService.generate failed: $e\n$st');
      throw AiImageMemoryException(
        'Image generation failed. Please try again.',
      );
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = (e.message ?? '').trim();
    final lower = message.toLowerCase();
    if (lower.contains('no credit') ||
        lower.contains('exhausted balance') ||
        lower.contains('provider billing') ||
        lower.contains('user is locked')) {
      return AppConstant.aiImageProviderNoCredit;
    }
    if (lower.contains('profile photo')) {
      return AppConstant.halfFumbleAiNeedProfilePhoto;
    }
    if (lower.contains('record a memory')) {
      return AppConstant.aiImageGenerateNeedMemory;
    }
    if (lower.contains('clear description') ||
        lower.contains('real words') ||
        lower.contains('random letters')) {
      return AppConstant.aiPromptNeedMeaningful;
    }
    if (lower.contains('rejected') ||
        lower.contains('provider') ||
        lower.contains('couldn\'t create this image') ||
        lower.contains('could not create this image')) {
      return AppConstant.aiImageUnavailable;
    }
    if (message.isNotEmpty &&
        !lower.contains('fal') &&
        !lower.contains('flux')) {
      return message;
    }
    return switch (e.code) {
      'unauthenticated' => AppConstant.pleaseSignInAgain,
      'permission-denied' => 'You do not have access to this Half Fumble.',
      'failed-precondition' => AppConstant.aiImageUnavailable,
      'resource-exhausted' => 'Too many requests. Try again shortly.',
      'internal' => AppConstant.aiImageFailedGeneric,
      _ => AppConstant.aiImageFailedGeneric,
    };
  }
}
