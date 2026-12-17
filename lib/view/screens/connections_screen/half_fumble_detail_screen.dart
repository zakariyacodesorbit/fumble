import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/half_fumble.dart';
import 'package:fumble/data/repositories/half_fumble_repository.dart';
import 'package:fumble/services/ai/ai_image_memory_service.dart';
import 'package:fumble/services/ai/fumble_memory_validation_service.dart';
import 'package:fumble/services/half_fumble/half_fumble_invite_share.dart';
import 'package:fumble/services/location/fumble_location_service.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/services/speech/voice_memory_service.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/ai_prompt_validator.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_ai_group_card.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_ai_hero_image.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_detail_actions.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_actions.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_moment_card.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/ai_coins_badge.dart';
import 'package:fumble/view/screens/setting_screen/components/setting_actions.dart';
import 'package:fumble/view/widgets/base/base_screen_widget.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/extention/widget_extension.dart';
import 'package:fumble/view/widgets/feedback/app_error_state.dart';
import 'package:fumble/view/widgets/feedback/app_loader.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/inputs/phone_country_field.dart';
import 'package:fumble/view/widgets/layout/app_app_bar.dart';
import 'package:fumble/view/widgets/maps/fumble_moment_map.dart';
import 'package:fumble/view/widgets/media/ai_image_full_view.dart';
import 'package:fumble/view/widgets/profile/profile_card.dart';

class HalfFumbleDetailScreen extends ConsumerStatefulWidget {
  const HalfFumbleDetailScreen({super.key, required this.halfFumbleId});

  final String halfFumbleId;

  @override
  ConsumerState<HalfFumbleDetailScreen> createState() =>
      _HalfFumbleDetailScreenState();
}

