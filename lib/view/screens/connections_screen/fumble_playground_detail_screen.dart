import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/connection.dart';
import 'package:fumble/data/models/playground_adventure.dart';
import 'package:fumble/data/models/playground_creation.dart';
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
import 'package:fumble/view/widgets/layout/profile_avatar.dart';
import 'package:fumble/view/widgets/media/ai_test_video_player.dart';
import 'package:fumble/view/widgets/media/video_player_actions.dart';

class FumblePlaygroundDetailArgs {
  const FumblePlaygroundDetailArgs({
    required this.adventureId,
    this.sharedByName,
    this.sharedVideoUrl,
  });

  final String adventureId;
  final String? sharedByName;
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

/// Connected Fumble only — profiles shown when the user is connected.
class _PickerPerson {
  const _PickerPerson({
    required this.peerUid,
    required this.name,
    this.photoUrl,
  });

  final String peerUid;
  final String name;
  final String? photoUrl;
}

class FumblePlaygroundDetailScreen extends ConsumerStatefulWidget {
  const FumblePlaygroundDetailScreen({
    super.key,
    required this.adventureId,
    this.sharedByName,
    this.sharedVideoUrl,
  });

  final String adventureId;
  final String? sharedByName;
  final String? sharedVideoUrl;

  @override
  ConsumerState<FumblePlaygroundDetailScreen> createState() =>
      _FumblePlaygroundDetailScreenState();
}

class _FumblePlaygroundDetailScreenState
    extends ConsumerState<FumblePlaygroundDetailScreen> {
  String? _selectedPeerUid;
  // final _commentController = TextEditingController();
  // final _comments = <_ThreadComment>[];
  var _generating = false;
  String? _generatedVideoUrl;

  @override
  void dispose() {
    // _commentController.dispose();
    super.dispose();
  }

  List<_PickerPerson> _pickerPeople(List<Connection> connections) {
    return [
      for (final c in connections)
        _PickerPerson(
          peerUid: c.peerUid,
          name: c.name,
          photoUrl: c.photoUrl,
        ),
    ];
  }

  bool get _isBusy {
    if (_generating) return true;
    final creations =
        ref.read(playgroundCreationsProvider).valueOrNull ??
        const <PlaygroundCreation>[];
    return _isRemoteGenerating(creations);
  }

  Future<void> _shareWithFumble(
    PlaygroundAdventure adventure,
    String? videoUrl,
  ) async {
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
      title: adventure.title,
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
    if (_isBusy) {
      final leave = await _confirmLeaveWhileGenerating();
      if (!leave || !mounted) return;
    }
    pop();
  }

  Future<void> _generateVideo({
    required PlaygroundAdventure adventure,
    required _PickerPerson person,
  }) async {
    if (_isBusy) return;
    if (!await NetworkGuard.ensureOnline()) return;

    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final ownerPhoto = profile?.photoUrl?.trim() ?? '';
    final hasOwnerPhoto =
        ownerPhoto.startsWith('http://') || ownerPhoto.startsWith('https://');
    if (!hasOwnerPhoto) {
      showAppToast(AppConstant.playgroundNeedProfilePhoto, isError: true);
      return;
    }

    final peerPhoto = person.photoUrl?.trim() ?? '';
    final hasPeerPhoto =
        peerPhoto.startsWith('http://') || peerPhoto.startsWith('https://');
    if (!hasPeerPhoto) {
      showAppToast(AppConstant.playgroundNeedPeerPhoto, isError: true);
      return;
    }

    if (adventure.imageUrl.trim().isEmpty) {
      showAppToast(AppConstant.playgroundNeedSourceImage, isError: true);
      return;
    }

    if (!await NetworkGuard.ensureOnline()) return;

    setState(() => _generating = true);
    try {
      final result = await ref
          .read(playgroundAiVideoServiceProvider)
          .generate(adventure: adventure, peerUid: person.peerUid);
      if (!mounted) return;
      final url = result.outputVideoUrl?.trim() ?? '';
      setState(() {
        _generating = false;
        if (url.isNotEmpty) _generatedVideoUrl = url;
      });
      showAppToast(AppConstant.playgroundVideoReady);
      ref.invalidate(currentUserProfileProvider);
      ref.invalidate(playgroundCreationsProvider);
    } on Wait2AiException catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      showAppToast(e.message, isError: true);
    } catch (e, st) {
      debugPrint('[PlaygroundVideo] unexpected: $e\n$st');
      if (!mounted) return;
      setState(() => _generating = false);
      showAppToast(AppConstant.playgroundVideoFailed, isError: true);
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

  String? _latestAdventureVideoUrl(List<PlaygroundCreation> creations) {
    final key = widget.adventureId.trim().toLowerCase();
    for (final c in creations) {
      if (!c.isPlaygroundVideo || !c.succeeded) continue;
      if ((c.adventureId ?? '').trim().toLowerCase() != key) continue;
      final url = c.outputVideoUrl?.trim() ?? '';
      if (url.isNotEmpty) return url;
    }
    return null;
  }

  bool _isRemoteGenerating(List<PlaygroundCreation> creations) {
    final key = widget.adventureId.trim().toLowerCase();
    return creations.any(
      (c) =>
          c.isPlaygroundVideo &&
          c.isRunning &&
          (c.adventureId ?? '').trim().toLowerCase() == key,
    );
  }

  @override
  Widget build(BuildContext context) {
    final adventureAsync =
        ref.watch(playgroundPresetByIdProvider(widget.adventureId));
    final adventure = adventureAsync.valueOrNull;
    final connectionsAsync = ref.watch(connectionsProvider);
    final connections = connectionsAsync.valueOrNull ?? const <Connection>[];
    final people = _pickerPeople(connections);
    final aiCoins =
        ref.watch(currentUserProfileProvider).valueOrNull?.aiCoins ?? 0;
    final creations =
        ref.watch(playgroundCreationsProvider).valueOrNull ??
        const <PlaygroundCreation>[];
    final remoteGenerating = _isRemoteGenerating(creations);
    final generating = _generating || remoteGenerating;
    final streamedUrl = _latestAdventureVideoUrl(creations);
    final ownUrl = (_generatedVideoUrl ?? streamedUrl)?.trim();
    final sharedUrl = widget.sharedVideoUrl?.trim();
    final generatedUrl = (ownUrl != null && ownUrl.isNotEmpty)
        ? ownUrl
        : (sharedUrl != null && sharedUrl.isNotEmpty ? sharedUrl : null);
    final hasGenerated = generatedUrl != null && generatedUrl.isNotEmpty;
    final canShare = ownUrl != null && ownUrl.startsWith('https://');

    _PickerPerson? selected;
    for (final p in people) {
      if (p.peerUid == _selectedPeerUid) {
        selected = p;
        break;
      }
    }
    // Drop selection if the connection list no longer includes them.
    if (_selectedPeerUid != null && selected == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _selectedPeerUid = null);
      });
    }

