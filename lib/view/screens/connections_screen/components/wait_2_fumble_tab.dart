import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import 'package:fumble/core/navigation/app_routes.dart';
import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/wait2_creation.dart';
import 'package:fumble/data/models/wait2_preset.dart';
import 'package:fumble/data/models/wait2_preset_share.dart';
import 'package:fumble/services/ai/wait_2_ai_image_service.dart';
import 'package:fumble/services/network/connection_manager.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/services/storage/wait2_media_service.dart';
import 'package:fumble/services/ai/wait2_story_validation_service.dart';
import 'package:fumble/state/controllers/paginated_presets_controller.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/components/ai_image_generating_overlay.dart';
import 'package:fumble/view/screens/connections_screen/wait2_preset_detail_screen.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_actions.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/feedback/preset_grid_skeleton.dart';
import 'package:fumble/view/widgets/media/ai_image_full_view.dart';
import 'package:fumble/view/widgets/media/ai_test_video_player.dart';
import 'package:fumble/view/widgets/media/memory_mic_button.dart';

enum _Wait2Mode { makeYourOwn, presetVideos }

enum _MediaSource { fromGallery, generateWithAi }

/// Wait 2 Fumble tab — Make your own (live AI) + Preset videos.
class Wait2FumbleTab extends ConsumerStatefulWidget {
  const Wait2FumbleTab({super.key});

  @override
  ConsumerState<Wait2FumbleTab> createState() => _Wait2FumbleTabState();
}

class _Wait2FumbleTabState extends ConsumerState<Wait2FumbleTab> {
  final _prompt = TextEditingController();
  late final PageController _resultPageController;
  var _mode = _Wait2Mode.makeYourOwn;
  var _mediaSource = _MediaSource.generateWithAi;
  var _resultIndex = 0;
  var _generating = false;
  var _uploading = false;
  var _listening = false;
  var _voiceStarting = false;
  var _checkingStory = false;
  Wait2StoryCheck? _storyCheck;

  /// Local picks before upload (refs for AI image, sources for gallery video).
  final List<XFile> _pickedImages = [];

  @override
  void initState() {
    super.initState();
    _resultPageController = PageController();
    _prompt.addListener(_onPromptChanged);
  }