class _HalfFumbleDetailScreenState
    extends ConsumerState<HalfFumbleDetailScreen> {
  final _note = TextEditingController();
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _aiPrompt = TextEditingController();
  VoiceMemoryService? _voice;
  var _initializedNote = false;
  var _nameSeeded = false;
  var _locationSeeded = false;
  var _seedingControllers = false;
  var _saving = false;
  var _validatingMemory = false;
  FumbleMemoryCheck? _memoryCheck;
  var _sendingInvite = false;
  var _editingName = false;
  var _editingLocation = false;
  DateTime? _editedMoment;
  var _listening = false;
  var _voiceStarting = false;
  var _aiTab = ConnectionAiTab.record;
  var _memorySubject = ConnectionAiMemorySubject.includeYourself;
  var _generatingImage = false;
  String? _previewAiImageUrl;
  FumbleLocation? _mapLocation;
  String? _mapQueryResolvedFor;

  @override
  void initState() {
    super.initState();
    _voice = ref.read(voiceMemoryServiceProvider);
    _note.addListener(_onEdited);
    _name.addListener(_onEdited);
    _location.addListener(_onEdited);
  }

  @override
  void dispose() {
    _note.removeListener(_onEdited);
    _name.removeListener(_onEdited);
    _location.removeListener(_onEdited);
    unawaited(_voice?.stop());
    _note.dispose();
    _name.dispose();
    _location.dispose();
    _aiPrompt.dispose();
    super.dispose();
  }

  void _onEdited() {
    if (!mounted || _seedingControllers) return;
    setState(() {});
    // Keep the preview pin in sync while the user edits the address.
    if (_editingLocation) {
      _resolveMapForCurrentLocation();
    }
  }

  void _ensureSeeded(HalfFumble half) {
    _seedingControllers = true;
    try {
      if (!_initializedNote) {
        _note.text = half.personalNote?.trim() ?? '';
        _initializedNote = true;
      }
      if (!_nameSeeded) {
        _name.text = half.name;
        _nameSeeded = true;
      }
      if (!_locationSeeded) {
        final place = half.meetingLocation?.trim() ?? '';
        if (place.isNotEmpty) {
          _location.text = place;
        }
        _locationSeeded = true;
      }
    } finally {
      _seedingControllers = false;
    }
    _resolveMapForCurrentLocation();
  }

  void _resolveMapForCurrentLocation() {
    final place = _location.text.trim();
    if (place.isEmpty || place == AppConstant.enterFumbleLocation) {
      if (_mapLocation != null || _mapQueryResolvedFor != null) {
        _mapQueryResolvedFor = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _mapLocation = null);
        });
      }
      return;
    }
    if (_mapQueryResolvedFor == place) return;
    _mapQueryResolvedFor = place;
    unawaited(() async {
      final loc = await FumbleLocationService.fromAddress(place);
      if (!mounted || _location.text.trim() != place) return;
      setState(() => _mapLocation = loc);
    }());
  }

  Future<void> _toggleVoiceMemory() async {
    final voice = _voice;
    if (voice == null || _voiceStarting) return;
    if (voice.isListening) {
      setState(() => _listening = false);
      await voice.stop();
      if (!mounted) return;
      setState(() => _listening = voice.isListening);
      return;
    }
    setState(() => _voiceStarting = true);
    final listening = await FumblePreviewActions.toggleVoiceMemory(
      context: context,
      ref: ref,
      noteController: _note,
      onChanged: () {
        if (!mounted) return;
        setState(() {
          _listening = voice.isListening;
          if (!voice.isListening) _voiceStarting = false;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _listening = listening;
      _voiceStarting = false;
    });
  }

  Future<bool> _checkMemoryBeforeSave() async {
    final note = _note.text.trim();
    if (note.isEmpty) return true;
    if (!await NetworkGuard.ensureOnline()) return false;
    setState(() => _validatingMemory = true);
    try {
      final result =
          await ref.read(fumbleMemoryValidationServiceProvider).validate(note);
      if (!mounted) return false;
      setState(() {
        _validatingMemory = false;
        _memoryCheck = FumbleMemoryCheck(
          memory: note,
          place: result.place,
          insideOutside: result.insideOutside,
          firstTime: result.firstTime,
          occasion: result.occasion,
          context: result.context,
        );
      });
      if (!_memoryCheck!.complete) {
        showAppToast(AppConstant.memoryNotSaved, isError: true);
        return false;
      }
      return true;
    } on FumbleMemoryValidationException catch (e) {
      if (!mounted) return false;
      setState(() => _validatingMemory = false);
      showAppToast(e.message, isError: true);
      return false;
    }
  }

  Future<void> _onSave(HalfFumble half) async {
    if (_saving || _validatingMemory) return;
    final ready = await _checkMemoryBeforeSave();
    if (!ready || !mounted) return;
    if (!await NetworkGuard.ensureOnline()) return;
    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(halfFumbleRepositoryProvider).updateDetails(
            ownerUid: uid,
            halfFumbleId: half.id,
            personalNote: _note.text,
            meetingLocation: _location.text,
            name: _name.text,
            meetingDate: _editedMoment,
            invitationId: half.invitationId,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editingLocation = false;
      });
      showAppToast(
        _note.text.trim().isEmpty
            ? AppConstant.savedPermanentlyWithFumble
            : AppConstant.memorySavedSuccess,
      );
      ref.invalidate(halfFumblesProvider);
    } on HalfFumbleException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(e.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  /// Persist meeting place from the location editor (SAVE ADDRESS).
  Future<void> _saveLocation(HalfFumble half) async {
    if (_saving) return;
    final place = _location.text.trim();
    if (place.isEmpty || place == AppConstant.enterFumbleLocation) {
      showAppToast(AppConstant.enterFumbleLocation, isError: true);
      return;
    }
    if (!await NetworkGuard.ensureOnline()) return;
    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (uid == null) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      await ref.read(halfFumbleRepositoryProvider).updateDetails(
            ownerUid: uid,
            halfFumbleId: half.id,
            personalNote: _note.text,
            meetingLocation: place,
            name: _name.text,
            meetingDate: _editedMoment,
            invitationId: half.invitationId,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editingLocation = false;
        _locationSeeded = true;
      });
      _resolveMapForCurrentLocation();
      showAppToast(AppConstant.addressSaved);
      ref.invalidate(halfFumblesProvider);
    } on HalfFumbleException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(e.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  Future<void> _sendInvite(HalfFumble half) async {
    if (_sendingInvite || !half.status.canResend) return;
    if (!await NetworkGuard.ensureOnline()) return;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile == null) return;
    setState(() => _sendingInvite = true);
    try {
      final shared = await ref
          .read(halfFumbleRepositoryProvider)
          .resendInvitation(inviter: profile, halfFumble: half);
      if (!mounted) return;
      await HalfFumbleInviteShare.present(
        context: context,
        invitedEmail: shared.invitedEmail,
        storeUrl: shared.storeUrl,
        phone: half.phone,
        whatsApp: half.whatsApp,
      );
      if (!mounted) return;
      showAppToast(AppConstant.halfFumbleInviteShared);
    } on HalfFumbleException catch (e) {
      showAppToast(e.message, isError: true);
    } catch (_) {
      showAppToast(AppConstant.somethingWrong, isError: true);
    } finally {
      if (mounted) setState(() => _sendingInvite = false);
    }
  }

  Future<void> _generateAiImage(HalfFumble half) async {
    if (_generatingImage || _saving) return;
    if (!await NetworkGuard.ensureOnline()) return;
    final memory = _note.text.trim();
    final memoryIssue = AiPromptValidator.validate(memory);
    if (memoryIssue != null) {
      showAppToast(
        memoryIssue == AiPromptIssue.tooShort
            ? AppConstant.aiImageGenerateNeedMemory
            : AppConstant.aiPromptNeedMeaningful,
        isError: true,
      );
      setState(() => _aiTab = ConnectionAiTab.record);
      return;
    }

    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (uid == null) return;

    // Persist memory/location first — server reads personalNote from Firestore.
    final noteDirty = memory != (half.personalNote?.trim() ?? '');
    final savedPlace = half.meetingLocation?.trim() ?? '';
    final currentPlace = _location.text.trim();
    final placeDirty = currentPlace != savedPlace &&
        currentPlace != AppConstant.enterFumbleLocation;
    if (noteDirty || placeDirty) {
      try {
        await ref.read(halfFumbleRepositoryProvider).updateDetails(
              ownerUid: uid,
              halfFumbleId: half.id,
              personalNote: _note.text,
              meetingLocation: _location.text,
              name: _name.text,
              meetingDate: _editedMoment,
              invitationId: half.invitationId,
            );
      } on HalfFumbleException catch (e) {
        if (!mounted) return;
        showAppToast(e.message, isError: true);
        return;
      } catch (_) {
        if (!mounted) return;
        showAppToast(AppConstant.somethingWrong, isError: true);
        return;
      }
    }

    final imageService = ref.read(halfFumbleAiImageServiceProvider);
    setState(() {
      _generatingImage = true;
      _aiTab = ConnectionAiTab.generation;
    });
    try {
      final mode =
          _memorySubject == ConnectionAiMemorySubject.locationOnly
              ? 'scene'
              : 'self';
      // Backend auto-locks; finishing after navigate-away still saves.
      final result = await imageService.generate(
        halfFumbleId: half.id,
        mode: mode,
      );
      if (!mounted) return;
      final imageUrl = result.imageUrl?.trim() ?? '';
      setState(() {
        _previewAiImageUrl = imageUrl.isEmpty ? null : imageUrl;
        _generatingImage = false;
      });
      showAppToast(AppConstant.halfFumbleAiImageLockedToast);
      ref.invalidate(currentUserProfileProvider);
      ref.invalidate(halfFumblesProvider);
      if (imageUrl.isNotEmpty) {
        await showAiImageFullView(context: context, imageUrl: imageUrl);
      }
    } on AiImageMemoryException catch (e) {
      if (!mounted) return;
      setState(() => _generatingImage = false);
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[HalfFumbleAiImage] unexpected: $e\n$st');
      if (!mounted) return;
      setState(() => _generatingImage = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  Future<void> _editMoment(DateTime current) async {
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) => _pickerTheme(context, child),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: _pickerTheme(context, child),
        );
      },
    );
    if (time == null || !mounted) return;
    setState(() {
      _editedMoment = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Widget _pickerTheme(BuildContext context, Widget? child) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: const ColorScheme.dark(
          primary: AppColors.primary,
          onPrimary: AppColors.onPrimary,
          surface: AppColors.surfaceElevated,
          onSurface: AppColors.textPrimary,
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
  }

  Future<bool> _confirmLeaveWhileGenerating() async {
    var confirmed = false;
    await SettingActions.showConfirmSheet(
      context: context,
      title: AppConstant.aiGenerationLeaveTitle,
      description: AppConstant.aiGenerationLeaveBody,
      primaryCta: AppConstant.aiGenerationLeaveCta,
      destructive: false,
      onPrimaryTap: () => confirmed = true,
    );
    return confirmed;
  }

  Future<void> _onBack() async {
    if (_saving || _sendingInvite) return;
    if (_generatingImage) {
      final leave = await _confirmLeaveWhileGenerating();
      if (!leave || !mounted) return;
    }
    pop();
  }

  @override
  Widget build(BuildContext context) {
    final halfAsync = ref.watch(halfFumblesProvider);
    final aiCoins =
        ref.watch(currentUserProfileProvider).valueOrNull?.aiCoins ?? 0;

    return PopScope(
      canPop: !_saving && !_validatingMemory && !_sendingInvite && !_generatingImage,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onBack();
      },
      child: BaseScreenWidget(
      builder: (context) => ScaffoldContent(
        appBar: AppAppBar(
          title: AppConstant.brand,
          brandTitle: true,
          showBack: true,
          onBack: (_saving || _sendingInvite)
              ? null
              : () => unawaited(_onBack()),
          actions: [
            AiCoinsBadge(count: aiCoins),
          ],
        ),
        body: halfAsync.when(
          loading: () => const AppLoader(),
          error: (e, _) =>
              AppErrorState(onRetry: () => ref.invalidate(halfFumblesProvider)),
          data: (halfFumbles) {
            HalfFumble? match;
            for (final h in halfFumbles) {
              if (h.id == widget.halfFumbleId) {
                match = h;
                break;
              }
            }
            if (match == null) {
              return Center(
                child: AppConstant.connectionsEmptyTitle.toText(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                ),
              );
            }
            final half = match;
            _ensureSeeded(half);

            final noteDirty =
                _note.text.trim() != (half.personalNote?.trim() ?? '');
            final savedPlace = half.meetingLocation?.trim() ?? '';
            final currentPlace = _location.text.trim();
            final placeDirty =
                currentPlace != savedPlace &&
                currentPlace != AppConstant.enterFumbleLocation;
            final currentName = _name.text.trim();
            final nameDirty =
                currentName.isNotEmpty && currentName != half.name.trim();
            final editedMoment = _editedMoment;
            final savedMoment = half.meetingDate ?? half.createdAt;
            final momentDirty = editedMoment != null &&
                !_sameMinute(editedMoment, savedMoment);
            final dirty = noteDirty || placeDirty || nameDirty || momentDirty;
            final shownName = currentName.isNotEmpty ? currentName : half.name;
            final displayName = _firstName(shownName);
            final statusLabel =
                AppConstant.halfFumbled(displayName).toUpperCase();
            final moment = editedMoment ?? savedMoment;
            final dateLabel = DateFormat('d MMMM yyyy').format(moment);
            final timeLabel = DateFormat('HH:mm').format(moment);
            final hasLocation = _location.text.trim().isNotEmpty;
            final locationLabel = hasLocation
                ? _location.text.trim()
                : AppConstant.enterFumbleLocation;
            final whatsAppRaw = half.whatsApp.trim().isNotEmpty
                ? half.whatsApp.trim()
                : half.phone.trim();
            final hasWhatsApp = whatsAppRaw.isNotEmpty;
            final phoneRaw =
                half.phone.trim().isNotEmpty ? half.phone.trim() : null;
            final phoneDisplay = PhoneCountryField.formatDisplay(phoneRaw);
            final phone = phoneDisplay.isEmpty ? null : phoneDisplay;
            final aiImageUrl = _previewAiImageUrl ?? half.aiImageUrl;
            final heroUrl = aiImageUrl?.trim() ?? '';
            final busy = _saving || _generatingImage || _validatingMemory;
            final canGenerateImage = _note.text.trim().isNotEmpty ||
                (hasLocation &&
                    _location.text.trim() != AppConstant.enterFumbleLocation);

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  8.height,
                  if (heroUrl.isNotEmpty) ...[
                    ConnectionAiHeroImage(
                      imageUrl: heroUrl,
                      onTap: () => showAiImageFullView(
                        context: context,
                        imageUrl: heroUrl,
                      ),
                    ),
                    16.height,
                  ],
                  ProfileCardHeader(
                    name: shownName,
                    eyebrow: statusLabel,
                    // Base44: text-xs tracking-[.2em], h-24 avatar, text-3xl font-black
                    eyebrowFontSize: 12,
                    eyebrowLetterSpacing: 2.4,
                    avatarSize: 96,
                    nameFontSize: 30,
                    nameFontWeight: AppStyle.w900,
                    photoUrl: half.photoUrl,
                    bio: null,
                    phone: phone,
                    hideBioWhenEmpty: true,
                    showEmail: false,
                    showNameEditIcon: false,
                    showInlineWhatsAppIcon: false,
                    editingName: _editingName,
                    nameController: _name,
                    onNameTap: busy
                        ? null
                        : () => setState(() => _editingName = true),
                    onNameTapOutside: () =>
                        setState(() => _editingName = false),
                    showWhatsAppIcon: hasWhatsApp,
                    emptyPhoneLabel: 'No phone number',
                    topSpacing: 0,
                    onCall: () => ConnectionDetailActions.call(phoneRaw),
                    onText: () => ConnectionDetailActions.text(phoneRaw),
                    onWhatsApp: hasWhatsApp
                        ? () => ConnectionDetailActions.whatsApp(whatsAppRaw)
                        : null,
                  ),
                  if (half.status.canResend) ...[
                    12.height,
                    _SendFumbleInviteButton(
                      isLoading: _sendingInvite,
                      onPressed: busy ? null : () => _sendInvite(half),
                    ),
                  ],
                  24.height,
                  if (_editingLocation)
                    _HalfMomentLocationEditor(
                      dateLabel: dateLabel,
                      timeLabel: timeLabel,
                      controller: _location,
                      mapLocation: _mapLocation,
                      enabled: !busy,
                      saving: _saving,
                      onSave: () => _saveLocation(half),
                      onCancel: () {
                        // Restore last saved place if they cancel mid-edit.
                        final saved = half.meetingLocation?.trim() ?? '';
                        setState(() {
                          _location.text = saved;
                          _editingLocation = false;
                        });
                        _resolveMapForCurrentLocation();
                      },
                    )
                  else
                    FumblePreviewMomentCard(
                      dateLabel: dateLabel,
                      timeLabel: timeLabel,
                      locationLabel: locationLabel,
                      locationPlaceholder: !hasLocation,
                      mapLocation: _mapLocation,
                      mapQuery: hasLocation ? _location.text.trim() : null,
                      locationEditAsText: true,
                      showDateEditIcon: false,
                      onDateTap: busy ? null : () => _editMoment(moment),
                      onLocationTap: busy
                          ? null
                          : () {
                              setState(() => _editingLocation = true);
                              _resolveMapForCurrentLocation();
                            },
                    ),
                  16.height,
                  ConnectionAiGroupCard(
                    tab: _aiTab,
                    onTabChanged: (tab) => setState(() => _aiTab = tab),
                    noteController: _note,
                    promptController: _aiPrompt,
                    isListening: _listening,
                    noteEnabled: !busy && !_listening,
                    aiImageUrl: aiImageUrl,
                    showVideoTab: false,
                    showWhosInMemory: true,
                    memorySubject: _memorySubject,
                    onMemorySubjectChanged: (subject) =>
                        setState(() => _memorySubject = subject),
                    canGenerateImage: canGenerateImage,
                    isGeneratingImage: _generatingImage,
                    imageLocked: half.hasLockedAiImage ||
                        (_previewAiImageUrl?.trim().isNotEmpty ?? false),
                    canSaveMemory: dirty && !busy,
                    memorySaved: !dirty && _note.text.trim().isNotEmpty,
                    memoryCheck: _memoryCheck,
                    isValidatingMemory: _validatingMemory,
                    isVoiceStarting: _voiceStarting,
                    onSaveMemoryTap:
                        dirty && !busy ? () => _onSave(half) : null,
                    onRecordTap:
                        busy || _voiceStarting ? null : _toggleVoiceMemory,
                    onGenerateTap:
                        busy ? null : () => _generateAiImage(half),
                    onEditTap: () =>
                        setState(() => _aiTab = ConnectionAiTab.record),
                  ),
                  40.height,
                ],
              ),
            );
          },
        ),
      ),
    ),
    );
  }
}

