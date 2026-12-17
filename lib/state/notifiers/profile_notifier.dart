import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:fumble/data/db/local_prefs.dart';
import 'package:fumble/data/models/user_profile.dart';
import 'package:fumble/data/repositories/user_repository.dart';
import 'package:fumble/services/fumble/fumble_qr.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/services/storage/profile_photo_service.dart';
import 'package:fumble/state/providers/service_providers.dart';
import 'package:fumble/utils/app_avatars.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/focus_utils.dart';
import 'package:fumble/view/widgets/avatar/avatar_picker_sheet.dart';
import 'package:fumble/view/widgets/dialogs/photo_permission_popup.dart';
import 'package:fumble/view/widgets/dialogs/photo_source_sheet.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';

class ProfileEditState {
  const ProfileEditState({
    this.isSaving = false,
    this.localPhoto,
    this.avatarAsset,
    this.removePhoto = false,
  });

  final bool isSaving;
  final File? localPhoto;
  /// Bundled avatar PNG asset path (e.g. assets/avatars/avatar-1.png).
  final String? avatarAsset;
  final bool removePhoto;

  bool hasExistingPhoto(UserProfile? profile) {
    return !removePhoto &&
        (localPhoto != null ||
            avatarAsset != null ||
            (profile?.photoUrl != null && profile!.photoUrl!.isNotEmpty));
  }

  String? displayPhotoUrl(UserProfile? profile) =>
      removePhoto ? null : profile?.photoUrl;

  ProfileEditState copyWith({
    bool? isSaving,
    File? localPhoto,
    bool clearLocalPhoto = false,
    String? avatarAsset,
    bool clearAvatar = false,
    bool? removePhoto,
  }) {
    return ProfileEditState(
      isSaving: isSaving ?? this.isSaving,
      localPhoto: clearLocalPhoto ? null : (localPhoto ?? this.localPhoto),
      avatarAsset: clearAvatar ? null : (avatarAsset ?? this.avatarAsset),
      removePhoto: removePhoto ?? this.removePhoto,
    );
  }
}

class ProfileNotifier extends Notifier<ProfileEditState> {
  UserRepository get _users => ref.read(userRepositoryProvider);

  ProfilePhotoService get _photos => ref.read(profilePhotoServiceProvider);

  UserProfile? get _currentProfile =>
      ref.read(currentUserProfileProvider).valueOrNull;

  @override
  ProfileEditState build() => const ProfileEditState();

  void resetEdit() => state = const ProfileEditState();

  void markPhotoRemoved() {
    state = state.copyWith(
      clearLocalPhoto: true,
      clearAvatar: true,
      removePhoto: true,
    );
  }

  Future<void> showPhotoSheet(BuildContext context) async {
    final choice = await showPhotoSourceSheet(
      context,
      showRemove: state.hasExistingPhoto(_currentProfile),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case PhotoSourceChoice.camera:
        if (!await ensurePhotoSourcePermission(context, camera: true)) break;
        if (!context.mounted) break;
        await _setPickedFile(context, _photos.pickFromCamera(), camera: true);
      case PhotoSourceChoice.gallery:
        if (!await ensurePhotoSourcePermission(context, camera: false)) break;
        if (!context.mounted) break;
        await _setPickedFile(context, _photos.pickFromGallery(), camera: false);
      case PhotoSourceChoice.avatar:
        final path = await showAvatarPickerSheet(context);
        if (path == null || path.isEmpty) return;
        state = state.copyWith(
          avatarAsset: AppAvatars.resolve(path) ?? path,
          clearLocalPhoto: true,
          removePhoto: false,
        );
      case PhotoSourceChoice.remove:
        markPhotoRemoved();
    }
  }

  Future<void> _setPickedFile(
    BuildContext context,
    Future<File?> pick, {
    required bool camera,
  }) async {
    try {
      final file = await pick;
      if (file == null) return;
      state = state.copyWith(
        localPhoto: file,
        clearAvatar: true,
        removePhoto: false,
      );
    } catch (e) {
      if (!context.mounted) return;
      if (isPhotoPermissionError(e)) {
        await showPhotoPermissionPopup(context, camera: camera);
        return;
      }
      if (e is PhotoTooLargeException) {
        showAppToast(AppConstant.photoTooLarge, isError: true);
        return;
      }
      debugPrint('[Profile] photo pick failed: $e');
      showAppToast(AppConstant.photoUploadFailed, isError: true);
    }
  }

