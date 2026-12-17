import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/services/ai/fumble_memory_validation_service.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/components/ai_image_generating_overlay.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/media/ai_image_full_view.dart';
import 'package:fumble/view/widgets/media/ai_test_video_player.dart';
import 'package:fumble/view/widgets/media/memory_mic_button.dart';

enum ConnectionAiTab { record, generation, video }

/// Base44 Half Fumble AI Image Memory subject toggle.
enum ConnectionAiMemorySubject { includeYourself, locationOnly }

/// Tabbed AI card — Record Memory / AI Image Memory / AI Video Memory (Base44).
class ConnectionAiGroupCard extends StatelessWidget {
  const ConnectionAiGroupCard({
    super.key,
    required this.tab,
    required this.onTabChanged,
    required this.noteController,
    required this.promptController,
    required this.isListening,
    required this.noteEnabled,
    this.aiImageUrl,
    this.aiVideoUrl,
    this.showImageTab = true,
    this.showVideoTab = true,
    this.showWhosInMemory = false,
    this.memorySubject = ConnectionAiMemorySubject.includeYourself,
    this.onMemorySubjectChanged,
    this.canGenerateImage = true,
    this.isGeneratingImage = false,
    this.isGeneratingVideo = false,
    this.isLockingImage = false,
    this.canLockImage = false,
    this.imageLocked = false,
    this.onRecordTap,
    this.onGenerateTap,
    this.onLockImageTap,
    this.onRegenerateVideoTap,
    this.onEditTap,
    this.onSaveMemoryTap,
    this.canSaveMemory = false,
    this.memorySaved = false,
    this.memoryCheck,
    this.isValidatingMemory = false,
    this.isVoiceStarting = false,
  });

  final ConnectionAiTab tab;
  final ValueChanged<ConnectionAiTab> onTabChanged;
  final TextEditingController noteController;
  final TextEditingController promptController;
  final bool isListening;
  final bool noteEnabled;
  final String? aiImageUrl;
  final String? aiVideoUrl;

  /// When false, hides AI Image Memory tab (e.g. scan preview).
  final bool showImageTab;

  /// When false (Half Fumble detail), hides AI Video Memory tab.
  final bool showVideoTab;

  /// Half Fumble Base44: Include yourself / Location only.
  final bool showWhosInMemory;
  final ConnectionAiMemorySubject memorySubject;
  final ValueChanged<ConnectionAiMemorySubject>? onMemorySubjectChanged;

  /// When false, generate stays disabled and shows "Add where you met first."
  final bool canGenerateImage;
  final bool isGeneratingImage;
  final bool isGeneratingVideo;
  final bool isLockingImage;
  final bool canLockImage;
  final bool imageLocked;
  final VoidCallback? onRecordTap;
  final VoidCallback? onGenerateTap;
  final VoidCallback? onLockImageTap;
  final VoidCallback? onRegenerateVideoTap;
  final VoidCallback? onEditTap;
  final VoidCallback? onSaveMemoryTap;
  final bool canSaveMemory;

  /// True after a successful save with no unsaved edits (shows Base44 status line).
  final bool memorySaved;

  /// Last server check. Ticks show only while the note still matches [FumbleMemoryCheck.memory].
  final FumbleMemoryCheck? memoryCheck;

  /// True while Save the memory is waiting on the validation API.
  final bool isValidatingMemory;

  /// True while mic permissions / STT init is in progress (spinner).
  final bool isVoiceStarting;

  List<ConnectionAiTab> get _tabs => [
        ConnectionAiTab.record,
        if (showImageTab) ConnectionAiTab.generation,
        if (showVideoTab) ConnectionAiTab.video,
      ];