bool _sameMinute(DateTime a, DateTime b) {
  return a.year == b.year &&
      a.month == b.month &&
      a.day == b.day &&
      a.hour == b.hour &&
      a.minute == b.minute;
}

String _firstName(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return name;
  return parts.first;
}

class _SendFumbleInviteButton extends StatelessWidget {
  const _SendFumbleInviteButton({
    required this.onPressed,
    this.isLoading = false,
  });

  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    // Base44: mt-3 inline-flex gap-2 rounded-full bg-[#D9A52A]
    // px-6 py-2.5 text-sm font-bold uppercase tracking-[.1em] text-black
    final enabled = onPressed != null && !isLoading;
    const labelColor = Color(0xFF000000);
    return Center(
      child: Material(
        color: enabled ? AppColors.primaryMuted : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(AppStyle.radiusPill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: labelColor,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        AppIcons.send,
                        size: 16,
                        color: enabled ? labelColor : AppColors.textDisabled,
                      ),
                      8.width,
                      AppConstant.sendFumbleInvite.toText(
                        color: enabled ? labelColor : AppColors.textDisabled,
                        fontSize: 14,
                        fontWeight: AppStyle.w700,
                        letterSpacing: 1.4,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Half Fumble location edit — matches Base44: field + SAVE ADDRESS + map.
class _HalfMomentLocationEditor extends StatelessWidget {
  const _HalfMomentLocationEditor({
    required this.dateLabel,
    required this.timeLabel,
    required this.controller,
    required this.mapLocation,
    required this.enabled,
    required this.saving,
    required this.onSave,
    required this.onCancel,
  });

  final String dateLabel;
  final String timeLabel;
  final TextEditingController controller;
  final FumbleLocation? mapLocation;
  final bool enabled;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final query = controller.text.trim();
    final hasQuery =
        query.isNotEmpty && query != AppConstant.enterFumbleLocation;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppConstant.theMomentLabel.toText(
            color: AppColors.primary,
            fontSize: 12,
            fontWeight: AppStyle.w600,
            letterSpacing: 2.4,
          ),
          2.height,
          dateLabel.toText(
            fontSize: 16,
            fontWeight: AppStyle.w600,
            color: AppColors.textPrimary,
            maxLine: 1,
            overflow: TextOverflow.ellipsis,
          ),
          4.height,
          timeLabel.toText(
            fontSize: 14,
            fontWeight: AppStyle.w500,
            color: AppColors.textSecondary,
          ),
          10.height,
          const Divider(height: 1, thickness: 1, color: AppColors.border),
          14.height,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.background.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.primaryMuted.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    AppIcons.location,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ),
                8.width,
                Expanded(
                  child: TextField(
                    controller: controller,
                    enabled: enabled && !saving,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 3,
                    cursorColor: AppColors.primary,
                    onSubmitted: (_) {
                      if (enabled && !saving) onSave();
                    },
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: AppStyle.w500,
                      color: AppColors.textSecondary,
                      fontFamily: AppStyle.fontFamily,
                      fontFamilyFallback: AppStyle.fontFamilyFallback,
                      height: 1.35,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: AppConstant.enterFumbleLocation,
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: AppColors.textDisabled,
                        fontFamily: AppStyle.fontFamily,
                        fontFamilyFallback: AppStyle.fontFamilyFallback,
                      ),
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          12.height,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: enabled && !saving ? onSave : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryMuted,
                disabledForegroundColor:
                    AppColors.textDisabled.withValues(alpha: 0.6),
                side: BorderSide(
                  color: AppColors.primaryMuted.withValues(alpha: 0.70),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primaryMuted,
                      ),
                    )
                  : AppConstant.saveAddress.toText(
                      color: AppColors.primaryMuted,
                      fontSize: 13,
                      fontWeight: AppStyle.w700,
                      letterSpacing: 1.0,
                      textAlign: TextAlign.center,
                    ),
            ),
          ),
          8.height,
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: saving ? null : onCancel,
              child: AppConstant.cancel.toText(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: AppStyle.w600,
              ),
            ),
          ),
          if (mapLocation != null) ...[
            4.height,
            FumbleMomentMap(location: mapLocation!),
          ] else if (hasQuery) ...[
            10.height,
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppStyle.radiusMd),
                border: Border.all(
                  color: AppColors.textPrimary.withValues(alpha: 0.10),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: AppConstant.openInMaps.toText(
                      color: AppColors.primaryMuted,
                      fontSize: 12,
                      fontWeight: AppStyle.w600,
                    ),
                  ),
                  Icon(
                    Icons.open_in_new,
                    size: 14,
                    color: AppColors.primaryMuted,
                  ),
                ],
              )
                  .onPress(() => FumbleMomentMap.openQuery(query))
                  .paddingSymmetric(horizontal: 16, vertical: 10),
            ),
          ],
        ],
      ),
    );
  }
}