    final canGenerate = selected != null && !generating;
    final selectedLabel =
        selected == null ? AppConstant.pickAFumbleAbove : selected.name;
    final previewUrl = hasGenerated ? generatedUrl : adventure?.videoUrl;

    if (adventureAsync.isLoading && adventure == null) {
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

    if (adventure == null || !adventure.isActive) {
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
                  AppConstant.playgroundAdventureUnavailable.toText(
                    color: AppColors.textSecondary,
                    fontSize: 15,
                    fontWeight: AppStyle.w500,
                    textAlign: TextAlign.center,
                    lineHeight: 1.4,
                  ),
                  if (adventureAsync.hasError) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => ref.invalidate(
                        playgroundPresetByIdProvider(widget.adventureId),
                      ),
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

    return PopScope(
      canPop: !generating,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onBack();
      },
      child: BaseScreenWidget(
        builder: (context) => ScaffoldContent(
          appBar: AppAppBar(
            title: adventure.title,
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
                          child: adventure.displayImageUrl.trim().isEmpty
                              ? const ColoredBox(color: AppColors.background)
                              : CachedNetworkImage(
                                  imageUrl: adventure.displayImageUrl,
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
                    const SizedBox(height: 16),
                    AppConstant.whoAreYouFumblingWith.toText(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: AppStyle.w700,
                      letterSpacing: 1.68,
                      textAlign: TextAlign.start,
                    ),
                    const SizedBox(height: 12),
                    if (connectionsAsync.isLoading && people.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else if (people.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: AppConstant.playgroundNoConnections.toText(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: AppStyle.w500,
                          textAlign: TextAlign.center,
                          lineHeight: 1.4,
                        ),
                      )
                    else
                      _FumblePickerGrid(
                        people: people,
                        selectedPeerUid: _selectedPeerUid,
                        enabled: !generating,
                        onSelect: (peerUid) {
                          if (generating) return;
                          setState(() => _selectedPeerUid = peerUid);
                        },
                      ),
                    const SizedBox(height: 28),
                    Column(
                      children: [
                        _SelectedFumbleAvatar(person: selected),
                        const SizedBox(height: 12),
                        selectedLabel.toText(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: AppStyle.w700,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        _GenerateAdventureButton(
                          enabled: canGenerate,
                          generating: generating,
                          hasGenerated: hasGenerated,
                          onPressed: canGenerate && selected != null
                              ? () => _generateVideo(
                                    adventure: adventure,
                                    person: selected!,
                                  )
                              : null,
                        ),
                        if (generating) ...[
                          const SizedBox(height: 10),
                          AppConstant.playgroundVideoTakesAboutAMinute.toText(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: AppStyle.w400,
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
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
                                    messages: AppConstant
                                        .playgroundVideoGeneratingMessages,
                                    icon: null,
                                  ),
                                )
                              : AiTestVideoPlayer(
                                  key: ValueKey(
                                    previewUrl ?? adventure.displayImageUrl,
                                  ),
                                  url: previewUrl,
                                  posterImageUrl: adventure.displayImageUrl,
                                  aspectRatio: 9 / 16,
                                  fit: BoxFit.cover,
                                  backgroundColor: AppColors.background,
                                  borderRadius: BorderRadius.circular(15),
                                  showBorder: false,
                                  autoPlay: hasGenerated,
                                ),
                        ),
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
                                    adventure,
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

class _FumblePickerGrid extends StatelessWidget {
  const _FumblePickerGrid({
    required this.people,
    required this.selectedPeerUid,
    required this.onSelect,
    this.enabled = true,
  });

  final List<_PickerPerson> people;
  final String? selectedPeerUid;
  final ValueChanged<String> onSelect;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: people.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.92,
      ),
      itemBuilder: (context, index) {
        final person = people[index];
        final selected = person.peerUid == selectedPeerUid;
        return _FumblePickCard(
          name: person.name,
          photoUrl: person.photoUrl,
          selected: selected,
          onTap: enabled ? () => onSelect(person.peerUid) : null,
        );
      },
    );
  }
}

class _FumblePickCard extends StatelessWidget {
  const _FumblePickCard({
    required this.name,
    this.photoUrl,
    this.selected = false,
    this.onTap,
  });

  final String name;
  final String? photoUrl;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primaryMuted.withValues(alpha: 0.10)
                : AppColors.clear,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppColors.primaryMuted
                  : AppColors.textPrimary.withValues(alpha: 0.10),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if ((photoUrl ?? '').trim().isEmpty)
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primary.withValues(alpha: 0.15),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    AppIcons.person,
                    color: AppColors.primary,
                    size: 28,
                  ),
                )
              else
                ProfileAvatar(photoUrl: photoUrl, name: name, size: 64),
              const SizedBox(height: 8),
              name.toText(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: AppStyle.w600,
                textAlign: TextAlign.center,
                maxLine: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedFumbleAvatar extends StatelessWidget {
  const _SelectedFumbleAvatar({this.person});

  final _PickerPerson? person;

  @override
  Widget build(BuildContext context) {
    const size = 96.0;
    final hasPhoto = (person?.photoUrl ?? '').trim().isNotEmpty;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primary.withValues(alpha: 0.15),
        border: Border.all(
          color: person == null
              ? AppColors.primary.withValues(alpha: 0.45)
              : AppColors.primaryMuted,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: person == null || !hasPhoto
          ? const Icon(
              AppIcons.person,
              color: AppColors.primary,
              size: 40,
            )
          : ProfileAvatar(
              photoUrl: person!.photoUrl,
              name: person!.name,
              size: size - 4,
            ),
    );
  }
}

class _GenerateAdventureButton extends StatelessWidget {
  const _GenerateAdventureButton({
    required this.enabled,
    required this.generating,
    required this.hasGenerated,
    this.onPressed,
  });

  final bool enabled;
  final bool generating;
  final bool hasGenerated;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    const labelColor = Color(0xFF000000);
    final label = generating
        ? AppConstant.generatingEllipsis
        : (hasGenerated
              ? AppConstant.generateAnotherAdventure
              : AppConstant.generateAdventure);
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: enabled || generating
            ? AppColors.primaryMuted
            : AppColors.primaryMuted.withValues(alpha: 0.40),
        borderRadius: BorderRadius.circular(AppStyle.radiusPill),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(AppStyle.radiusPill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (generating) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: labelColor,
                    ),
                  ),
                  8.width,
                ],
                label.toText(
                  color: enabled || generating
                      ? labelColor
                      : labelColor.withValues(alpha: 0.55),
                  fontSize: 12,
                  fontWeight: AppStyle.w700,
                  letterSpacing: 1.44,
                  textAlign: TextAlign.center,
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
              const Icon(
                AppIcons.share,
                size: 16,
                color: AppColors.primaryMuted,
              ),
              8.width,
              AppConstant.shareWithAFumble.toText(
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
