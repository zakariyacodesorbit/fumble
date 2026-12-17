import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/connection.dart';
import 'package:fumble/services/ai/ai_image_memory_service.dart';
import 'package:fumble/services/ai/fumble_memory_validation_service.dart';
import 'package:fumble/services/ai/ai_video_memory_service.dart';
import 'package:fumble/services/network/connection_manager.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/services/speech/voice_memory_service.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/ai_prompt_validator.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_actions.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_ai_group_card.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_ai_hero_image.dart';
import 'package:fumble/view/screens/connections_screen/components/connection_detail_actions.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_actions.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_moment_card.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/ai_coins_badge.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/profile_actions.dart';
import 'package:fumble/view/screens/setting_screen/components/setting_actions.dart';
import 'package:fumble/view/widgets/base/base_screen_widget.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/app_error_state.dart';
import 'package:fumble/view/widgets/feedback/app_loader.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/inputs/phone_country_field.dart';
import 'package:fumble/view/widgets/layout/app_app_bar.dart';
import 'package:fumble/view/widgets/maps/fumble_location_picker.dart';
import 'package:fumble/view/widgets/media/ai_image_full_view.dart';
import 'package:fumble/view/widgets/profile/profile_card.dart';

class ConnectionDetailScreen extends ConsumerStatefulWidget {
  const ConnectionDetailScreen({
    super.key,
    required this.peerUid,
    this.fromScanPreview = false,
  });

  final String peerUid;

  /// When true (post-QR scan), back cancels the fumble session and we seed
  /// scanner meeting place + offer add-to-contacts like the old preview.
  final bool fromScanPreview;

  @override
  ConsumerState<ConnectionDetailScreen> createState() =>
      _ConnectionDetailScreenState();
}