  @override
  Widget build(BuildContext context) {
    final activeTab = _tabs.contains(tab) ? tab : ConnectionAiTab.record;

    // Base44: rounded-2xl border border-[#C59435]/20 bg-card
    // Do not clip the whole card — that was cutting the bottom Generate CTA.
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Base44: grid border-b border-white/10 — omit when only Record Memory.
          if (_tabs.length > 1)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(15),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.textPrimary.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    for (final entry in _tabs)
                      Expanded(
                        child: _AiTabChip(
                          label: switch (entry) {
                            // Base44 wraps each tab title onto two lines.
                            ConnectionAiTab.record => 'RECORD\nMEMORY',
                            ConnectionAiTab.generation => 'AI IMAGE\nMEMORY',
                            ConnectionAiTab.video => 'AI VIDEO\nMEMORY',
                          },
                          selected: activeTab == entry,
                          onTap: () => onTabChanged(entry),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: switch (activeTab) {
              ConnectionAiTab.record => _RecordMemoryPanel(
                noteController: noteController,
                enabled: noteEnabled,
                isListening: isListening,
                isVoiceStarting: isVoiceStarting,
                memorySaved: memorySaved,
                memoryCheck: memoryCheck,
                isValidatingMemory: isValidatingMemory,
                onRecordTap: onRecordTap,
                onSaveTap: onSaveMemoryTap,
                canSave: canSaveMemory,
              ),
              ConnectionAiTab.generation => _AiGenerationPanel(
                noteController: noteController,
                imageUrl: aiImageUrl,
                isGenerating: isGeneratingImage,
                isLocking: isLockingImage,
                showWhosInMemory: showWhosInMemory,
                memorySubject: memorySubject,
                onMemorySubjectChanged: onMemorySubjectChanged,
                canGenerate: canGenerateImage,
                onGenerateTap: onGenerateTap,
              ),
              ConnectionAiTab.video => _AiVideoPanel(
                noteController: noteController,
                videoUrl: aiVideoUrl,
                isGenerating: isGeneratingVideo,
                onRegenerateTap: onRegenerateVideoTap,
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _AiTabChip extends StatelessWidget {
  const _AiTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Base44: text-[10px] font-bold uppercase leading-tight tracking-[.08em]
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
        child: Column(
          children: [
            SizedBox(
              height: 26,
              child: Center(
                child: label.toText(
                  color: selected
                      ? AppColors.primaryMuted
                      : AppColors.textDisabled,
                  fontSize: 10,
                  fontWeight: AppStyle.w700,
                  letterSpacing: 0.8,
                  textAlign: TextAlign.center,
                  maxLine: 2,
                  lineHeight: 1.25,
                ),
              ),
            ),
            8.height,
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 2,
              width: double.infinity,
              decoration: BoxDecoration(
                color: selected ? AppColors.primaryMuted : AppColors.clear,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordMemoryPanel extends StatelessWidget {
  const _RecordMemoryPanel({
    required this.noteController,
    required this.enabled,
    required this.isListening,
    this.isVoiceStarting = false,
    this.memorySaved = false,
    this.memoryCheck,
    this.isValidatingMemory = false,
    this.onRecordTap,
    this.onSaveTap,
    this.canSave = false,
  });

  final TextEditingController noteController;
  final bool enabled;
  final bool isListening;
  final bool isVoiceStarting;
  final bool memorySaved;
  final FumbleMemoryCheck? memoryCheck;
  final bool isValidatingMemory;
  final VoidCallback? onRecordTap;
  final VoidCallback? onSaveTap;
  final bool canSave;

  int _wordCount(String value) {
    return value
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: noteController,
      builder: (context, _) {
        final text = noteController.text;
        final words = _wordCount(text);
        final check = memoryCheck;
        final matched = check != null && text.trim() == check.memory.trim()
            ? check
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Base44: rounded-xl border border-[#D9A52A]/25 bg-black/40 p-3
            Container(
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
                  AppConstant.typeItOrSayItInOneGo.toText(
                    color: AppColors.primaryMuted,
                    fontSize: 10,
                    fontWeight: AppStyle.w700,
                    letterSpacing: 1.6,
                  ),
                  4.height,
                  AppConstant.fumbledMemoryHint.toText(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: AppStyle.w400,
                    lineHeight: 1.45,
                  ),
                  8.height,
                  _MemoryChecklistRow(
                    label: AppConstant.memoryChecklistPlace,
                    mark: _markFor(matched?.place, checked: matched != null),
                  ),
                  6.height,
                  _MemoryChecklistRow(
                    label: AppConstant.memoryChecklistInsideOutside,
                    mark: _markFor(
                      matched?.insideOutside,
                      checked: matched != null,
                    ),
                  ),
                  6.height,
                  _MemoryChecklistRow(
                    label: AppConstant.memoryChecklistFirstTime,
                    mark: _markFor(
                      matched?.firstTime,
                      checked: matched != null,
                    ),
                  ),
                  6.height,
                  _MemoryChecklistRow(
                    label: AppConstant.memoryChecklistOccasion,
                    mark: _markFor(
                      matched?.occasion,
                      checked: matched != null,
                      optional: true,
                    ),
                  ),
                  8.height,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.background.withValues(alpha: 0.40),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.20),
                            ),
                          ),
                          child: TextField(
                            controller: noteController,
                            enabled: enabled,
                            maxLines: 5,
                            minLines: 4,
                            cursorColor: AppColors.primary,
                            inputFormatters: [
                              _MaxWordsFormatter(
                                AppConstant.fumbledMemoryMaxWords,
                              ),
                            ],
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: AppColors.textPrimary,
                              fontFamily: AppStyle.fontFamily,
                              fontFamilyFallback: AppStyle.fontFamilyFallback,
                            ),
                            decoration: InputDecoration(
                              isDense: false,
                              filled: false,
                              hintText: AppConstant.typeMemoryHint,
                              hintStyle: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: AppColors.textDisabled,
                                fontFamily: AppStyle.fontFamily,
                                fontFamilyFallback:
                                    AppStyle.fontFamilyFallback,
                              ),
                              contentPadding: const EdgeInsets.all(12),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ),
                      8.width,
                      MemoryMicButton(
                        isListening: isListening,
                        isStarting: isVoiceStarting,
                        // Mic must stay tappable while listening so the user
                        // can stop (note field is disabled during listen).
                        onTap: (isListening || enabled) ? onRecordTap : null,
                      ),
                    ],
                  ),
                  4.height,
                  Align(
                    alignment: Alignment.centerRight,
                    child: AppConstant.fumbledMemoryWordCount(words).toText(
                      color: AppColors.textSecondary.withValues(alpha: 0.70),
                      fontSize: 10,
                      fontWeight: AppStyle.w500,
                    ),
                  ),
                  8.height,
                  _FullWidthOutlineButton(
                    label: isValidatingMemory
                        ? AppConstant.checkingTheMemory
                        : isListening || isVoiceStarting
                        ? AppConstant.readingItMemory
                        : AppConstant.saveTheMemory,
                    icon: AppIcons.autoAwesome,
                    onTap: isListening || isVoiceStarting || isValidatingMemory
                        ? null
                        : (canSave ? onSaveTap : null),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MemoryChecklistRow extends StatelessWidget {
  const _MemoryChecklistRow({required this.label, required this.mark});

  final String label;
  final _MemoryMark mark;

  @override
  Widget build(BuildContext context) {
    final passed = mark == _MemoryMark.passed;
    final missed = mark == _MemoryMark.missed;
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

enum _MemoryMark { waiting, passed, missed }

_MemoryMark _markFor(
  bool? value, {
  required bool checked,
  bool optional = false,
}) {
  if (!checked || value == null) return _MemoryMark.waiting;
  if (value) return _MemoryMark.passed;
  return optional ? _MemoryMark.waiting : _MemoryMark.missed;
}

class _AiGenerationPanel extends StatelessWidget {
  const _AiGenerationPanel({
    required this.noteController,
    this.imageUrl,
    this.isGenerating = false,
    this.isLocking = false,
    this.showWhosInMemory = false,
    this.memorySubject = ConnectionAiMemorySubject.includeYourself,
    this.onMemorySubjectChanged,
    this.canGenerate = true,
    this.onGenerateTap,
  });

  final TextEditingController noteController;
  final String? imageUrl;
  final bool isGenerating;
  final bool isLocking;
  final bool showWhosInMemory;
  final ConnectionAiMemorySubject memorySubject;
  final ValueChanged<ConnectionAiMemorySubject>? onMemorySubjectChanged;
  final bool canGenerate;
  final VoidCallback? onGenerateTap;

  @override
  Widget build(BuildContext context) {
    final memory = noteController.text.trim();
    final busy = isGenerating || isLocking;
    final hasImage = imageUrl?.trim().isNotEmpty ?? false;
    final generateLabel =
        memorySubject == ConnectionAiMemorySubject.locationOnly
            ? AppConstant.generateLocationMemory
            : AppConstant.generateImageMemory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _YourMemoryCard(memory: memory),
        if (hasImage || busy) ...[
          12.height,
          Stack(
            alignment: Alignment.center,
            children: [
              _AiMediaFrame(
                imageUrl: imageUrl,
                aspectRatio: 16 / 10,
                // Hide sparkle placeholder under the loader — it reads as overlap.
                hidePlaceholder: busy,
                onTap: hasImage && !busy
                    ? () => showAiImageFullView(
                          context: context,
                          imageUrl: imageUrl!,
                        )
                    : null,
              ),
              if (isGenerating)
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: const AiImageGeneratingOverlay(),
                  ),
                ),
            ],
          ),
        ],
        if (showWhosInMemory) ...[
          12.height,
          // Base44: text-[10px] font-bold uppercase tracking-[.12em]
          // text-muted-foreground, centered in the panel
          AppConstant.whosInTheMemory.toText(
            color: AppColors.textSecondary,
            fontSize: 10,
            fontWeight: AppStyle.w700,
            letterSpacing: 1.2,
            textAlign: TextAlign.center,
          ),
          6.height,
          Row(
            children: [
              Expanded(
                child: _MemorySubjectChip(
                  label: AppConstant.includeYourself,
                  selected: memorySubject ==
                      ConnectionAiMemorySubject.includeYourself,
                  onTap: busy
                      ? null
                      : () => onMemorySubjectChanged?.call(
                            ConnectionAiMemorySubject.includeYourself,
                          ),
                ),
              ),
              8.width,
              Expanded(
                child: _MemorySubjectChip(
                  label: AppConstant.locationOnly,
                  selected: memorySubject ==
                      ConnectionAiMemorySubject.locationOnly,
                  onTap: busy
                      ? null
                      : () => onMemorySubjectChanged?.call(
                            ConnectionAiMemorySubject.locationOnly,
                          ),
                ),
              ),
            ],
          ),
        ],
        12.height,
        _FullWidthOutlineButton(
          label: isGenerating ? AppConstant.generating : generateLabel,
          icon: AppIcons.autoAwesome,
          fontSize: showWhosInMemory ? 14 : 11,
          onTap: busy || !canGenerate ? null : onGenerateTap,
        ),
        if (!canGenerate && !busy) ...[
          8.height,
          AppConstant.addWhereYouMetFirst.toText(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: AppStyle.w400,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class _MemorySubjectChip extends StatelessWidget {
  const _MemorySubjectChip({
    required this.label,
    required this.selected,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Base44: rounded-xl border; selected gold fill / unselected white/15
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primaryMuted.withValues(alpha: 0.15)
                : AppColors.clear,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? AppColors.primaryMuted
                  : AppColors.textPrimary.withValues(alpha: 0.15),
            ),
          ),
          child: label.toText(
            color: selected ? AppColors.textPrimary : AppColors.textSecondary,
            fontSize: 11,
            fontWeight: AppStyle.w700,
            letterSpacing: 0.8,
            textAlign: TextAlign.center,
            maxLine: 2,
          ),
        ),
      ),
    );
  }
}

class _AiVideoPanel extends StatelessWidget {
  const _AiVideoPanel({
    required this.noteController,
    this.videoUrl,
    this.isGenerating = false,
    this.onRegenerateTap,
  });

  final TextEditingController noteController;
  final String? videoUrl;
  final bool isGenerating;
  final VoidCallback? onRegenerateTap;

  @override
  Widget build(BuildContext context) {
    final memory = noteController.text.trim();
    final hasVideo = videoUrl?.trim().isNotEmpty ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _YourMemoryCard(memory: memory),
        12.height,
        Stack(
          children: [
            // Same border/clip pattern as [_AiMediaFrame]: keep the stroke
            // outside ClipRRect so top L/R corners are not eaten by the player.
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.primaryMuted.withValues(alpha: 0.20),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                // Base44 Full Fumble AI Video: aspect-[9/16] portrait, contain.
                child: SizedBox(
                  width: double.infinity,
                  height: AppConstant.fullFumbleVideoPreviewMaxHeight,
                  // While generating, solid frame only — no poster/empty icon
                  // under the loader. Empty state uses videocam icon (Wait 2).
                  child: isGenerating
                      ? const ColoredBox(color: AppColors.background)
                      : AiTestVideoPlayer(
                          key: ValueKey(
                            videoUrl?.trim().isNotEmpty == true
                                ? videoUrl!.trim()
                                : 'ai-video-empty',
                          ),
                          url: videoUrl,
                          aspectRatio: AppConstant.fullFumbleVideoAspectRatio,
                          fillsParent: true,
                          fit: BoxFit.contain,
                          backgroundColor: AppColors.background,
                          borderRadius: BorderRadius.zero,
                          showBorder: false,
                        ),
                ),
              ),
            ),
            if (isGenerating)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: const AiImageGeneratingOverlay(
                    messages: AppConstant.aiVideoGeneratingMessages,
                    // Ring-only — camera icon under/inside the loader looks overlapping.
                    icon: null,
                  ),
                ),
              ),
          ],
        ),
        12.height,
        _FullWidthOutlineButton(
          label: isGenerating
              ? AppConstant.generating
              : (hasVideo
                  ? AppConstant.regenerateVideo
                  : AppConstant.generateVideo),
          icon: AppIcons.videocam,
          onTap: isGenerating ? null : onRegenerateTap,
        ),
      ],
    );
  }
}

class _YourMemoryCard extends StatelessWidget {
  const _YourMemoryCard({required this.memory});

  final String memory;

  @override
  Widget build(BuildContext context) {
    final body = memory.isEmpty ? AppConstant.typeMemoryHint : memory;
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
          AppConstant.yourMemory.toText(
            color: AppColors.primaryMuted,
            fontSize: 10,
            fontWeight: AppStyle.w700,
            letterSpacing: 1.6,
          ),
          4.height,
          body.toText(
            color: AppColors.textSecondary,
            fontSize: 14,
            fontWeight: AppStyle.w400,
            lineHeight: 1.45,
            maxLine: 8,
          ),
        ],
      ),
    );
  }
}

class _AiMediaFrame extends StatelessWidget {
  const _AiMediaFrame({
    this.imageUrl,
    this.aspectRatio = 16 / 10,
    this.onTap,
    this.hidePlaceholder = false,
  });

