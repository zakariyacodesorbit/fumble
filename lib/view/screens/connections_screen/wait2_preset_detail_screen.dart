import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/wait2_creation.dart';
import 'package:fumble/data/models/wait2_preset.dart';
import 'package:fumble/services/ai/wait_2_ai_image_service.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/components/ai_image_generating_overlay.dart';
import 'package:fumble/view/screens/my_fumble_screen/components/ai_coins_badge.dart';
import 'package:fumble/view/screens/setting_screen/components/setting_actions.dart';
import 'package:fumble/view/widgets/base/base_screen_widget.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/feedback/preset_grid_skeleton.dart';
import 'package:fumble/view/widgets/layout/app_app_bar.dart';
// import 'package:fumble/view/widgets/layout/profile_avatar.dart';
import 'package:fumble/view/widgets/media/ai_test_video_player.dart';
import 'package:fumble/view/widgets/media/video_player_actions.dart';

class Wait2PresetDetailArgs {
  const Wait2PresetDetailArgs({
    required this.presetId,
    this.sharedByName,
    this.sharedVideoUrl,
  });

  final String presetId;
  /// When opened from an incoming share, optional sender label.
  final String? sharedByName;
  /// Generated clip sent with the share. The recipient plays this.
  final String? sharedVideoUrl;
}

// Thread UI — uncomment with the real thread implementation.
/*
class _ThreadComment {
  const _ThreadComment({
    required this.name,
    required this.dateLabel,
    required this.body,
    this.photoUrl,
  });

  final String name;
  final String dateLabel;
  final String body;
  final String? photoUrl;
}
*/

/// Wait 2 Fumble preset detail — Base44 `/wait/:id`.
class Wait2PresetDetailScreen extends ConsumerStatefulWidget {
  const Wait2PresetDetailScreen({
    super.key,
    required this.presetId,
    this.sharedByName,
    this.sharedVideoUrl,
  });

  final String presetId;
  final String? sharedByName;
  final String? sharedVideoUrl;

  @override
  ConsumerState<Wait2PresetDetailScreen> createState() =>
      _Wait2PresetDetailScreenState();
}