class _ConnectionDetailScreenState
    extends ConsumerState<ConnectionDetailScreen> {
  final _note = TextEditingController();
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _aiPrompt = TextEditingController();
  StreamSubscription<bool>? _connectivitySub;
  VoiceMemoryService? _voice;
  var _extrasRequestId = 0;
  var _initializedNote = false;
  var _nameSeeded = false;
  var _locationSeeded = false;
  var _seedingControllers = false;
  var _saving = false;
  var _validatingMemory = false;
  FumbleMemoryCheck? _memoryCheck;
  var _editingName = false;
  DateTime? _editedMoment;
  var _listening = false;
  var _voiceStarting = false;
  var _aiTab = ConnectionAiTab.record;
  var _lockingImage = false;
  String? _previewAiImageUrl;
  String? _previewAiVideoUrl;

  @override
  void initState() {
    super.initState();
    _voice = ref.read(voiceMemoryServiceProvider);
    final inFlight = ref.read(aiMemoryInFlightProvider);
    if (inFlight.isVideoGenerating(widget.peerUid)) {
      _aiTab = ConnectionAiTab.video;
    } else if (inFlight.isImageGenerating(widget.peerUid)) {
      _aiTab = ConnectionAiTab.generation;
    }
    _note.addListener(_onNoteEdited);
    _name.addListener(_onNoteEdited);
    _location.addListener(_onNoteEdited);
    _connectivitySub = ConnectionManager().connectionStream.listen((online) {
      if (!mounted || !online) return;
      unawaited(_loadPublicExtras());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadPublicExtras());
      if (widget.fromScanPreview) {
        unawaited(_seedScanMeetingPlace());
      }
    });
  }

  Future<void> _seedScanMeetingPlace() async {
    if (_locationSeeded || !mounted) return;
    final codes = ref.read(fumbleCodeRepositoryProvider);
    final resolved = await FumblePreviewActions.resolveMeetingPlaceForPreview(
      peerUid: widget.peerUid,
      codes: codes,
    );
    if (!mounted || _locationSeeded) return;
    final place = resolved.label?.trim() ?? '';
    if (place.isEmpty) return;
    setState(() {
      _location.text = place;
      _locationSeeded = true;
    });
  }

  bool _isImageGenerating() =>
      ref.read(aiMemoryInFlightProvider).isImageGenerating(widget.peerUid);

  bool _isVideoGenerating() =>
      ref.read(aiMemoryInFlightProvider).isVideoGenerating(widget.peerUid);

  bool get _aiBusy =>
      _isImageGenerating() || _isVideoGenerating() || _lockingImage;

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
    if (_saving) return;
    if (_aiBusy) {
      final leave = await _confirmLeaveWhileGenerating();
      if (!leave || !mounted) return;
    }
    if (widget.fromScanPreview) {
      FumblePreviewActions.cancel(ref);
      return;
    }
    pop();
  }

  @override
  void dispose() {
    _extrasRequestId++;
    _connectivitySub?.cancel();
    _note.removeListener(_onNoteEdited);
    _name.removeListener(_onNoteEdited);
    _location.removeListener(_onNoteEdited);
    unawaited(_voice?.stop());
    _note.dispose();
    _name.dispose();
    _location.dispose();
    _aiPrompt.dispose();
    super.dispose();
  }

  void _onNoteEdited() {
    if (!mounted || _seedingControllers) return;
    setState(() {});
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

  Future<void> _loadPublicExtras() async {
    if (!mounted) return;
    final requestId = ++_extrasRequestId;
    final extras = await ConnectionDetailActions.loadPublicExtras(
      ref: ref,
      peerUid: widget.peerUid,
    );
    if (!mounted || requestId != _extrasRequestId) return;
    if (extras == null || _locationSeeded) return;
    // Only fill an empty field — never overwrite a typed place.
    if (_location.text.trim().isNotEmpty) {
      _locationSeeded = true;
      return;
    }
    final place = extras.location?.trim() ?? '';
    if (place.isEmpty) {
      _locationSeeded = true;
      return;
    }
    setState(() {
      _location.text = place;
      _locationSeeded = true;
    });
  }

  void _ensureSeeded(Connection connection) {
    _seedingControllers = true;
    try {
      if (!_initializedNote) {
        _note.text = connection.note?.trim() ?? '';
        _initializedNote = true;
      }
      if (!_nameSeeded) {
        _name.text = connection.name;
        _nameSeeded = true;
      }
      // Match Half Fumble: claim seed once so late sync/extras never wipe edits.
      if (!_locationSeeded) {
        final place = connection.fumblePlace?.trim() ?? '';
        if (place.isNotEmpty) {
          _location.text = place;
        }
        _locationSeeded = true;
      }
    } finally {
      _seedingControllers = false;
    }
  }

  Future<bool> _checkMemoryBeforeSave() async {
    final note = _note.text.trim();
    if (note.isEmpty) return true;
    if (!await NetworkGuard.ensureOnline()) return false;
    setState(() => _validatingMemory = true);
    try {
      final result = await ref
          .read(fumbleMemoryValidationServiceProvider)
          .validate(note);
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

  Future<void> _pickMeetingPlace(Connection connection) async {
    if (_saving) return;
    final picked = await FumbleLocationPicker.show(
      context,
      initial: connection.fumbleLocation,
    );
    if (picked == null || !mounted) return;
    final address = picked.address?.trim();
    final hasAddress = address != null && address.isNotEmpty;
    setState(() {
      _location.text = hasAddress ? address : '';
      _saving = true;
    });
    final ok = await ConnectionDetailActions.saveNote(
      ref: ref,
      connection: connection,
      note: connection.note ?? '',
      fumblePlace: hasAddress ? address : null,
      clearFumblePlace: !hasAddress,
      fumbleLocation: picked.location,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) showAppToast(AppConstant.addressSaved);
  }

  Future<void> _onSaveNote(Connection connection) async {
    if (_saving || _validatingMemory) return;
    final ready = await _checkMemoryBeforeSave();
    if (!ready || !mounted) return;
    setState(() => _saving = true);
    final ok = await ConnectionDetailActions.saveNote(
      ref: ref,
      connection: connection,
      note: _note.text,
      fumblePlace: _location.text,
      name: _name.text,
      fumbledAt: _editedMoment,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        _editingName = false;
      }
    });
    if (ok) {
      showAppToast(
        _note.text.trim().isEmpty
            ? AppConstant.savedPermanentlyWithFumble
            : AppConstant.memorySavedSuccess,
      );
    }
  }

  Future<void> _generateAiVideo(Connection connection) async {
    if (_isVideoGenerating() || _isImageGenerating() || _lockingImage) return;
    if (!await NetworkGuard.ensureOnline()) return;
    final memory = _note.text.trim();
    final memoryIssue = AiPromptValidator.validate(memory);
    if (memoryIssue != null) {
      showAppToast(
        memoryIssue == AiPromptIssue.tooShort
            ? AppConstant.aiVideoGenerateNeedMemory
            : AppConstant.aiPromptNeedMeaningful,
        isError: true,
      );
      setState(() => _aiTab = ConnectionAiTab.record);
      return;
    }
    final lockedImage =
        (_previewAiImageUrl ?? connection.aiImageUrl)?.trim() ?? '';
    if (lockedImage.isEmpty && !connection.hasLockedAiImage) {
      showAppToast(AppConstant.aiVideoNeedLockedImage, isError: true);
      setState(() => _aiTab = ConnectionAiTab.generation);
      return;
    }

    final videoService = ref.read(aiVideoMemoryServiceProvider);
    final connections = ref.read(connectionRepositoryProvider);
    final ownerUid = ref.read(authServiceProvider).currentUser?.uid;
    final inFlight = ref.read(aiMemoryInFlightProvider.notifier);
    final peerUid = connection.peerUid;
    inFlight.markVideo(peerUid);
    setState(() => _aiTab = ConnectionAiTab.video);
    try {
      final result = await videoService.generate(peerUid: peerUid);

      final videoUrl = result.videoUrl?.trim() ?? '';
      final generationId = result.generationId.trim();
      if (ownerUid != null &&
          ownerUid.isNotEmpty &&
          videoUrl.isNotEmpty &&
          generationId.isNotEmpty) {
        await connections.applyLockedAiVideo(
          ownerUid: ownerUid,
          peerUid: peerUid,
          videoUrl: videoUrl,
          generationId: generationId,
          storagePath: result.storagePath,
        );
      }

      if (!mounted) return;
      setState(() {
        _previewAiVideoUrl = videoUrl.isEmpty ? null : videoUrl;
      });
      showAppToast(AppConstant.aiVideoLockedToast);
      ref.invalidate(currentUserProfileProvider);
      ref.refreshConnectionsLists();
    } on AiVideoMemoryException catch (e) {
      debugPrint('[AiVideoMemory] UI generate error toast="${e.message}"');
      if (!mounted) return;
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[AiVideoMemory] UI generate unexpected: $e\n$st');
      if (!mounted) return;
      showAppToast(AppConstant.somethingWrong, isError: true);
    } finally {
      inFlight.clearVideo(peerUid);
    }
  }

  Future<void> _generateAiImage(Connection connection) async {
    if (_isImageGenerating() || _lockingImage) return;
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
    final localCoins = ref
        .read(currentUserProfileProvider)
        .valueOrNull
        ?.aiCoins;
    debugPrint(
      '[AiImageMemory] UI generate tap '
      'peerUid=${connection.peerUid} localAiCoins=$localCoins '
      'memoryLen=${memory.length}',
    );
    // Capture providers before awaits so we can finish lock/local apply
    // even if the user navigates away mid-generation.
    final imageService = ref.read(aiImageMemoryServiceProvider);
    final connections = ref.read(connectionRepositoryProvider);
    final ownerUid = ref.read(authServiceProvider).currentUser?.uid;
    final inFlight = ref.read(aiMemoryInFlightProvider.notifier);
    final peerUid = connection.peerUid;
    inFlight.markImage(peerUid);
    setState(() {
      _lockingImage = false;
      _aiTab = ConnectionAiTab.generation;
    });
    try {
      final result = await imageService.generate(
        peerUid: peerUid,
        extraHint: _aiPrompt.text,
      );

      final generationId = result.generationId.trim();
      var imageUrl = result.imageUrl?.trim() ?? '';
      var storagePath = result.storagePath;
      var lockedId = generationId;

      if (mounted) {
        setState(() {
          _previewAiImageUrl = imageUrl.isEmpty ? null : imageUrl;
          _aiTab = ConnectionAiTab.generation;
          _lockingImage = generationId.isNotEmpty && !result.locked;
        });
      }

      // Backend usually auto-locks; still call lock for older deploys /
      // idempotent refresh, and always write local SQLite.
      if (generationId.isNotEmpty) {
        if (!result.locked) {
          final locked = await imageService.lock(
            peerUid: peerUid,
            generationId: generationId,
          );
          imageUrl = locked.imageUrl.trim().isNotEmpty
              ? locked.imageUrl.trim()
              : imageUrl;
          storagePath = locked.storagePath ?? storagePath;
          lockedId = locked.generationId;
        }

        if (ownerUid != null && ownerUid.isNotEmpty && imageUrl.isNotEmpty) {
          await connections.applyLockedAiImage(
            ownerUid: ownerUid,
            peerUid: peerUid,
            imageUrl: imageUrl,
            generationId: lockedId,
            storagePath: storagePath,
          );
        }
      }

      if (!mounted) {
        // Backend already locked the image; sync picks it up on reopen.
        return;
      }

      setState(() {
        _previewAiImageUrl = imageUrl.isEmpty ? null : imageUrl;
        _lockingImage = false;
      });
      if (imageUrl.isNotEmpty) {
        showAppToast(AppConstant.aiImageLockedToast);
      }
      ref.invalidate(currentUserProfileProvider);
      ref.refreshConnectionsLists();
      if (imageUrl.isNotEmpty) {
        await showAiImageFullView(context: context, imageUrl: imageUrl);
      }
    } on AiImageMemoryException catch (e) {
      debugPrint('[AiImageMemory] UI generate error toast="${e.message}"');
      if (!mounted) return;
      setState(() => _lockingImage = false);
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[AiImageMemory] UI generate unexpected: $e\n$st');
      if (!mounted) return;
      setState(() => _lockingImage = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    } finally {
      inFlight.clearImage(peerUid);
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

  @override
  Widget build(BuildContext context) {
    final connectionsAsync = ref.watch(connectionsProvider);
    final aiCoins =
        ref.watch(currentUserProfileProvider).valueOrNull?.aiCoins ?? 0;
    final generatingImage = ref.watch(
      aiMemoryInFlightProvider.select(
        (s) => s.isImageGenerating(widget.peerUid),
      ),
    );
    final generatingVideo = ref.watch(
      aiMemoryInFlightProvider.select(
        (s) => s.isVideoGenerating(widget.peerUid),
      ),
    );
    final aiBusy = generatingImage || generatingVideo || _lockingImage;

    return PopScope(
      canPop: !_saving && !_validatingMemory && !aiBusy,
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
            onBack: _saving ? null : () => unawaited(_onBack()),
            actions: [
              AiCoinsBadge(
                count: aiCoins,
                padding: EdgeInsets.zero,
                onTap: ProfileActions.showAiImageComingSoon,
              ),
              connectionsAsync.maybeWhen(
                data: (connections) {
                  Connection? match;
                  for (final c in connections) {
                    if (c.peerUid == widget.peerUid) {
                      match = c;
                      break;
                    }
                  }
                  if (match == null) return const SizedBox.shrink();
                  final connection = match;
                  return Transform.translate(
                    offset: const Offset(-12, 0),
                    child: IconButton(
                      icon: const Icon(
                        AppIcons.more,
                        color: AppColors.textSecondary,
                      ),
                      padding: const EdgeInsets.only(right: 0),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 40,
                      ),
                      onPressed: _saving
                          ? null
                          : () => ConnectionActions.showActionsSheet(
                              context: context,
                              ref: ref,
                              connection: connection,
                              popDetailOnSuccess: true,
                            ),
                    ),
                  );
                },
                orElse: () => const SizedBox.shrink(),
              ),
            ],
          ),
          body: connectionsAsync.when(
            loading: () => const AppLoader(),
            error: (e, _) => AppErrorState(
              onRetry: () => ref.invalidate(connectionsProvider),
            ),
            data: (connections) {
              Connection? match;
              for (final c in connections) {
                if (c.peerUid == widget.peerUid) {
                  match = c;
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
              final connection = match;
              _ensureSeeded(connection);

              final noteDirty =
                  _note.text.trim() != (connection.note?.trim() ?? '');
              final savedPlace = connection.fumblePlace?.trim() ?? '';
              final currentPlace = _location.text.trim();
              final placeDirty =
                  currentPlace != savedPlace &&
                  currentPlace != AppConstant.enterFumbleLocation;
              final currentName = _name.text.trim();
              final nameDirty =
                  currentName.isNotEmpty &&
                  currentName != connection.name.trim();
              final editedMoment = _editedMoment;
              final momentDirty =
                  editedMoment != null &&
                  !_sameMinute(editedMoment, connection.fumbledAt);
              final dirty = noteDirty || placeDirty || nameDirty || momentDirty;
              final shownName = currentName.isNotEmpty
                  ? currentName
                  : connection.name;
              final displayName = _firstName(shownName);
              final ownerUid =
                  ref.read(authServiceProvider).currentUser?.uid ?? '';
              final youInitiated = connection.youInitiated(ownerUid);
              final fumbleLabel = youInitiated
                  ? AppConstant.youFumbled(displayName)
                  : AppConstant.fumbledYou(displayName);
              final moment = editedMoment ?? connection.fumbledAt;
              final dateLabel = DateFormat('d MMMM yyyy').format(moment);
              final timeLabel = DateFormat('HH:mm').format(moment);
              final placeText = _location.text.trim();
              final pin = connection.fumbleLocation;
              final hasLocation = placeText.isNotEmpty || pin != null;
              final locationLabel = placeText.isNotEmpty
                  ? placeText
                  : (pin != null
                        ? AppConstant.pinnedLocation
                        : AppConstant.enterFumbleLocation);
              final whatsAppNumber = connection.visibleWhatsApp?.trim();
              final showWhatsApp =
                  whatsAppNumber != null && whatsAppNumber.isNotEmpty;
              final phoneDisplay = PhoneCountryField.formatDisplay(
                connection.visiblePhone,
              );
              final heroUrl =
                  (_previewAiImageUrl ?? connection.aiImageUrl)?.trim() ?? '';

              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        children: [
                          22.height,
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
                            eyebrow: fumbleLabel.toUpperCase(),
                            // Base44: text-xs tracking-[.2em], h-24 avatar, text-3xl font-black
                            eyebrowFontSize: 12,
                            eyebrowLetterSpacing: 2.4,
                            avatarSize: 96,
                            nameFontSize: 30,
                            nameFontWeight: AppStyle.w900,
                            photoUrl: connection.photoUrl,
                            bio: connection.bio,
                            phone: phoneDisplay.isEmpty ? null : phoneDisplay,
                            hideBioWhenEmpty: true,
                            showEmail: false,
                            showNameEditIcon: false,
                            showInlineWhatsAppIcon: false,
                            editingName: _editingName,
                            nameController: _name,
                            onNameTap: _saving
                                ? null
                                : () => setState(() => _editingName = true),
                            onNameTapOutside: () =>
                                setState(() => _editingName = false),
                            showWhatsAppIcon: showWhatsApp,
                            emptyPhoneLabel: 'No phone number',
                            topSpacing: 0,
                            onCall: () => ConnectionDetailActions.call(
                              connection.visiblePhone,
                            ),
                            onText: () => ConnectionDetailActions.text(
                              connection.visiblePhone,
                            ),
                            onWhatsApp: showWhatsApp
                                ? () => ConnectionDetailActions.whatsApp(
                                    whatsAppNumber,
                                  )
                                : null,
                          ),
                          24.height,
                          FumblePreviewMomentCard(
                            dateLabel: dateLabel,
                            timeLabel: timeLabel,
                            locationLabel: locationLabel,
                            locationPlaceholder: !hasLocation,
                            mapLocation: pin,
                            mapQuery: pin == null && placeText.isNotEmpty
                                ? placeText
                                : null,
                            locationEditAsText: true,
                            showDateEditIcon: false,
                            onLocationTap: _saving
                                ? null
                                : () => _pickMeetingPlace(connection),
                            onDateTap: _saving
                                ? null
                                : () => _editMoment(moment),
                          ),
                          16.height,
                          ConnectionAiGroupCard(
                            tab: _aiTab,
                            onTabChanged: (tab) => setState(() => _aiTab = tab),
                            noteController: _note,
                            promptController: _aiPrompt,
                            isListening: _listening,
                            noteEnabled:
                                !_saving &&
                                !_validatingMemory &&
                                !_listening &&
                                !generatingImage &&
                                !generatingVideo &&
                                !_lockingImage,
                            aiImageUrl:
                                _previewAiImageUrl ?? connection.aiImageUrl,
                            aiVideoUrl:
                                _previewAiVideoUrl ?? connection.aiVideoUrl,
                            isGeneratingImage: generatingImage,
                            isGeneratingVideo: generatingVideo,
                            isLockingImage: _lockingImage,
                            imageLocked: connection.hasLockedAiImage,
                            canSaveMemory:
                                dirty && !_saving && !_validatingMemory,
                            memorySaved: !dirty && _note.text.trim().isNotEmpty,
                            memoryCheck: _memoryCheck,
                            isValidatingMemory: _validatingMemory,
                            isVoiceStarting: _voiceStarting,
                            onSaveMemoryTap:
                                dirty && !_saving && !_validatingMemory
                                ? () => _onSaveNote(connection)
                                : null,
                            onRecordTap:
                                _saving ||
                                    _voiceStarting ||
                                    generatingImage ||
                                    generatingVideo ||
                                    _lockingImage
                                ? null
                                : _toggleVoiceMemory,
                            onGenerateTap:
                                _saving || _lockingImage || generatingVideo
                                ? null
                                : () => _generateAiImage(connection),
                            onRegenerateVideoTap:
                                _saving ||
                                    generatingImage ||
                                    _lockingImage ||
                                    generatingVideo
                                ? null
                                : () => _generateAiVideo(connection),
                            onEditTap: () =>
                                setState(() => _aiTab = ConnectionAiTab.record),
                          ),
                          40.height,
                        ],
                      ),
                    ),
                  ),
                ],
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