  final String? imageUrl;
  final double aspectRatio;
  final VoidCallback? onTap;

  /// When true (e.g. generating overlay), skip empty-state / error icons.
  final bool hidePlaceholder;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final hasNetwork = url.isNotEmpty && !hidePlaceholder;

    final media = hasNetwork
        ? CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            width: double.infinity,
            height: double.infinity,
            placeholder: (_, _) =>
                const ColoredBox(color: AppColors.surfaceElevated),
            errorWidget: (_, _, _) => const ColoredBox(
              color: AppColors.surfaceElevated,
            ),
          )
        : const ColoredBox(color: AppColors.surfaceElevated);

    return Material(
      color: AppColors.clear,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.primaryMuted.withValues(alpha: 0.20),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: media,
            ),
          ),
        ),
      ),
    );
  }
}

class _FullWidthOutlineButton extends StatelessWidget {
  const _FullWidthOutlineButton({
    required this.label,
    required this.icon,
    this.onTap,
    this.fontSize = 11,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = enabled
        ? AppColors.primaryMuted
        : AppColors.primaryMuted.withValues(alpha: 0.40);
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(AppStyle.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppStyle.radiusPill),
            border: Border.all(
              color: color.withValues(alpha: enabled ? 0.50 : 0.30),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: color),
              8.width,
              Flexible(
                child: label.toText(
                  color: color,
                  fontSize: fontSize,
                  fontWeight: AppStyle.w700,
                  letterSpacing: 1.2,
                  textAlign: TextAlign.center,
                  maxLine: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MaxWordsFormatter extends TextInputFormatter {
  _MaxWordsFormatter(this.maxWords);

  final int maxWords;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final words = newValue.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length <= maxWords) return newValue;
    final limited = words.take(maxWords).join(' ');
    return TextEditingValue(
      text: limited,
      selection: TextSelection.collapsed(offset: limited.length),
    );
  }
}