class _Wait2PresetDetailScreenState
    extends ConsumerState<Wait2PresetDetailScreen> {
  // final _commentController = TextEditingController();
  // final _comments = <_ThreadComment>[];
  var _generating = false;
  String? _generatedVideoUrl;

  @override
  void dispose() {
    // _commentController.dispose();
    super.dispose();
  }

  Future<void> _shareWithFumble(Wait2Preset preset, String? videoUrl) async {
    if (_isBusy) return;
    final url = videoUrl?.trim() ?? '';
    if (!url.startsWith('https://')) {
      showAppToast(AppConstant.shareNeedGeneratedVideo, isError: true);
      return;
    }
    if (!await NetworkGuard.ensureOnline()) return;
    if (!mounted) return;
    await VideoPlayerActions.share(
      context: context,
      url: url,
      title: preset.title,
    );
  }

  bool get _isBusy {
    if (_generating) return true;
    final creations =
        ref.read(wait2CreationsProvider).valueOrNull ?? const <Wait2Creation>[];
    return _isRemoteGenerating(creations);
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
    if (_isBusy) {
      final leave = await _confirmLeaveWhileGenerating();
      if (!leave || !mounted) return;
    }
    pop();
  }

  Future<void> _generateVideo(Wait2Preset preset) async {
    if (_isBusy) return;
    if (!await NetworkGuard.ensureOnline()) return;

    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final photo = profile?.photoUrl?.trim() ?? '';
    final hasPhoto =
        photo.startsWith('http://') || photo.startsWith('https://');
    if (!hasPhoto) {
      showAppToast(AppConstant.wait2PresetNeedProfilePhoto, isError: true);
      return;
    }
    // Image presets are personalized from their still; video presets are
    // edited from their source clip.
    if (preset.isVideoPreset) {
      if ((preset.videoUrl ?? '').trim().isEmpty) {
        showAppToast(AppConstant.wait2PresetNeedSourceVideo, isError: true);
        return;
      }
    } else if (preset.displayImageUrl.trim().isEmpty &&
        preset.imageUrl.trim().isEmpty) {
      showAppToast(AppConstant.wait2PresetNeedSourceImage, isError: true);
      return;
    }

    // Re-check connectivity right before the callable (long-running job).
    if (!await NetworkGuard.ensureOnline()) return;

    setState(() => _generating = true);
    try {
      final result = await ref
          .read(wait2AiVideoServiceProvider)
          .generateFromPreset(preset: preset);
      if (!mounted) return;
      final url = result.outputVideoUrl?.trim() ?? '';
      setState(() {
        _generating = false;
        if (url.isNotEmpty) _generatedVideoUrl = url;
      });
      showAppToast(AppConstant.wait2VideoReady);
      ref.invalidate(currentUserProfileProvider);
      ref.invalidate(wait2CreationsProvider);
    } on Wait2AiException catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[Wait2PresetVideo] unexpected: $e\n$st');
      if (!mounted) return;
      setState(() => _generating = false);
      showAppToast(AppConstant.wait2VideoFailed, isError: true);
    }
  }

  Future<void> _saveVideo(String url) async {
    if (_isBusy) return;
    if (!await NetworkGuard.ensureOnline()) return;
    await VideoPlayerActions.download(url: url);
  }

  /*
  void _postComment() {
    if (_isBusy) return;
    final text = _commentController.text.trim();
    if (text.isEmpty) return;
    final me = ref.read(currentUserProfileProvider).valueOrNull;
    setState(() {
      _comments.insert(
        0,
        _ThreadComment(
          name: me?.name.trim().isNotEmpty == true
              ? me!.name
              : (me?.firstName.trim().isNotEmpty == true
                    ? me!.firstName
                    : 'You'),
          dateLabel: 'Just now',
          body: text,
          photoUrl: me?.photoUrl,
        ),
      );
      _commentController.clear();
    });
  }
  */

  /// Latest AI video for this preset from creations stream (survives reopen).
  String? _latestPresetVideoUrl(List<Wait2Creation> creations) {
    final key = widget.presetId.trim().toLowerCase();
    for (final c in creations) {
      if (!c.isPresetVideo || !c.succeeded) continue;
      if ((c.presetId ?? '').trim().toLowerCase() != key) continue;
      final url = c.outputVideoUrl?.trim() ?? '';
      if (url.isNotEmpty) return url;
    }
    return null;
  }

  bool _isRemoteGenerating(List<Wait2Creation> creations) {
    final key = widget.presetId.trim().toLowerCase();
    return creations.any(
      (c) =>
          c.isPresetVideo &&
          c.isRunning &&
          (c.presetId ?? '').trim().toLowerCase() == key,
    );
  }

  @override
  Widget build(BuildContext context) {
    final presetAsync = ref.watch(wait2PresetByIdProvider(widget.presetId));
    final preset = presetAsync.valueOrNull;
    final aiCoins =
        ref.watch(currentUserProfileProvider).valueOrNull?.aiCoins ?? 0;
    final creations =
        ref.watch(wait2CreationsProvider).valueOrNull ??
        const <Wait2Creation>[];
    final remoteGenerating = _isRemoteGenerating(creations);
    final generating = _generating || remoteGenerating;
    final streamedUrl = _latestPresetVideoUrl(creations);
    final ownUrl = (_generatedVideoUrl ?? streamedUrl)?.trim();
    final sharedUrl = widget.sharedVideoUrl?.trim();
    final generatedUrl = (ownUrl != null && ownUrl.isNotEmpty)
        ? ownUrl
        : (sharedUrl != null && sharedUrl.isNotEmpty ? sharedUrl : null);
    final hasGenerated = generatedUrl != null && generatedUrl.isNotEmpty;
    final canShare = ownUrl != null && ownUrl.startsWith('https://');

    if (presetAsync.isLoading && preset == null) {
      return BaseScreenWidget(
        builder: (context) => ScaffoldContent(
          appBar: AppAppBar(
            title: AppConstant.brand,
            brandTitle: true,
            showBack: true,
            onBack: pop,
          ),
          body: const PresetDetailSkeleton(),
        ),
      );
    }

    if (preset == null || !preset.isActive) {
      return BaseScreenWidget(
        builder: (context) => ScaffoldContent(
          appBar: AppAppBar(
            title: AppConstant.brand,
            brandTitle: true,
            showBack: true,
            onBack: pop,
          ),
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppConstant.wait2PresetUnavailable.toText(
                    color: AppColors.textSecondary,
                    fontSize: 15,
                    fontWeight: AppStyle.w500,
                    textAlign: TextAlign.center,
                    lineHeight: 1.4,
                  ),
                  if (presetAsync.hasError) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(wait2PresetByIdProvider(widget.presetId)),
                      child: AppConstant.retry.toText(
                        color: AppColors.primary,
                        fontSize: 14,
                        fontWeight: AppStyle.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final sharedBy = widget.sharedByName?.trim() ?? '';
    final previewUrl = hasGenerated ? generatedUrl : preset.videoUrl;
    final showMediaFrame = generating ||
        ((previewUrl ?? '').trim().isNotEmpty || preset.imageUrl.isNotEmpty);

    return PopScope(
      canPop: !generating,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onBack();
      },
      child: BaseScreenWidget(
        builder: (context) => ScaffoldContent(
          appBar: AppAppBar(
            title: preset.title,
            showBack: true,
            onBack: _onBack,
            headingBelowActions: true,
            titleFontSize: 20,
            titleFontWeight: AppStyle.w700,
            actions: [
              AiCoinsBadge(count: aiCoins),
            ],
          ),
          body: GestureDetector(
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            behavior: HitTestBehavior.opaque,
            child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 256,
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: 0.30,
                        child: preset.displayImageUrl.trim().isEmpty
                            ? const ColoredBox(color: AppColors.background)
                            : CachedNetworkImage(
                                imageUrl: preset.displayImageUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, _) =>
                                    const PresetImageShimmer(),
                                errorWidget: (_, _, _) => const ColoredBox(
                                  color: AppColors.background,
                                ),
                              ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppColors.background.withValues(alpha: 0.35),
                              AppColors.background.withValues(alpha: 0.70),
                              AppColors.background,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  const SizedBox(height: 12),
                  preset.subtitle.toText(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: AppStyle.w400,
                    lineHeight: 1.4,
                  ),
                  const SizedBox(height: 4),
                  AppConstant.wait2PresetDetailHint.toText(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: AppStyle.w400,
                  ),
                  if (sharedBy.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    '${AppConstant.wait2SharedBy} $sharedBy'.toText(
                      color: AppColors.primaryMuted,
                      fontSize: 12,
                      fontWeight: AppStyle.w600,
                    ),
                  ],
                  const SizedBox(height: 28),
                  Column(
                    children: [
                      _GenerateVideoButton(
                        generating: generating,
                        hasGenerated: hasGenerated,
                        onTap: generating
                            ? null
                            : () => _generateVideo(preset),
                      ),
                      if (generating) ...[
                        const SizedBox(height: 10),
                        AppConstant.wait2VideoTakesAboutAMinute.toText(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: AppStyle.w400,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (showMediaFrame) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.primaryMuted.withValues(
                                alpha: 0.30,
                              ),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: generating
                              ? SizedBox(
                                  width: double.infinity,
                                  height: AppConstant.wait2PreviewMaxHeight,
                                  child: const AiImageGeneratingOverlay(
                                    messages:
                                        AppConstant.aiVideoGeneratingMessages,
                                    // Match Full / Wait 2 video: ring-only loader.
                                    icon: null,
                                  ),
                                )
                              : AiTestVideoPlayer(
                                  key: ValueKey(
                                    previewUrl ?? preset.displayImageUrl,
                                  ),
                                  url: previewUrl,
                                  posterImageUrl: preset.displayImageUrl,
                                  aspectRatio: AppConstant.wait2AspectRatio,
                                  fit: BoxFit.contain,
                                  backgroundColor: AppColors.background,
                                  borderRadius: BorderRadius.circular(15),
                                  showBorder: false,
                                  autoPlay: hasGenerated,
                                ),
                        ),
                      ],
                      if (hasGenerated && !generating) ...[
                        const SizedBox(height: 12),
                        _OutlinedActionButton(
                          icon: Icons.check_rounded,
                          label: AppConstant.saveThisVideo,
                          onTap: () => _saveVideo(generatedUrl),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _ShareWithFumbleButton(
                        onTap: generating
                            ? null
                            : () => _shareWithFumble(
                                  preset,
                                  canShare ? ownUrl : null,
                                ),
                      ),
                      const SizedBox(height: 50),
                    ],
                  ),
                  // const SizedBox(height: 32),
                  // _ThreadCard(
                  //   comments: _comments,
                  //   controller: _commentController,
                  //   onPost: _postComment,
                  // ),
                  // const SizedBox(height: 24),
                ],
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}

class _GenerateVideoButton extends StatelessWidget {
  const _GenerateVideoButton({
    required this.generating,
    required this.hasGenerated,
    this.onTap,
  });

  final bool generating;
  final bool hasGenerated;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const labelColor = Color(0xFF000000);
    final label = generating
        ? AppConstant.generatingEllipsis
        : (hasGenerated
            ? AppConstant.generateAnotherVideo
            : AppConstant.generateVideo);
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: AppColors.primaryMuted,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppStyle.radiusPill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (generating)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: labelColor,
                    ),
                  )
                else
                  const Icon(
                    Icons.movie_creation_outlined,
                    size: 16,
                    color: labelColor,
                  ),
                8.width,
                label.toText(
                  color: labelColor,
                  fontSize: 12,
                  fontWeight: AppStyle.w700,
                  letterSpacing: 1.44,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlinedActionButton extends StatelessWidget {
  const _OutlinedActionButton({
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(AppStyle.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppStyle.radiusPill),
            border: Border.all(
              color: AppColors.primaryMuted.withValues(alpha: 0.50),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: AppColors.primaryMuted),
              8.width,
              label.toText(
                color: AppColors.primaryMuted,
                fontSize: 12,
                fontWeight: AppStyle.w700,
                letterSpacing: 1.44,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareWithFumbleButton extends StatelessWidget {
  const _ShareWithFumbleButton({this.onTap});

  final VoidCallback? onTap;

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
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppStyle.radiusPill),
            border: Border.all(
              color: color.withValues(alpha: enabled ? 0.50 : 0.35),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(AppIcons.share, size: 16, color: color),
              8.width,
              AppConstant.shareWithAFumble.toText(
                color: color,
                fontSize: 12,
                fontWeight: AppStyle.w700,
                letterSpacing: 1.44,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Thread widgets — uncomment with the real thread implementation.
/*
class _ThreadCard extends StatelessWidget {
  const _ThreadCard({
    required this.comments,
    required this.controller,
    required this.onPost,
  });

  final List<_ThreadComment> comments;
  final TextEditingController controller;
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppConstant.playgroundTheThread.toText(
            color: AppColors.primary,
            fontSize: 12,
            fontWeight: AppStyle.w700,
            letterSpacing: 1.68,
          ),
          const SizedBox(height: 4),
          AppConstant.playgroundThreadHint.toText(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: AppStyle.w400,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 2,
                  maxLines: 4,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontFamily: AppStyle.fontFamily,
                  ),
                  cursorColor: AppColors.primaryMuted,
                  decoration: InputDecoration(
                    hintText: AppConstant.playgroundCommentHint,
                    hintStyle: TextStyle(
                      color: AppColors.textDisabled,
                      fontSize: 14,
                      fontFamily: AppStyle.fontFamily,
                    ),
                    filled: true,
                    fillColor: AppColors.background,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: AppColors.primary.withValues(alpha: 0.30),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppColors.primaryMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final enabled = value.text.trim().isNotEmpty;
                  return Material(
                    color: enabled
                        ? AppColors.primaryMuted
                        : AppColors.primaryMuted.withValues(alpha: 0.40),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: enabled ? onPost : null,
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Icon(
                            Icons.send_outlined,
                            color: Color(0xFF000000),
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (comments.isEmpty)
            AppConstant.playgroundNoComments.toText(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: AppStyle.w500,
            )
          else
            for (var i = 0; i < comments.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              _ThreadCommentTile(comment: comments[i]),
            ],
        ],
      ),
    );
  }
}

class _ThreadCommentTile extends StatelessWidget {
  const _ThreadCommentTile({required this.comment});

  final _ThreadComment comment;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileAvatar(
          photoUrl: comment.photoUrl,
          name: comment.name,
          size: 36,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: comment.name.toText(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: AppStyle.w700,
                      maxLine: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  comment.dateLabel.toText(
                    color: const Color(0xFF808080),
                    fontSize: 11,
                    fontWeight: AppStyle.w400,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              comment.body.toText(
                color: AppColors.textPrimary.withValues(alpha: 0.85),
                fontSize: 14,
                fontWeight: AppStyle.w400,
                lineHeight: 1.35,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
*/
