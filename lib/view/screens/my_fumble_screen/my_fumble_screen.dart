import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:fumble/core/navigation/app_nav_index.dart';
import 'package:fumble/core/navigation/navigator_keys.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/user_profile.dart';
import 'package:fumble/services/ai/ai_image_memory_service.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/services/speech/voice_template_service.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/ai_prompt_validator.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/ai_coins_badge.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/make_my_picture_ai_panel.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/my_fumble_edit_card.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/my_fumble_identity_card.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/my_fumble_voice_card.dart';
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

class MyFumbleScreen extends ConsumerWidget {
  const MyFumbleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(currentUserProfileProvider);

    return BaseScreenWidget(
      builder: (context) => ScaffoldContent(
        appBar: AppAppBar(
          title: AppConstant.brand,
          brandTitle: true,
          leading: IconButton(
            icon: const Icon(AppIcons.settings, color: AppColors.textTertiary),
            onPressed: () => ProfileActions.openSettingsGuarded(context, ref),
          ),
          actions: [
            AiCoinsBadge(
              count: profileAsync.valueOrNull?.aiCoins ?? 0,
            ),
          ],
        ),
        body: profileAsync.when(
          loading: () => const AppLoader(),
          error: (e, _) => AppErrorState(
            onRetry: () => ProfileActions.retryLoad(ref),
          ),
          data: (profile) {
            if (profile == null) {
              return Center(
                child: AppConstant.completeProfile.toText(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                ),
              );
            }
            return _ProfileBody(profile: profile);
          },
        ),
      ),
    );
  }
}

