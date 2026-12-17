import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import 'package:fumble/utils/constant.dart';

/// One Wait 2 story check from the server model.
class Wait2StoryCheck {
  const Wait2StoryCheck({
    required this.story,
    required this.where,
    required this.who,
    required this.what,
  });

  final String story;
  final bool where;
  final bool who;
  final bool what;

  /// Place, people, and action are all required before generation.
  bool get complete => where && who && what;

  factory Wait2StoryCheck.fromMap(Map<String, dynamic> data) {
    return Wait2StoryCheck(
      story: (data['story'] as String? ?? '').trim(),
      where: data['where'] == true,
      who: data['who'] == true,
      what: data['what'] == true,
    );
  }
}

class Wait2StoryValidationException implements Exception {
  Wait2StoryValidationException(this.message);
  final String message;
}

/// Asks the backend to read a Wait 2 story and mark where, who, and what.
class Wait2StoryValidationService {
  Wait2StoryValidationService({FirebaseFunctions? functions})
      : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<Wait2StoryCheck> validate(String story) async {
    final text = story.trim();
    debugPrint('[Wait2Story] validate start len=${text.length}');
    try {
      final callable = _functions.httpsCallable(
        'validateWait2Story',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 45)),
      );
      final result = await callable.call(<String, dynamic>{'story': text});
      final data = Map<String, dynamic>.from(result.data as Map);
      debugPrint('[Wait2Story] validate success');
      return Wait2StoryCheck.fromMap(data);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[Wait2Story] FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw Wait2StoryValidationException(_mapError(e));
    } catch (e, st) {
      debugPrint('Wait2StoryValidationService.validate failed: $e\n$st');
      throw Wait2StoryValidationException(AppConstant.somethingWrong);
    }
  }

  String _mapError(FirebaseFunctionsException e) {
    final message = e.message?.trim() ?? '';
    if (message.isNotEmpty &&
        e.code != 'internal' &&
        e.code != 'unavailable') {
      return message;
    }
    return 'Could not check this story. Please try again.';
  }
}