  void _onPromptChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _prompt.removeListener(_onPromptChanged);
    _prompt.dispose();
    _resultPageController.dispose();
    super.dispose();
  }

  int get _wordCount {
    final parts = _prompt.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    return parts.length;
  }

  void _onPromptEdited(String value) {
    final words = value
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length <= AppConstant.wait2MaxWords) return;
    final limited = words.take(AppConstant.wait2MaxWords).join(' ');
    _prompt.value = TextEditingValue(
      text: limited,
      selection: TextSelection.collapsed(offset: limited.length),
    );
  }

  Future<void> _toggleVoice() async {
    if (_voiceStarting) return;
    final voice = ref.read(voiceMemoryServiceProvider);
    if (voice.isListening) {
      setState(() => _listening = false);
      await voice.stop();
      if (!mounted) return;
      setState(() => _listening = voice.isListening);
      return;
    }
    setState(() => _voiceStarting = true);
    final active = await FumblePreviewActions.toggleVoiceMemory(
      context: context,
      ref: ref,
      noteController: _prompt,
      onChanged: () {
        _onPromptEdited(_prompt.text);
        if (!mounted) return;
        setState(() {
          _listening = voice.isListening;
          if (!voice.isListening) _voiceStarting = false;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _listening = active;
      _voiceStarting = false;
    });
  }

  Future<void> _addImages() async {
    if (_generating || _uploading) return;
    final remaining = Wait2MediaService.maxImages - _pickedImages.length;
    if (remaining <= 0) {
      showAppToast(AppConstant.wait2TooManyImages, isError: true);
      return;
    }
    final media = ref.read(wait2MediaServiceProvider);
    final picked = await media.pickImages(limit: remaining);
    if (picked.isEmpty || !mounted) return;
    setState(() => _pickedImages.addAll(picked));
  }

  void _removePickedAt(int index) {
    if (index < 0 || index >= _pickedImages.length) return;
    setState(() => _pickedImages.removeAt(index));
  }

  Future<void> _onGenerate() async {
    if (_generating || _uploading || _checkingStory) return;
    if (!await NetworkGuard.ensureOnline()) return;
    final prompt = _prompt.text.trim();
    if (prompt.isEmpty) {
      showAppToast(AppConstant.wait2NeedPrompt, isError: true);
      return;
    }
    if (_wordCount > AppConstant.wait2MaxWords) {
      showAppToast(AppConstant.wait2PromptTooLong, isError: true);
      return;
    }

    final useAiImage = _mediaSource == _MediaSource.generateWithAi;
    if (_pickedImages.isEmpty) {
      var hasProfile = false;
      try {
        final profile = await ref.read(currentUserProfileProvider.future);
        hasProfile = profile?.photoUrl?.trim().isNotEmpty == true;
      } catch (_) {
        hasProfile =
            ref.read(currentUserProfileProvider).valueOrNull?.photoUrl
                ?.trim()
                .isNotEmpty ==
            true;
      }
      if (!mounted) return;
      if (!hasProfile) {
        showAppToast(AppConstant.wait2NeedReferenceOrProfile, isError: true);
        return;
      }
    }

    setState(() => _checkingStory = true);
    late final Wait2StoryCheck story;
    try {
      story = await ref
          .read(wait2StoryValidationServiceProvider)
          .validate(prompt);
    } on Wait2StoryValidationException catch (e) {
      if (mounted) {
        setState(() => _checkingStory = false);
        showAppToast(e.message, isError: true);
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _checkingStory = false);
        showAppToast(AppConstant.somethingWrong, isError: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _storyCheck = story;
      _checkingStory = false;
    });
    if (!story.complete || story.story != prompt) {
      showAppToast(AppConstant.wait2NeedCompleteStory, isError: true);
      return;
    }

    setState(() {
      _generating = true;
      _uploading = _pickedImages.isNotEmpty;
    });

    try {
      var uploadedUrls = <String>[];
      if (_pickedImages.isNotEmpty) {
        final draftId = const Uuid().v4();
        uploadedUrls = await ref
            .read(wait2MediaServiceProvider)
            .uploadInputs(
              creationId: draftId,
              files: List<XFile>.from(_pickedImages),
            );
      }
      if (mounted) setState(() => _uploading = false);

      if (useAiImage) {
        final result = await ref
            .read(wait2AiImageServiceProvider)
            .generate(prompt: prompt, referenceImageUrls: uploadedUrls);
        if (!mounted) return;
        showAppToast(AppConstant.wait2ImageReady);
        if (result.outputImageUrl != null) {
          // preview via stream after invalidate below
        }
      } else {
        final result = await ref
            .read(wait2AiVideoServiceProvider)
            .generate(prompt: prompt, sourceMediaUrls: uploadedUrls);
        if (!mounted) return;
        showAppToast(AppConstant.wait2VideoReady);
        debugPrint('[Wait2] video ready ${result.outputVideoUrl}');
      }

      // Dismiss gen overlay first so it never stacks on the video init spinner.
      if (mounted) {
        setState(() {
          _generating = false;
          _uploading = false;
          _pickedImages.clear();
          _resultIndex = 0;
        });
        if (_resultPageController.hasClients) {
          _resultPageController.jumpToPage(0);
        }
      }
      ref.invalidate(currentUserProfileProvider);
      ref.invalidate(wait2CreationsProvider);
    } on Wait2AiException catch (e) {
      if (mounted) showAppToast(e.message, isError: true);
    } on Wait2MediaException catch (e) {
      if (mounted) showAppToast(e.message, isError: true);
    } catch (e) {
      if (mounted) {
        showAppToast(
          useAiImage
              ? AppConstant.wait2ImageFailed
              : AppConstant.wait2VideoFailed,
          isError: true,
        );
      }
    } finally {
      if (mounted && (_generating || _uploading)) {
        setState(() {
          _generating = false;
          _uploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final creationsAsync = ref.watch(wait2CreationsProvider);
    final creations = (creationsAsync.valueOrNull ?? const <Wait2Creation>[])
        .where((c) => !c.isRefundedVideo)
        .toList(growable: false);
    // Survive tab switches: Firestore pending/running jobs keep the loader up
    // even if local `_generating` was reset when this widget rebuilt.
    final remoteRunning =
        creations.where((c) => c.isRunning).toList(growable: false);
    final busy = _generating || _uploading || remoteRunning.isNotEmpty;
    final remoteRunningIsImage =
        remoteRunning.isNotEmpty ? remoteRunning.first.isImage : null;

    final content = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _PillSegmentedControl<_Wait2Mode>(
          leftValue: _Wait2Mode.makeYourOwn,
          rightValue: _Wait2Mode.presetVideos,
          leftLabel: AppConstant.wait2MakeYourOwn,
          rightLabel: AppConstant.wait2PresetVideos,
          selected: _mode,
          onChanged: (mode) {
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() => _mode = mode);
          },
        ),
        16.height,
        if (_mode == _Wait2Mode.makeYourOwn) ...[
          _MakeYourOwnCard(
            promptController: _prompt,
            wordCount: _wordCount,
            mediaSource: _mediaSource,
            isListening: _listening,
            isVoiceStarting: _voiceStarting,
            busy: busy,
            uploading: _uploading,
            generating: _generating,
            checkingStory: _checkingStory,
            storyCheck: _storyCheck,
            onPromptChanged: _onPromptEdited,
            onMediaSourceChanged: (source) => setState(() {
              _mediaSource = source;
              _pickedImages.clear();
            }),
            onAddReference: _addImages,
            onRecordTap: busy || _voiceStarting ? null : _toggleVoice,
            onGenerate: busy ||
                    _listening ||
                    _voiceStarting ||
                    _checkingStory
                ? null
                : _onGenerate,
            pickedImages: _pickedImages,
            onRemovePicked: _removePickedAt,
          ),
          16.height,
          _Wait2CreationsPreview(
            creations: creations,
            pageIndex: _resultIndex,
            pageController: _resultPageController,
            generating: _generating || remoteRunning.isNotEmpty,
            uploading: _uploading,
            isAiImageMode: remoteRunningIsImage ??
                (_mediaSource == _MediaSource.generateWithAi),
            onPageChanged: (index) => setState(() => _resultIndex = index),
            onPrevious: () {
              if (_resultIndex <= 0) return;
              _resultPageController.previousPage(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
              );
            },
            onNext: () {
              if (_resultIndex >= creations.length - 1) return;
              _resultPageController.nextPage(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
              );
            },
          ),
        ] else ...[
          _SharedWithYouSection(
            onShareTap: (share) {
              final presetId = share.presetId.trim();
              if (presetId.isEmpty) {
                showAppToast(
                  AppConstant.wait2PresetUnavailable,
                  isError: true,
                );
                return;
              }
              push(
                AppRoutes.wait2PresetDetail,
                arguments: Wait2PresetDetailArgs(
                  presetId: presetId,
                  sharedByName: share.senderName,
                  sharedVideoUrl: share.outputVideoUrl,
                ),
              );
            },
          ),
          _PresetVideosCard(
            onPresetTap: (preset) => push(
              AppRoutes.wait2PresetDetail,
              arguments: Wait2PresetDetailArgs(presetId: preset.id),
            ),
          ),
        ],
      ],
    );

    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: HitTestBehavior.opaque,
      child: _mode == _Wait2Mode.presetVideos
          ? _withPresetPaging(content)
          : content,
    );
  }

  /// Preset mode only: pull-to-refresh, plus loading the next page when the
  /// user scrolls near the end (the LOAD MORE button stays as a fallback).
  Widget _withPresetPaging(Widget list) {
    final controller = ref.read(wait2PresetsControllerProvider.notifier);
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _refreshPresets,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical &&
              notification.metrics.extentAfter < 240) {
            controller.loadMore();
          }
          return false;
        },
        child: list,
      ),
    );
  }

  Future<void> _refreshPresets() async {
    if (!await NetworkGuard.ensureOnline()) return;
    final ok = await ref
        .read(wait2PresetsControllerProvider.notifier)
        .refresh();
    if (!ok && mounted) {
      showAppToast(AppConstant.presetsRefreshFailed, isError: true);
    }
  }
}

