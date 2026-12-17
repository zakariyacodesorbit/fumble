import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/utils/constant.dart';

class Wait2AiImageService {
  Wait2AiImageService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<Wait2GenerationResult> generate({
    required String prompt,
    List<String> referenceImageUrls = const [],
  }) async {
    debugPrint(
      '[Wait2AiImage] generate refs=${referenceImageUrls.length} '
      'promptLen=${prompt.trim().length}',
    );
    try {
      final callable = _functions.httpsCallable(
        'generateWait2AiImage',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 5)),
      );
      final result = await callable.call(<String, dynamic>{
        'prompt': prompt,
        'referenceImageUrls': referenceImageUrls,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      return Wait2GenerationResult.fromMap(data);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[Wait2AiImage] FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw Wait2AiException(_mapError(e));
    } catch (e, st) {
      debugPrint('Wait2AiImageService.generate failed: $e\n$st');
      throw Wait2AiException(AppConstant.wait2ImageFailed);
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = (e.message ?? '').trim();
    final lower = message.toLowerCase();
    if (lower.contains('no credit') ||
        lower.contains('exhausted balance') ||
        lower.contains('user is locked') ||
        lower.contains('provider')) {
      return AppConstant.aiImageProviderNoCredit;
    }
    if (lower.contains('not enough ai coins')) {
      return AppConstant.notEnoughAiCoins;
    }
    if (lower.contains('reference image') ||
        lower.contains('profile photo')) {
      return AppConstant.wait2NeedReferenceOrProfile;
    }
    if (lower.contains('write a short story')) {
      return AppConstant.wait2NeedPrompt;
    }
    if (lower.contains('clear description') ||
        lower.contains('real words') ||
        lower.contains('random letters')) {
      return AppConstant.aiPromptNeedMeaningful;
    }
    if (lower.contains('rejected') ||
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
      'failed-precondition' => AppConstant.aiImageUnavailable,
      'resource-exhausted' => 'Too many requests. Try again shortly.',
      'internal' => AppConstant.wait2ImageFailed,
      _ => AppConstant.aiImageFailedGeneric,
    };
  }
}

class Wait2AiException implements Exception {
  Wait2AiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class Wait2GenerationResult {
  const Wait2GenerationResult({
    required this.creationId,
    required this.status,
    this.outputImageUrl,
    this.outputVideoUrl,
    this.storagePath,
    this.tokenCost,
    this.modelId,
  });

  final String creationId;
  final String status;
  final String? outputImageUrl;
  final String? outputVideoUrl;
  final String? storagePath;
  final int? tokenCost;
  final String? modelId;

  bool get succeeded => status == 'succeeded';

  factory Wait2GenerationResult.fromMap(Map<String, dynamic> data) {
    return Wait2GenerationResult(
      creationId: data['creationId'] as String? ?? '',
      status: data['status'] as String? ?? 'failed',
      outputImageUrl: data['outputImageUrl'] as String?,
      outputVideoUrl: data['outputVideoUrl'] as String?,
      storagePath: data['storagePath'] as String?,
      tokenCost: (data['tokenCost'] as num?)?.toInt(),
      modelId: data['modelId'] as String?,
    );
  }
}
