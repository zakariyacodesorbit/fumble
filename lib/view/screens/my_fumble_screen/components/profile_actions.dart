import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:fumble/core/navigation/app_routes.dart';
import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/data/models/user_profile.dart';
import 'package:fumble/data/repositories/user_repository.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/focus_utils.dart';
import 'package:fumble/view/screens/setting_screen/components/setting_actions.dart';
import 'package:fumble/view/widgets/dialogs/loading_dialog.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/inputs/phone_country_field.dart';

abstract final class ProfileActions {
  ProfileActions._();

  static void openSettings() => push(AppRoutes.settings);

  /// Blocks opening Settings while Make My Picture AI is in flight (with confirm).
  static Future<void> openSettingsGuarded(
    BuildContext context,
    WidgetRef ref,
  ) async {
    if (!ref.read(makeMyPictureInFlightProvider)) {
      openSettings();
      return;
    }
    var leave = false;
    await SettingActions.showConfirmSheet(
      context: context,
      title: AppConstant.aiGenerationLeaveTitle,
      description: AppConstant.aiGenerationLeaveBody,
      primaryCta: AppConstant.aiGenerationLeaveCta,
      destructive: false,
      onPrimaryTap: () => leave = true,
    );
    if (leave) openSettings();
  }

  static void copyFumbleCode(WidgetRef ref, String code) {
    ref.read(profileNotifierProvider.notifier).copyfumbleCode(code);
  }

  static Future<void> updateGender(WidgetRef ref, String gender) {
    return ref.read(profileNotifierProvider.notifier).updateGender(gender);
  }

  static void showAiImageComingSoon() {
    showAppToast(AppConstant.aiImageComingSoon);
  }

  /// Opens Settings when mic access is permanently denied.
  static Future<void> showMicPermissionSettings(BuildContext context) async {
    await SettingActions.showConfirmSheet(
      context: context,
      title: AppConstant.micPermissionTitle,
      description: AppConstant.micPermissionSettings,
      primaryCta: AppConstant.openSettings,
      destructive: false,
      onPrimaryTap: openAppSettings,
    );
  }

  static Future<void> applyVoiceCloneResult({
    required WidgetRef ref,
    required String voiceSampleUrl,
    required String voiceCloneId,
    String? klingVoiceId,
    String? voicePreviewUrl,
  }) {
    return ref.read(profileNotifierProvider.notifier).applyVoiceCloneResult(
          voiceSampleUrl: voiceSampleUrl,
          voiceCloneId: voiceCloneId,
          klingVoiceId: klingVoiceId,
          voicePreviewUrl: voicePreviewUrl,
        );
  }

  static Future<void> call(String? phone) async {
    final value = phone?.trim();
    if (value == null || value.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: value);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  static Future<void> text(String? phone) async {
    final value = phone?.trim();
    if (value == null || value.isEmpty) return;
    final uri = Uri(scheme: 'sms', path: value);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  static Future<void> whatsApp(String? phone) async {
    final digits = phone?.replaceAll(RegExp(r'\D'), '') ?? '';
    if (digits.isEmpty) return;
    final uri = Uri.parse('https://wa.me/$digits');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  static Future<void> showPhotoSheet({
    required BuildContext context,
    required WidgetRef ref,
  }) {
    return ref.read(profileNotifierProvider.notifier).showPhotoSheet(context);
  }

  static Future<bool> save({
    required WidgetRef ref,
    required UserProfile profile,
    required String name,
    required String bio,
    required String aboutMe,
    required String location,
    required String phone,
    required String nationalPhone,
    required String whatsApp,
    required String nationalWhatsApp,
  }) async {
    if (nationalPhone.trim().isNotEmpty &&
        !PhoneCountryField.isValidNational(nationalPhone)) {
      showAppToast(AppConstant.phoneInvalid, isError: true);
      return false;
    }
    if (nationalWhatsApp.trim().isNotEmpty &&
        !PhoneCountryField.isValidNational(nationalWhatsApp)) {
      showAppToast(AppConstant.phoneInvalid, isError: true);
      return false;
    }

    await unfocusKeyboard();
    showLoadingDialog(message: AppConstant.loading);
    try {
      await ref.read(profileNotifierProvider.notifier).save(
            name: name,
            bio: bio,
            aboutMe: aboutMe,
            location: location,
            phone: phone,
            whatsApp: whatsApp,
            sharePhone: profile.sharePhone,
            shareEmail: profile.shareEmail,
          );
      return true;
    } on PhoneAlreadyUsedException {
      showAppToast(AppConstant.phoneAlreadyUsed, isError: true);
      return false;
    } finally {
      hideLoadingDialog();
    }
  }

  static void resetEdit(WidgetRef ref) {
    ref.read(profileNotifierProvider.notifier).resetEdit();
  }

  static void retryLoad(WidgetRef ref) {
    ref.invalidate(currentUserProfileProvider);
  }
}