  Future<void> updateShareVisibility({
    bool? sharePhone,
    bool? shareEmail,
    bool? shareWhatsApp,
  }) async {
    final profile = _currentProfile;
    if (profile == null) return;
    if (sharePhone == null && shareEmail == null && shareWhatsApp == null) {
      return;
    }

    final nextPhone = sharePhone ?? profile.sharePhone;
    final nextEmail = shareEmail ?? profile.shareEmail;
    final nextWhatsApp = shareWhatsApp ?? profile.shareWhatsApp;
    if (nextPhone == profile.sharePhone &&
        nextEmail == profile.shareEmail &&
        nextWhatsApp == profile.shareWhatsApp) {
      return;
    }

    ref.read(shareVisibilityProvider.notifier).state = (
      sharePhone: nextPhone,
      shareEmail: nextEmail,
      shareWhatsApp: nextWhatsApp,
    );
    unawaited(
      LocalPrefs.saveUserProfile(
        profile.copyWith(
          sharePhone: nextPhone,
          shareEmail: nextEmail,
          shareWhatsApp: nextWhatsApp,
        ),
      ),
    );

    try {
      await _users.updateUserProfile(
        uid: profile.uid,
        sharePhone: nextPhone,
        shareEmail: nextEmail,
        shareWhatsApp: nextWhatsApp,
      );
    } catch (e) {
      ref.read(shareVisibilityProvider.notifier).state = null;
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  Future<void> save({
    required String name,
    required String bio,
    required String aboutMe,
    required String location,
    required String phone,
    required String whatsApp,
    required bool sharePhone,
    required bool shareEmail,
  }) async {
    final profile = _currentProfile;
    if (profile == null) return;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      showAppToast(AppConstant.nameRequired, isError: true);
      return;
    }
    if (state.isSaving) return;
    if (!await NetworkGuard.ensureOnline()) return;

    unfocusKeyboard();
    state = state.copyWith(isSaving: true);
    try {
      String? nextPhoto;
      if (state.removePhoto) {
        await _photos.deleteIfStorageUrl(profile.photoUrl);
        nextPhoto = '';
      } else if (state.avatarAsset != null) {
        nextPhoto = await _photos.uploadAvatarAsset(
          uid: profile.uid,
          assetPath: state.avatarAsset!,
          previousPhotoUrl: profile.photoUrl,
        );
      } else if (state.localPhoto != null) {
        nextPhoto = await _photos.uploadProfilePhoto(
          uid: profile.uid,
          file: state.localPhoto!,
          previousPhotoUrl: profile.photoUrl,
        );
      }

      // Update QR immediately on save (before Firestore stream catches up).
      ref.read(shareVisibilityProvider.notifier).state = (
        sharePhone: sharePhone,
        shareEmail: shareEmail,
        shareWhatsApp: profile.shareWhatsApp,
      );
      unawaited(
        LocalPrefs.saveUserProfile(
          profile.copyWith(
            name: trimmedName,
            bio: bio.trim().isEmpty ? null : bio.trim(),
            aboutMe: aboutMe.trim().isEmpty ? null : aboutMe.trim(),
            location: location.trim().isEmpty ? null : location.trim(),
            phone: phone.trim().isEmpty ? null : phone.trim(),
            whatsApp: whatsApp.trim().isEmpty ? null : whatsApp.trim(),
            sharePhone: sharePhone,
            shareEmail: shareEmail,
            photoUrl: nextPhoto == null
                ? profile.photoUrl
                : (nextPhoto.isEmpty ? null : nextPhoto),
          ),
        ),
      );

      await _users.updateUserProfile(
        uid: profile.uid,
        name: trimmedName,
        photoUrl: nextPhoto,
        bio: bio,
        aboutMe: aboutMe,
        location: location,
        phone: phone,
        whatsApp: whatsApp,
        sharePhone: sharePhone,
        shareEmail: shareEmail,
        shareWhatsApp: profile.shareWhatsApp,
      );

      state = const ProfileEditState();
      showAppToast(
        nextPhoto != null
            ? AppConstant.photoUpdated
            : AppConstant.profileUpdated,
      );
    } on PhoneAlreadyUsedException {
      unawaited(LocalPrefs.saveUserProfile(profile));
      ref.read(shareVisibilityProvider.notifier).state = null;
      state = state.copyWith(isSaving: false);
      rethrow;
    } catch (e) {
      ref.read(shareVisibilityProvider.notifier).state = null;
      state = state.copyWith(isSaving: false);
      showAppToast(
        e is PhotoTooLargeException
            ? AppConstant.photoTooLarge
            : AppConstant.somethingWrong,
        isError: true,
      );
    }
  }

  Future<void> shareCurrent() async {
    final profile = _currentProfile;
    if (profile == null) return;
    await SharePlus.instance.share(
      ShareParams(
        text: AppConstant.sharefumbleMessage(profile.fumbleCode),
        subject: AppConstant.sharefumble,
      ),
    );
  }

  void copyfumbleCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
  }

  String qrPayload(UserProfile profile) => FumbleQr.build(
    userId: profile.uid,
    name: profile.name,
  );

  Future<void> updateGender(String gender) async {
    final profile = _currentProfile;
    if (profile == null) return;
    final next = gender.trim().toLowerCase();
    if (next != UserProfile.genderMale && next != UserProfile.genderFemale) {
      return;
    }
    if (profile.gender == next) return;
    if (!await NetworkGuard.ensureOnline()) return;

    unawaited(LocalPrefs.saveUserProfile(profile.copyWith(gender: next)));
    try {
      await _users.updateUserProfile(uid: profile.uid, gender: next);
    } catch (_) {
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  Future<void> applyVoiceCloneResult({
    required String voiceSampleUrl,
    required String voiceCloneId,
    String? klingVoiceId,
    String? voicePreviewUrl,
  }) async {
    final profile = _currentProfile;
    if (profile == null) return;

    // Cloud Function already wrote voice fields. Keep local cache in sync and
    // refresh the stream — avoid a second Firestore write that can fail and
    // look like "save failed" after a successful clone.
    final next = profile.copyWith(
      voiceCloneReady: true,
      voiceSampleUrl: voiceSampleUrl,
      voiceCloneId: voiceCloneId,
      klingVoiceId: klingVoiceId,
      voicePreviewUrl: voicePreviewUrl,
    );
    unawaited(LocalPrefs.saveUserProfile(next));
    ref.invalidate(currentUserProfileProvider);
    showAppToast(AppConstant.voiceSaved);
  }

  Future<void> call(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> text(String phone) async {
    final uri = Uri(scheme: 'sms', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }
}

final profileNotifierProvider =
    NotifierProvider<ProfileNotifier, ProfileEditState>(ProfileNotifier.new);