class _ProfileBody extends ConsumerStatefulWidget {
  const _ProfileBody({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends ConsumerState<_ProfileBody> with RouteAware {
  late final TextEditingController _name;
  late final TextEditingController _bio;
  late final TextEditingController _phone;
  late final TextEditingController _whatsApp;
  final _phoneFieldKey = GlobalKey<PhoneCountryFieldState>();
  final _whatsAppFieldKey = GlobalKey<PhoneCountryFieldState>();
  late String _phoneDialCode;
  late String _phoneCountryCode;
  late String _whatsAppDialCode;
  late String _whatsAppCountryCode;
  var _voicePhase = VoiceTemplatePhase.idle;
  var _voiceElapsed = 0;
  var _savingVoice = false;
  File? _reviewFile;
  Timer? _voiceTimer;
  late final VoiceTemplateService _voiceService;
  final _aiPicturePrompt = TextEditingController();
  var _aiPictureOpen = false;
  var _makingAiPicture = false;
  var _guardingNavLeave = false;
  /// When set, the next leave to this tab index is an already-confirmed leave.
  int? _confirmedLeaveIndex;

  @override
  void initState() {
    super.initState();
    _voiceService = ref.read(voiceTemplateServiceProvider);
    _bindControllers(widget.profile);
    if (widget.profile.voiceCloneReady) {
      _voicePhase = VoiceTemplatePhase.ready;
    }
  }

  @override
  void didUpdateWidget(covariant _ProfileBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.phone != widget.profile.phone) {
      _syncPhoneFromProfile(widget.profile);
    }
    if (oldWidget.profile.whatsApp != widget.profile.whatsApp) {
      _syncWhatsAppFromProfile(widget.profile);
    }
    if (!oldWidget.profile.voiceCloneReady &&
        widget.profile.voiceCloneReady &&
        _voicePhase == VoiceTemplatePhase.idle) {
      _voicePhase = VoiceTemplatePhase.ready;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _voiceTimer?.cancel();
    unawaited(_voiceService.cancelRecording());
    unawaited(_voiceService.stopPlayback());
    _name.dispose();
    _bio.dispose();
    _phone.dispose();
    _whatsApp.dispose();
    _aiPicturePrompt.dispose();
    super.dispose();
  }

  @override
  void didPushNext() => _discardDraft();

  @override
  void didPopNext() => _discardDraft();

  void _bindControllers(UserProfile profile) {
    _name = TextEditingController(text: profile.name);
    _bio = TextEditingController(text: profile.bio ?? '');
    _whatsApp = TextEditingController();
    _phone = TextEditingController();
    _syncPhoneFromProfile(profile);
    _syncWhatsAppFromProfile(profile);
  }

  void _syncPhoneFromProfile(UserProfile profile) {
    final parsed = PhoneCountryField.parseStored(profile.phone);
    _phoneDialCode = parsed.dialCode;
    _phoneCountryCode = parsed.countryCode;
    _phone.text = PhoneCountryField.formatNationalGrouped(
      digits: parsed.national,
      dialCode: parsed.dialCode,
    );
    _phoneFieldKey.currentState?.applyCountry(
      countryCode: parsed.countryCode,
      dialCode: parsed.dialCode,
    );
  }

  void _syncWhatsAppFromProfile(UserProfile profile) {
    final parsed = PhoneCountryField.parseStored(profile.whatsApp);
    _whatsAppDialCode = parsed.dialCode;
    _whatsAppCountryCode = parsed.countryCode;
    _whatsApp.text = PhoneCountryField.formatNationalGrouped(
      digits: parsed.national,
      dialCode: parsed.dialCode,
    );
    _whatsAppFieldKey.currentState?.applyCountry(
      countryCode: parsed.countryCode,
      dialCode: parsed.dialCode,
    );
  }

  String _fullPhone() {
    final national = _phone.text.trim();
    if (national.isEmpty) return '';
    return _phoneFieldKey.currentState?.fullNumber ??
        PhoneCountryField.formatFull(
          dialCode: _phoneDialCode,
          national: national,
        );
  }

  String _fullWhatsApp() {
    final national = _whatsApp.text.trim();
    if (national.isEmpty) return '';
    return _whatsAppFieldKey.currentState?.fullNumber ??
        PhoneCountryField.formatFull(
          dialCode: _whatsAppDialCode,
          national: national,
        );
  }

  void _applyProfile(UserProfile profile) {
    _name.text = profile.name;
    _bio.text = profile.bio ?? '';
    _syncPhoneFromProfile(profile);
    _syncWhatsAppFromProfile(profile);
  }

  void _discardDraft() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _applyProfile(widget.profile);
    ProfileActions.resetEdit(ref);
    if (!_makingAiPicture) {
      _aiPictureOpen = false;
      _aiPicturePrompt.clear();
    }
    setState(() {});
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

  void _openAiPicturePanel() {
    final photo = widget.profile.photoUrl?.trim() ?? '';
    final hasHttpPhoto =
        photo.startsWith('http://') || photo.startsWith('https://');
    if (!hasHttpPhoto) {
      showAppToast(AppConstant.makeMyPictureNeedPhoto, isError: true);
      return;
    }
    setState(() => _aiPictureOpen = true);
  }

  void _closeAiPicturePanel() {
    if (_makingAiPicture) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _aiPictureOpen = false;
      _aiPicturePrompt.clear();
    });
  }

  Future<void> _generateAiPicture() async {
    if (_makingAiPicture) return;
    if (!await NetworkGuard.ensureOnline()) return;

    final photo = widget.profile.photoUrl?.trim() ?? '';
    final hasHttpPhoto =
        photo.startsWith('http://') || photo.startsWith('https://');
    if (!hasHttpPhoto) {
      showAppToast(AppConstant.makeMyPictureNeedPhoto, isError: true);
      return;
    }

    final prompt = _aiPicturePrompt.text.trim();
    final issue = AiPromptValidator.validate(prompt);
    if (issue != null) {
      showAppToast(
        issue == AiPromptIssue.tooShort
            ? AppConstant.aiPromptNeedMeaningful
            : AppConstant.aiPromptNeedMeaningful,
        isError: true,
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _makingAiPicture = true);
    ref.read(makeMyPictureInFlightProvider.notifier).state = true;

    try {
      await ref.read(makeMyPictureAiServiceProvider).generate(prompt: prompt);
      ref.read(makeMyPictureInFlightProvider.notifier).state = false;
      if (!mounted) return;
      ProfileActions.resetEdit(ref);
      setState(() {
        _makingAiPicture = false;
        _aiPictureOpen = false;
        _aiPicturePrompt.clear();
      });
      showAppToast(AppConstant.makeMyPictureApplied);
      // Stream updates photoUrl + coins; force a refresh for badge/latency.
      ref.invalidate(currentUserProfileProvider);
    } on AiImageMemoryException catch (e) {
      ref.read(makeMyPictureInFlightProvider.notifier).state = false;
      if (!mounted) return;
      setState(() => _makingAiPicture = false);
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[MakeMyPictureAi] unexpected: $e\n$st');
      ref.read(makeMyPictureInFlightProvider.notifier).state = false;
      if (!mounted) return;
      setState(() => _makingAiPicture = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  bool get _textChanged {
    final profile = widget.profile;
    final savedPhone = (profile.phone ?? '').trim();
    final savedWhatsApp = (profile.whatsApp ?? '').trim();
    return _name.text.trim() != profile.name.trim() ||
        _bio.text.trim() != (profile.bio ?? '').trim() ||
        _fullWhatsApp() != savedWhatsApp ||
        _fullPhone() != savedPhone;
  }

  Future<void> _save() async {
    if (!await NetworkGuard.ensureOnline()) return;
    final profile = widget.profile;
    final ok = await ProfileActions.save(
      ref: ref,
      profile: profile,
      name: _name.text,
      bio: _bio.text,
      aboutMe: profile.aboutMe ?? '',
      location: profile.location ?? '',
      phone: _fullPhone(),
      nationalPhone: _phone.text,
      whatsApp: _fullWhatsApp(),
      nationalWhatsApp: _whatsApp.text,
    );
    if (!mounted || !ok) return;
    setState(() {});
  }

  Future<void> _startVoiceRecording() async {
    if (_savingVoice) return;
    try {
      await _voiceService.stopPlayback();
      await _voiceService.startRecording();
      if (!mounted) return;
      setState(() {
        _voicePhase = VoiceTemplatePhase.recording;
        _voiceElapsed = 0;
        _reviewFile = null;
        _savingVoice = false;
      });
      _voiceTimer?.cancel();
      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
        if (!mounted || _voicePhase != VoiceTemplatePhase.recording) {
          timer.cancel();
          return;
        }
        final next = _voiceElapsed + 1;
        setState(() => _voiceElapsed = next);
        if (next >= VoiceTemplateService.maxSeconds) {
          timer.cancel();
          await _stopVoiceRecording();
        }
      });
    } on VoiceTemplateException catch (e) {
      if (!mounted) return;
      final permanentlyDenied =
          await Permission.microphone.isPermanentlyDenied;
      if (permanentlyDenied && mounted) {
        await ProfileActions.showMicPermissionSettings(context);
      } else {
        showAppToast(e.message, isError: true);
      }
    } catch (_) {
      if (!mounted) return;
      showAppToast(AppConstant.voiceRecordFailed, isError: true);
    }
  }

  Future<void> _stopVoiceRecording() async {
    _voiceTimer?.cancel();
    try {
      final file = await _voiceService.stopRecording();
      if (!mounted) return;
      // Let VoiceAudioPlayer load once — avoid double setFilePath races.
      setState(() {
        _reviewFile = file;
        _voicePhase = VoiceTemplatePhase.review;
      });
    } on VoiceTemplateException catch (e) {
      if (!mounted) return;
      setState(() {
        _voicePhase = widget.profile.voiceCloneReady
            ? VoiceTemplatePhase.ready
            : VoiceTemplatePhase.idle;
        _reviewFile = null;
      });
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[Voice] stop capture failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _voicePhase = widget.profile.voiceCloneReady
            ? VoiceTemplatePhase.ready
            : VoiceTemplatePhase.idle;
        _reviewFile = null;
      });
      showAppToast(AppConstant.voiceRecordFailed, isError: true);
    }
  }

  Future<void> _saveVoiceRecording() async {
    final file = _reviewFile;
    if (file == null || _savingVoice) return;
    if (!await NetworkGuard.ensureOnline()) return;

    setState(() => _savingVoice = true);
    try {
      await _voiceService.stopPlayback();
      showAppToast(AppConstant.voiceUploading);
      final sampleUrl = await _voiceService.uploadSample(file);
      if (!mounted) return;
      showAppToast(AppConstant.voiceCloning);
      final clone = await _voiceService.cloneUploadedSample(
        voiceSampleUrl: sampleUrl,
      );
      if (!mounted) return;
      await ProfileActions.applyVoiceCloneResult(
        ref: ref,
        voiceSampleUrl: clone.voiceSampleUrl ?? sampleUrl,
        voiceCloneId: clone.voiceCloneId,
        klingVoiceId: clone.klingVoiceId,
        voicePreviewUrl: clone.voicePreviewUrl,
      );
      if (!mounted) return;
      setState(() {
        _savingVoice = false;
        _voicePhase = VoiceTemplatePhase.ready;
        _reviewFile = null;
      });
    } on VoiceTemplateException catch (e) {
      if (!mounted) return;
      setState(() => _savingVoice = false);
      showAppToast(
        e.message.isNotEmpty ? e.message : AppConstant.voiceSaveFailed,
        isError: true,
      );
    } catch (e, st) {
      debugPrint('[Voice] save failed: $e\n$st');
      if (!mounted) return;
      setState(() => _savingVoice = false);
      showAppToast(AppConstant.voiceSaveFailed, isError: true);
    }
  }

  Future<void> _onReRecordVoice() async {
    if (_savingVoice) return;
    await _voiceService.stopPlayback();
    if (!mounted) return;
    setState(() {
      _reviewFile = null;
      _voiceElapsed = 0;
      _voicePhase = VoiceTemplatePhase.idle;
    });
    await _startVoiceRecording();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(bottomNavProvider, (previous, next) {
      final wasMine = previous?.index == AppNavIndex.myfumble;
      final isMine = next.index == AppNavIndex.myfumble;
      if (wasMine && !isMine) {
        if (_confirmedLeaveIndex == next.index) {
          _confirmedLeaveIndex = null;
          _discardDraft();
          return;
        }
        if (_makingAiPicture && !_guardingNavLeave) {
          _guardingNavLeave = true;
          final leaveIndex = next.index;
          // Revert immediately; confirm asynchronously, then leave if allowed.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(bottomNavProvider.notifier).setIndex(AppNavIndex.myfumble);
            unawaited(() async {
              final leave = await _confirmLeaveWhileGenerating();
              if (!mounted) {
                _guardingNavLeave = false;
                return;
              }
              if (leave) {
                _confirmedLeaveIndex = leaveIndex;
                _discardDraft();
                ref.read(bottomNavProvider.notifier).setIndex(leaveIndex);
              }
              _guardingNavLeave = false;
            }());
          });
          return;
        }
        _discardDraft();
      } else if (!wasMine && isMine) {
        _discardDraft();
      }
    });

