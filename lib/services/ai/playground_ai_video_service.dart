import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/data/models/playground_adventure.dart';
import 'package:fumble/services/ai/video_generation_watch.dart';
import 'package:fumble/services/ai/wait_2_ai_image_service.dart';
import 'package:fumble/utils/constant.dart';

class PlaygroundAiVideoService {
  PlaygroundAiVideoService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  /// Dual-identity playground adventure video (1 charge for both stages).
  Future<Wait2GenerationResult> generate({
    required PlaygroundAdventure adventure,
    required String peerUid,
  }) async {
    final peer = peerUid.trim();
    if (peer.isEmpty) {
      throw Wait2AiException(AppConstant.playgroundNeedConnection);
    }
    final adventureId = adventure.id.trim();
    if (adventureId.isEmpty) {
      throw Wait2AiException(AppConstant.playgroundAdventureUnavailable);
    }
    debugPrint(
      '[PlaygroundAiVideo] generate adventure=$adventureId peer=$peer',
    );
    try {
      final retryCreationId = await VideoGenerationWatch.failedStillId(
        collection: 'playgroundCreations',
        isSameJob: (data) {
          final type = (data['creationType'] as String?)?.trim() ?? '';
          final adventure =
              (data['adventureId'] as String?)?.trim().toLowerCase() ?? '';
          final ownerPeer = (data['peerUid'] as String?)?.trim() ?? '';
          return type == 'playground_video' &&
              adventure == adventureId.toLowerCase() &&
              ownerPeer == peer;
        },
      );
      final callable = _functions.httpsCallable(
        'generatePlaygroundAiVideo',
        options: HttpsCallableOptions(timeout: const Duration(minutes: 4)),
      );
      final result = await callable.call(<String, dynamic>{
        'adventureId': adventureId,
        'peerUid': peer,
        'retryCreationId': ?retryCreationId,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      final parsed = Wait2GenerationResult.fromMap(data);
      if (parsed.status != 'running' && parsed.status != 'pending') {
        return parsed;
      }
      return await _awaitCreation(
        collection: 'playgroundCreations',
        creationId: parsed.creationId,
        fallback: parsed,
      );
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[PlaygroundAiVideo] FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw Wait2AiException(_mapError(e));
    } on Wait2AiException {
      rethrow;
    } catch (e, st) {
      debugPrint('PlaygroundAiVideoService.generate failed: $e\n$st');
      if (e is TimeoutException) {
        throw Wait2AiException(AppConstant.playgroundVideoTimeout);
      }
      throw Wait2AiException(AppConstant.playgroundVideoFailed);
    }
  }

  Future<Wait2GenerationResult> _awaitCreation({
    required String collection,
    required String creationId,
    required Wait2GenerationResult fallback,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || creationId.isEmpty) {
      throw Wait2AiException(AppConstant.pleaseSignInAgain);
    }
    final data = await VideoGenerationWatch.untilTerminal(
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection(collection)
          .doc(creationId),
    );
    final status = (data['status'] as String?)?.trim() ?? '';
    if (status != 'succeeded') {
      final message = (data['errorMessage'] as String?)?.trim() ?? '';
      throw Wait2AiException(
        message.isNotEmpty ? message : AppConstant.playgroundVideoFailed,
      );
    }
    return Wait2GenerationResult(
      creationId: creationId,
      status: 'succeeded',
      outputImageUrl: data['outputImageUrl'] as String? ?? fallback.outputImageUrl,
      outputVideoUrl: data['outputVideoUrl'] as String?,
      storagePath: data['storagePath'] as String?,
      tokenCost: (data['tokenCost'] as num?)?.toInt() ?? fallback.tokenCost,
      modelId: data['modelId'] as String? ?? fallback.modelId,
    );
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
    if (lower.contains('add a profile photo') ||
        lower.contains('profile photo before generating a playground')) {
      return AppConstant.playgroundNeedProfilePhoto;
    }
    if (lower.contains('fumble needs a profile photo') ||
        (lower.contains('peer') && lower.contains('profile photo'))) {
      return AppConstant.playgroundNeedPeerPhoto;
    }
    if (lower.contains('no source image') ||
        lower.contains('has no source image')) {
      return AppConstant.playgroundNeedSourceImage;
    }
    if (lower.contains('unknown playground') ||
        lower.contains('unknown adventure')) {
      return AppConstant.playgroundAdventureUnavailable;
    }
    if (lower.contains('only generate with someone') ||
        lower.contains('do not have access') ||
        lower.contains('invalid peer')) {
      return AppConstant.playgroundNeedConnection;
    }
    if (lower.contains('personalize this adventure') ||
        lower.contains('couldn\'t personalize')) {
      return AppConstant.playgroundImageFailed;
    }
    if (lower.contains('rejected') || lower.contains('provider')) {
      return AppConstant.aiVideoUnavailable;
    }
    if (message.isNotEmpty) return message;
    return switch (e.code) {
      'unauthenticated' => AppConstant.pleaseSignInAgain,
      'deadline-exceeded' => AppConstant.playgroundVideoTimeout,
      'resource-exhausted' => 'Too many requests. Try again shortly.',
      'internal' => AppConstant.playgroundVideoFailed,
      _ => AppConstant.somethingWrong,
    };
  }
}