class _SharedWithYouSection extends ConsumerWidget {
  const _SharedWithYouSection({required this.onShareTap});

  final ValueChanged<Wait2PresetShare> onShareTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharesAsync = ref.watch(wait2IncomingPresetSharesProvider);
    final shares = sharesAsync.valueOrNull ?? const <Wait2PresetShare>[];
    if (shares.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: 0.28),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppConstant.wait2SharedWithYou.toText(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: AppStyle.w700,
              letterSpacing: 1.4,
            ),
            6.height,
            AppConstant.wait2SharedWithYouHint.toText(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: AppStyle.w400,
              lineHeight: 1.35,
            ),
            12.height,
            for (var i = 0; i < shares.length; i++) ...[
              if (i > 0) 8.height,
              _SharedPresetTile(
                share: shares[i],
                onTap: () => onShareTap(shares[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SharedPresetTile extends ConsumerWidget {
  const _SharedPresetTile({required this.share, required this.onTap});

  final Wait2PresetShare share;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presetAsync = ref.watch(wait2PresetByIdProvider(share.presetId));
    final preset = presetAsync.valueOrNull;
    final title = preset?.title ??
        (share.presetTitle?.trim().isNotEmpty == true
            ? share.presetTitle!
            : share.presetId);
    final imageUrl = preset?.displayImageUrl;
    final sender = share.senderName?.trim() ?? '';

    return Material(
      color: AppColors.background.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 56,
                  height: 72,
                  child: (imageUrl == null || imageUrl.isEmpty)
                      ? const ColoredBox(
                          color: AppColors.surfaceElevated,
                          child: Center(
                            child: Icon(
                              AppIcons.videocam,
                              color: AppColors.textTertiary,
                              size: 22,
                            ),
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const ColoredBox(
                            color: AppColors.surfaceElevated,
                          ),
                        ),
                ),
              ),
              12.width,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title.toText(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: AppStyle.w700,
                      maxLine: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (sender.isNotEmpty) ...[
                      4.height,
                      '${AppConstant.wait2SharedBy} $sender'.toText(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: AppStyle.w400,
                        maxLine: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (preset == null) ...[
                      4.height,
                      AppConstant.wait2PresetUnavailable.toText(
                        color: AppColors.textDisabled,
                        fontSize: 11,
                        fontWeight: AppStyle.w400,
                        maxLine: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MakeYourOwnCard extends StatelessWidget {
  const _MakeYourOwnCard({
    required this.promptController,
    required this.wordCount,
    required this.mediaSource,
    required this.isListening,
    this.isVoiceStarting = false,
    required this.busy,
    required this.uploading,
    required this.generating,
    required this.checkingStory,
    required this.storyCheck,
    required this.onPromptChanged,
    required this.onMediaSourceChanged,
    required this.onAddReference,
    required this.onRecordTap,
    required this.onGenerate,
    required this.pickedImages,
    required this.onRemovePicked,
  });

  final TextEditingController promptController;
  final int wordCount;
  final _MediaSource mediaSource;
  final bool isListening;
  final bool isVoiceStarting;
  final bool busy;
  final bool uploading;
  final bool generating;
  final bool checkingStory;
  final Wait2StoryCheck? storyCheck;
  final ValueChanged<String> onPromptChanged;
  final ValueChanged<_MediaSource> onMediaSourceChanged;
  final VoidCallback onAddReference;
  final VoidCallback? onRecordTap;
  final VoidCallback? onGenerate;
  final List<XFile> pickedImages;
  final ValueChanged<int> onRemovePicked;

  @override
  Widget build(BuildContext context) {
    // Base44: rounded-3xl border border-dashed border-[#C59435]/40 p-5
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(
        color: AppColors.primary.withValues(alpha: 0.40),
        radius: 24,
        strokeWidth: 1.2,
        dashWidth: 4,
        dashGap: 4,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppConstant.whileYouWait2Fumble.toText(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: AppStyle.w700,
              letterSpacing: 1.4,
            ),
            8.height,
            AppConstant.wait2CaptureHint.toText(
              color: AppColors.textSecondary,
              fontSize: 14,
              fontWeight: AppStyle.w400,
              lineHeight: 1.4,
              maxLine: 5,
            ),
            16.height,
            _TypeItCard(
              promptController: promptController,
              wordCount: wordCount,
              storyCheck: storyCheck,
              onPromptChanged: onPromptChanged,
              onRecordTap: onRecordTap,
              isListening: isListening,
              isVoiceStarting: isVoiceStarting,
              enabled: !busy && !isListening && !isVoiceStarting,
            ),
            16.height,
            _SquareIconButton(
              icon: AppIcons.addPhoto,
              tooltip: AppConstant.wait2AddReferenceImages,
              dashed: true,
              onTap: busy ? () {} : onAddReference,
            ),
            16.height,
            AppConstant.wait2ReferenceGallery.toText(
              color: AppColors.primary,
              fontSize: 11,
              fontWeight: AppStyle.w700,
              letterSpacing: 1.2,
            ),
            8.height,
            _PickedThumbs(
              files: pickedImages,
              onRemove: busy ? null : onRemovePicked,
            ),
            16.height,
            _PillSegmentedControl<_MediaSource>(
              leftValue: _MediaSource.fromGallery,
              rightValue: _MediaSource.generateWithAi,
              leftLabel: AppConstant.wait2FromGallery,
              rightLabel: AppConstant.wait2GenerateWithAi,
              selected: mediaSource,
              onChanged: busy ? (_) {} : onMediaSourceChanged,
              compact: true,
            ),
            12.height,
            _OutlinedActionButton(
              label: isListening || isVoiceStarting
                  ? AppConstant.readingItMemory
                  : checkingStory
                  ? AppConstant.wait2CheckingStory
                  : uploading
                  ? AppConstant.wait2Uploading
                  : generating
                  ? (mediaSource == _MediaSource.generateWithAi
                        ? AppConstant.wait2GeneratingImage
                        : AppConstant.wait2GeneratingVideo)
                  : mediaSource == _MediaSource.generateWithAi
                  ? AppConstant.wait2GenerateImage
                  : AppConstant.generateVideoMemory,
              icon: mediaSource == _MediaSource.generateWithAi
                  ? AppIcons.autoAwesome
                  : AppIcons.videocam,
              onTap: onGenerate,
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeItCard extends StatelessWidget {
  const _TypeItCard({
    required this.promptController,
    required this.wordCount,
    required this.storyCheck,
    required this.onPromptChanged,
    required this.onRecordTap,
    this.isListening = false,
    this.isVoiceStarting = false,
    this.enabled = true,
  });

  final TextEditingController promptController;
  final int wordCount;
  final Wait2StoryCheck? storyCheck;
  final ValueChanged<String> onPromptChanged;
  final VoidCallback? onRecordTap;
  final bool isListening;
  final bool isVoiceStarting;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // Marks update when the text changes, so an old check does not stay green.
    return AnimatedBuilder(
      animation: promptController,
      builder: (context, _) {
        final check = storyCheck;
        final matched =
            check != null && promptController.text.trim() == check.story;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.40),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.primaryMuted.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppConstant.wait2TypeItOrSayIt.toText(
                color: AppColors.primaryMuted,
                fontSize: 10,
                fontWeight: AppStyle.w700,
                letterSpacing: 1.6,
              ),
              4.height,
              AppConstant.wait2ThreeThingsHint.toText(
                color: AppColors.textSecondary,
                fontSize: 11,
                fontWeight: AppStyle.w400,
                lineHeight: 1.4,
                maxLine: 3,
              ),
              8.height,
              // Base44: grid grid-cols-1 gap-1.5 — full-width stacked rows.
              Column(
                children: [
                  _ChecklistRow(
                    label: AppConstant.wait2WhereTheyAre,
                    mark: _storyMark(matched, check?.where),
                  ),
                  const SizedBox(height: 6),
                  _ChecklistRow(
                    label: AppConstant.wait2WhosIncluded,
                    mark: _storyMark(matched, check?.who),
                  ),
                  const SizedBox(height: 6),
                  _ChecklistRow(
                    label: AppConstant.wait2WhatYouAreDoing,
                    mark: _storyMark(matched, check?.what),
                  ),
                ],
              ),
              8.height,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: promptController,
                      enabled: enabled,
                      minLines: 4,
                      maxLines: 6,
                      cursorColor: AppColors.primary,
                      onChanged: onPromptChanged,
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      inputFormatters: [LengthLimitingTextInputFormatter(400)],
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: AppStyle.w400,
                        color: AppColors.textPrimary,
                        fontFamily: AppStyle.fontFamily,
                        fontFamilyFallback: AppStyle.fontFamilyFallback,
                        height: 1.4,
                      ),
                      decoration: InputDecoration(
                        hintText: AppConstant.wait2PromptHint,
                        hintStyle: TextStyle(
                          fontSize: 14,
                          fontWeight: AppStyle.w400,
                          color: AppColors.textDisabled,
                          fontFamily: AppStyle.fontFamily,
                          fontFamilyFallback: AppStyle.fontFamilyFallback,
                          height: 1.4,
                        ),
                        filled: true,
                        fillColor: AppColors.background.withValues(alpha: 0.40),
                        contentPadding: const EdgeInsets.all(12),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppColors.primary.withValues(alpha: 0.20),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppColors.primary.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ),
                  ),
                  8.width,
                  MemoryMicButton(
                    isListening: isListening,
                    isStarting: isVoiceStarting,
                    onTap: (isListening || enabled) ? onRecordTap : null,
                  ),
                ],
              ),
              4.height,
              Align(
                alignment: Alignment.centerRight,
                child: AppConstant.wait2WordCount(wordCount).toText(
                  color: wordCount > AppConstant.wait2MaxWords
                      ? AppColors.error
                      : AppColors.textSecondary.withValues(alpha: 0.70),
                  fontSize: 10,
                  fontWeight: AppStyle.w400,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _StoryMark { waiting, passed, missed }

_StoryMark _storyMark(bool matched, bool? value) {
  if (!matched || value == null) return _StoryMark.waiting;
  return value ? _StoryMark.passed : _StoryMark.missed;
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({required this.label, required this.mark});

  final String label;
  final _StoryMark mark;

  @override
  Widget build(BuildContext context) {
    final passed = mark == _StoryMark.passed;
    final missed = mark == _StoryMark.missed;
    final border = passed
        ? const Color(0xFF10B981).withValues(alpha: 0.60)
        : missed
        ? AppColors.error.withValues(alpha: 0.70)
        : AppColors.textPrimary.withValues(alpha: 0.15);
    final bg = passed
        ? const Color(0xFF10B981).withValues(alpha: 0.10)
        : missed
        ? AppColors.error.withValues(alpha: 0.12)
        : AppColors.clear;
    final iconColor = passed
        ? const Color(0xFF34D399)
        : missed
        ? AppColors.error
        : AppColors.textPrimary.withValues(alpha: 0.20);
    final labelColor = passed || missed
        ? AppColors.textPrimary
        : AppColors.textSecondary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            missed ? Icons.close_rounded : Icons.check_rounded,
            size: 12,
            color: iconColor,
          ),
          6.width,
          Expanded(
            child: label.toText(
              color: labelColor,
              fontSize: 10,
              fontWeight: AppStyle.w600,
              letterSpacing: 0.6,
              maxLine: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PickedThumbs extends StatelessWidget {
  const _PickedThumbs({required this.files, this.onRemove});

  final List<XFile> files;
  final ValueChanged<int>? onRemove;

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return AppConstant.wait2AddPhotosHint.toText(
        color: AppColors.textDisabled,
        fontSize: 12,
        fontWeight: AppStyle.w400,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < files.length; i++)
          Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.file(
                    File(files[i].path),
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: -6,
                  right: -6,
                  child: GestureDetector(
                    onTap: () => onRemove!(i),
                    child: Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: AppColors.primaryMuted,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.dashed = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final child = Material(
      color: AppColors.clear,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: CustomPaint(
          foregroundPainter: dashed
              ? _DashedBorderPainter(
                  color: AppColors.primaryMuted.withValues(alpha: 0.50),
                  radius: 12,
                  strokeWidth: 1.2,
                  dashWidth: 3,
                  dashGap: 3,
                )
              : null,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: dashed
                  ? null
                  : Border.all(
                      color: AppColors.primary.withValues(alpha: 0.40),
                    ),
            ),
            child: Icon(icon, color: AppColors.primaryMuted, size: 16),
          ),
        ),
      ),
    );
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }
}

class _GoldNavArrow extends StatelessWidget {
  const _GoldNavArrow({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.clear,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.primaryMuted, width: 1.4),
          ),
          child: Icon(icon, color: AppColors.primaryMuted, size: 22),
        ),
      ),
    );
  }
}

class _Wait2CreationsPreview extends StatelessWidget {
  const _Wait2CreationsPreview({
    required this.creations,
    required this.pageIndex,
    required this.pageController,
    required this.generating,
    required this.uploading,
    required this.isAiImageMode,
    required this.onPageChanged,
    required this.onPrevious,
    required this.onNext,
  });

  final List<Wait2Creation> creations;
  final int pageIndex;
  final PageController pageController;
  final bool generating;
  final bool uploading;
  final bool isAiImageMode;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final pageCount = creations.length;
    final safeIndex = pageCount == 0 ? 0 : pageIndex.clamp(0, pageCount - 1);
    final current = pageCount == 0 ? null : creations[safeIndex];
    final showArrows = pageCount > 1;
    final showLeft = showArrows && safeIndex > 0;
    final showRight = showArrows && safeIndex < pageCount - 1;
    final busy = generating || uploading;

    // Avoid clipping the whole card — only round/clip the preview surface.
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(23)),
            // Base44: aspect-[9/16] max-h-[26rem] w-full bg-black object-contain
            child: SizedBox(
              width: double.infinity,
              height: AppConstant.wait2PreviewMaxHeight,
              child: ColoredBox(
                color: AppColors.background,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: busy
                          ? AiImageGeneratingOverlay(
                              messages: uploading
                                  ? const [AppConstant.wait2Uploading]
                                  : isAiImageMode
                                  ? AppConstant.aiImageGeneratingMessages
                                  : AppConstant.aiVideoGeneratingMessages,
                              // Video: ring-only — no camera glyph under/inside loader.
                              icon: isAiImageMode
                                  ? AppIcons.autoAwesome
                                  : null,
                            )
                          : pageCount == 0
                          ? Center(
                              child: AppConstant.wait2NoCreationsYet.toText(
                                color: AppColors.textDisabled,
                                fontSize: 13,
                                textAlign: TextAlign.center,
                              ),
                            )
                          : PageView.builder(
                              controller: pageController,
                              itemCount: pageCount,
                              onPageChanged: onPageChanged,
                              itemBuilder: (context, index) {
                                final item = creations[index];
                                final video = item.outputVideoUrl?.trim();
                                final image = item.outputImageUrl?.trim();
                                if (video != null && video.isNotEmpty) {
                                  return AiTestVideoPlayer(
                                    url: video,
                                    aspectRatio: AppConstant.wait2AspectRatio,
                                    fillsParent: true,
                                    fit: BoxFit.contain,
                                    backgroundColor: AppColors.background,
                                    borderRadius: BorderRadius.zero,
                                    showBorder: false,
                                    autoPlay: true,
                                  );
                                }
                                if (image != null && image.isNotEmpty) {
                                  return GestureDetector(
                                    onTap: () => showAiImageFullView(
                                      context: context,
                                      imageUrl: image,
                                    ),
                                    child: ColoredBox(
                                      color: AppColors.background,
                                      child: CachedNetworkImage(
                                        imageUrl: image,
                                        fit: BoxFit.contain,
                                        width: double.infinity,
                                        height: double.infinity,
                                        placeholder: (_, _) => const Center(
                                          child: CircularProgressIndicator(
                                            color: AppColors.primaryMuted,
                                          ),
                                        ),
                                        errorWidget: (_, _, _) => const Icon(
                                          AppIcons.photoLibrary,
                                          color: AppColors.textTertiary,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                // Never surface raw "running"/"pending" — show
                                // the same branded loader used while generating.
                                if (item.isRunning) {
                                  return AiImageGeneratingOverlay(
                                    messages: item.isImage
                                        ? AppConstant.aiImageGeneratingMessages
                                        : AppConstant.aiVideoGeneratingMessages,
                                    icon: item.isImage
                                        ? AppIcons.autoAwesome
                                        : null,
                                  );
                                }
                                return Center(
                                  child: item.status.toText(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                );
                              },
                            ),
                    ),
                    if (pageCount > 0 && !busy)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.background.withValues(alpha: 0.70),
                            borderRadius: BorderRadius.circular(
                              AppStyle.radiusPill,
                            ),
                          ),
                          child: '${safeIndex + 1} of $pageCount'.toText(
                            color: const Color(0xFFF7F5EF),
                            fontSize: 10,
                            fontWeight: AppStyle.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    if (showLeft && !busy)
                      Positioned(
                        left: 8,
                        child: _GoldNavArrow(
                          icon: Icons.chevron_left_rounded,
                          onTap: onPrevious,
                        ),
                      ),
                    if (showRight && !busy)
                      Positioned(
                        right: 8,
                        child: _GoldNavArrow(
                          icon: Icons.chevron_right_rounded,
                          onTap: onNext,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        current?.isVideo == true
                            ? AppIcons.videocam
                            : AppIcons.autoAwesome,
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ),
                    12.width,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          (current == null
                                  ? AppConstant.connectionsTabWait2Fumble
                                  : (current.isVideo
                                        ? AppConstant.generateVideoMemory
                                        : AppConstant.wait2GenerateImage))
                              .toText(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: AppStyle.w800,
                                maxLine: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          2.height,
                          AppConstant.connectionsTabWait2Fumble.toText(
                            color: AppColors.primary,
                            fontSize: 11,
                            fontWeight: AppStyle.w600,
                            letterSpacing: 1.4,
                            maxLine: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (current?.createdAt != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _formatDate(current!.createdAt!).toText(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                            fontWeight: AppStyle.w500,
                          ),
                          _formatTime(current.createdAt!).toText(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                            fontWeight: AppStyle.w500,
                          ),
                        ],
                      ),
                  ],
                ),
                8.height,
                (current?.prompt.isNotEmpty == true
                        ? current!.prompt
                        : AppConstant.wait2NoCreationsYet)
                    .toText(
                      color: AppColors.textPrimary.withValues(alpha: 0.90),
                      fontSize: 14,
                      fontWeight: AppStyle.w400,
                      maxLine: 4,
                      lineHeight: 1.45,
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDate(DateTime d) =>
      '${d.day} ${_month(d.month)} ${d.year}';

  static String _formatTime(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    final ampm = d.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }

  static String _month(int m) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][m - 1];
}

class _PresetVideosCard extends ConsumerWidget {
  const _PresetVideosCard({required this.onPresetTap});

  final ValueChanged<Wait2Preset> onPresetTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(wait2PresetsControllerProvider);
    final controller = ref.read(wait2PresetsControllerProvider.notifier);

    // Base44: rounded-3xl border border-dashed border-[#C59435]/40 p-5
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(
        color: AppColors.primary.withValues(alpha: 0.40),
        radius: 24,
        strokeWidth: 1.2,
        dashWidth: 4,
        dashGap: 4,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppConstant.wait2PresetVideosTitle.toText(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: AppStyle.w700,
              letterSpacing: 1.4,
            ),
            8.height,
            AppConstant.wait2PresetVideosHint.toText(
              color: AppColors.textSecondary,
              fontSize: 14,
              fontWeight: AppStyle.w400,
              lineHeight: 1.4,
              maxLine: 4,
            ),
            16.height,
            if (state.isLoading && state.items.isEmpty)
              PresetGridSkeleton(
                semanticsLabel: AppConstant.wait2PresetsLoading,
                itemCount: 4,
                childAspectRatio: 0.86,
                spacing: 10,
              )
            else if (state.hasError && state.items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Column(
                    children: [
                      (isPresetOfflineError(state.error) ||
                                  !ConnectionManager().isConnected
                              ? AppConstant.presetsOffline
                              : AppConstant.wait2PresetsLoadFailed)
                          .toText(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: AppStyle.w500,
                            textAlign: TextAlign.center,
                            lineHeight: 1.35,
                          ),
                      10.height,
                      TextButton(
                        onPressed: () async {
                          if (await NetworkGuard.ensureOnline()) {
                            controller.loadInitial();
                          }
                        },
                        child: AppConstant.retry.toText(
                          color: AppColors.primary,
                          fontSize: 13,
                          fontWeight: AppStyle.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (state.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: AppConstant.wait2PresetsEmpty.toText(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: AppStyle.w500,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else ...[
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: state.items.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.86,
                ),
                itemBuilder: (context, index) {
                  final preset = state.items[index];
                  return _PresetSceneCard(
                    preset: preset,
                    onTap: () => onPresetTap(preset),
                  );
                },
              ),
              if (state.reachedEnd && !state.isLoadingMore && !state.hasError) ...[
                14.height,
                Center(
                  child: AppConstant.endOfPresets.toText(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: AppStyle.w500,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              if (state.hasMore || state.isLoadingMore || state.hasError) ...[
                12.height,
                if (state.isLoadingMore)
                  PresetGridSkeleton(
                    semanticsLabel: AppConstant.wait2PresetsLoading,
                    itemCount: 2,
                    childAspectRatio: 0.86,
                    spacing: 10,
                  )
                else if (state.hasError)
                  Center(
                    child: TextButton(
                      onPressed: () => controller.loadMore(retry: true),
                      child: AppConstant.presetsLoadMoreFailed.toText(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: AppStyle.w600,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Center(
                    child: TextButton(
                      onPressed: controller.loadMore,
                      child: AppConstant.loadMorePresets.toText(
                        color: AppColors.primaryMuted,
                        fontSize: 12,
                        fontWeight: AppStyle.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PresetSceneCard extends StatelessWidget {
  const _PresetSceneCard({required this.preset, required this.onTap});

  final Wait2Preset preset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.textPrimary.withValues(alpha: 0.10),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(15),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // A missing/unreadable asset shows the placeholder tile.
                      if (preset.displayImageUrl.isEmpty)
                        const _PresetImagePlaceholder()
                      else
                        CachedNetworkImage(
                          imageUrl: preset.displayImageUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, _) => const PresetImageShimmer(),
                          errorWidget: (_, _, _) =>
                              const _PresetImagePlaceholder(),
                        ),
                      if (preset.isVideoPreset)
                        const Positioned(
                          right: 8,
                          bottom: 8,
                          child: Icon(
                            AppIcons.videocam,
                            size: 18,
                            color: AppColors.textPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: preset.title.toText(
                        color: AppColors.textPrimary,
                        fontSize: 11,
                        fontWeight: AppStyle.w700,
                        letterSpacing: 0.4,
                        maxLine: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (preset.category.isNotEmpty) ...[
                      6.width,
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD1FAE5),
                          borderRadius: BorderRadius.circular(
                            AppStyle.radiusPill,
                          ),
                        ),
                        child: preset.category.toText(
                          color: const Color(0xFF065F46),
                          fontSize: 9,
                          fontWeight: AppStyle.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetImagePlaceholder extends StatelessWidget {
  const _PresetImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.surfaceElevated,
      child: Center(
        child: Icon(AppIcons.videocam, color: AppColors.textTertiary),
      ),
    );
  }
}

class _PillSegmentedControl<T> extends StatelessWidget {
  const _PillSegmentedControl({
    required this.leftValue,
    required this.rightValue,
    required this.leftLabel,
    required this.rightLabel,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final T leftValue;
  final T rightValue;
  final String leftLabel;
  final String rightLabel;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Base44: grid grid-cols-2 gap-1 rounded-full border border-[#C59435]/20 p-1
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.20)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _PillSegment(
              label: leftLabel,
              selected: selected == leftValue,
              compact: compact,
              onTap: () => onChanged(leftValue),
            ),
          ),
          4.width,
          Expanded(
            child: _PillSegment(
              label: rightLabel,
              selected: selected == rightValue,
              compact: compact,
              onTap: () => onChanged(rightValue),
            ),
          ),
        ],
      ),
    );
  }
}

class _PillSegment extends StatelessWidget {
  const _PillSegment({
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primaryMuted : AppColors.clear,
      borderRadius: BorderRadius.circular(AppStyle.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 8 : 8),
          child: label.toText(
            color: selected ? AppColors.onPrimary : AppColors.textDisabled,
            fontSize: 11,
            fontWeight: AppStyle.w700,
            letterSpacing: 0.8,
            textAlign: TextAlign.center,
            maxLine: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _OutlinedActionButton extends StatelessWidget {
  const _OutlinedActionButton({
    required this.label,
    required this.icon,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: AppColors.clear,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppStyle.radiusPill),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppStyle.radiusPill),
              border: Border.all(
                color: AppColors.primaryMuted.withValues(alpha: 0.50),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: AppColors.primaryMuted),
                8.width,
                label.toText(
                  color: AppColors.primaryMuted,
                  fontSize: 14,
                  fontWeight: AppStyle.w600,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
    required this.dashWidth,
    required this.dashGap,
  });

  final Color color;
  final double radius;
  final double strokeWidth;
  final double dashWidth;
  final double dashGap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset(strokeWidth / 2, strokeWidth / 2) &
          Size(size.width - strokeWidth, size.height - strokeWidth),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dashWidth;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashGap != dashGap;
  }
}
