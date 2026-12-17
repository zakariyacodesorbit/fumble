import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/utils/constant.dart';

/// One Record Memory check from the server model.
class FumbleMemoryCheck {
  const FumbleMemoryCheck({
    required this.memory,
    required this.place,
    required this.insideOutside,
    required this.firstTime,
    required this.occasion,
    this.context = '',
  });

  final String memory;
  final bool place;
  final bool insideOutside;
  final bool firstTime;
  final bool occasion;

  final String context;

  /// Place, indoor/outdoor, and meeting history are required. Occasion is not.
  bool get complete => place && insideOutside && firstTime;

  factory FumbleMemoryCheck.fromMap(Map<String, dynamic> data) {
    return FumbleMemoryCheck(
      memory: (data['memory'] as String? ?? '').trim(),
      place: data['place'] == true,
      insideOutside: data['insideOutside'] == true,
      firstTime: data['firstTimeLastime'] == true || data['firstTime'] == true,
      occasion: data['occasion'] == true,
      context: (data['context'] as String? ?? '').trim(),
    );
  }
}

class FumbleMemoryValidationException implements Exception {
  FumbleMemoryValidationException(this.message);
  final String message;
}

/// Asks the backend to read a memory and mark the four record-memory details.
class FumbleMemoryValidationService {
  FumbleMemoryValidationService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<FumbleMemoryCheck> validate(String memory) async {
    final text = memory.trim();
    debugPrint('[FumbleMemory] validate start len=${text.length}');
    try {
      final callable = _functions.httpsCallable(
        'validateFumbleMemory',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 45)),
      );
      final result = await callable.call(<String, dynamic>{'memory': text});
      final data = Map<String, dynamic>.from(result.data as Map);
      debugPrint('[FumbleMemory] validate success');
      return FumbleMemoryCheck.fromMap(data);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[FumbleMemory] FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw FumbleMemoryValidationException(_mapError(e));
    } catch (e, st) {
      debugPrint('FumbleMemoryValidationService.validate failed: $e\n$st');
      throw FumbleMemoryValidationException(AppConstant.somethingWrong);
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = e.message?.trim() ?? '';
    if (message.isNotEmpty &&
        e.code != 'internal' &&
        e.code != 'unavailable') {
      return message;
    }
    return 'Could not check this memory. Please try again.';
  }
}