    final profile = widget.profile;
    final edit = ref.watch(profileNotifierProvider);
    final photoChanged =
        edit.localPhoto != null || edit.avatarAsset != null || edit.removePhoto;
    final canSave = _textChanged || photoChanged;
    final displayPhone =
        _fullPhone().isNotEmpty ? _fullPhone() : profile.phone;
    final displayName =
        _name.text.trim().isEmpty ? profile.name : _name.text.trim();
    final firstName = displayName.trim().split(RegExp(r'\s+')).first;
    final aiBusy = _makingAiPicture ||
        ref.watch(makeMyPictureInFlightProvider);

    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: HitTestBehavior.opaque,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: AppConstant.yourIdentity.toText(
                color: AppColors.primary,
                fontSize: 12,
                fontWeight: AppStyle.w600,
                letterSpacing: 1.4,
                textAlign: TextAlign.center,
              ),
            ),
            6.height,
            Center(
              child: AppConstant.myFumbleTitle.toText(
                fontSize: 28,
                fontWeight: AppStyle.w700,
                color: AppColors.textPrimary,
                textAlign: TextAlign.center,
              ),
            ),
            if (profile.email.trim().isNotEmpty) ...[
              6.height,
              Center(
                child: AppConstant.signedInAs(profile.email).toText(
                  fontSize: 13,
                  fontWeight: AppStyle.w400,
                  color: AppColors.textSecondary,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            20.height,
            MyFumbleIdentityCard(
              name: displayName,
              bio: _bio.text,
              phone: displayPhone,
              photoUrl: edit.displayPhotoUrl(profile),
              localFile: edit.localPhoto,
              avatarAsset: edit.avatarAsset,
              onCameraTap: aiBusy
                  ? null
                  : () => ProfileActions.showPhotoSheet(
                        context: context,
                        ref: ref,
                      ),
              onAiTap: aiBusy
                  ? null
                  : () {
                      if (_aiPictureOpen) {
                        _closeAiPicturePanel();
                      } else {
                        _openAiPicturePanel();
                      }
                    },
              aiPanel: _aiPictureOpen
                  ? MakeMyPictureAiPanel(
                      controller: _aiPicturePrompt,
                      isGenerating: _makingAiPicture,
                      onCancel: _closeAiPicturePanel,
                      onGenerate: _generateAiPicture,
                    )
                  : null,
            ),
            16.height,
            MyFumbleVoiceCard(
              firstName: firstName,
              phase: profile.voiceCloneReady &&
                      _voicePhase == VoiceTemplatePhase.idle
                  ? VoiceTemplatePhase.ready
                  : _voicePhase,
              elapsedSeconds: _voiceElapsed,
              service: _voiceService,
              reviewFile: _reviewFile,
              previewUrl: profile.voicePreviewUrl ?? profile.voiceSampleUrl,
              isSaving: _savingVoice,
              onRecordTap: _startVoiceRecording,
              onStopTap: _stopVoiceRecording,
              onSaveTap: _saveVoiceRecording,
              onReRecordTap: _onReRecordVoice,
            ),
            20.height,
            MyFumbleEditCard(
              nameController: _name,
              phoneController: _phone,
              phoneFieldKey: _phoneFieldKey,
              phoneDialCode: _phoneDialCode,
              phoneCountryCode: _phoneCountryCode,
              whatsAppController: _whatsApp,
              whatsAppFieldKey: _whatsAppFieldKey,
              whatsAppDialCode: _whatsAppDialCode,
              whatsAppCountryCode: _whatsAppCountryCode,
              bioController: _bio,
              onPhoneChanged: (_) => setState(() {}),
              onPhoneCountryChanged: () {
                final state = _phoneFieldKey.currentState;
                if (state != null) {
                  _phoneDialCode = state.dialCode;
                }
                setState(() {});
              },
              onWhatsAppChanged: (_) => setState(() {}),
              onWhatsAppCountryChanged: () {
                final state = _whatsAppFieldKey.currentState;
                if (state != null) {
                  _whatsAppDialCode = state.dialCode;
                }
                setState(() {});
              },
              onChanged: () => setState(() {}),
              onSave: canSave && !edit.isSaving ? _save : null,
              isSaving: edit.isSaving,
            ),
          ],
        ),
      ),
    );
  }
}
