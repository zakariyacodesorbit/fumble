import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fumble/core/navigation/app_routes.dart';
import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/playground_adventure.dart';
import 'package:fumble/data/models/playground_preset_share.dart';
import 'package:fumble/services/network/connection_manager.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/state/controllers/paginated_presets_controller.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/connections_screen/fumble_playground_detail_screen.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/app_error_state.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/feedback/preset_grid_skeleton.dart';

/// Fumble Playground tab — Firebase-driven adventure grid with pagination.
///
/// States: skeleton while the first page loads, offline/error with retry,
/// empty, grid with pull-to-refresh, infinite scroll with a footer (loading
/// more / retry / end of list).
class FumblePlaygroundTab extends ConsumerWidget {
  const FumblePlaygroundTab({super.key});

  Future<void> _refresh(
    PaginatedPresetsController<PlaygroundAdventure> controller,
  ) async {
    if (!await NetworkGuard.ensureOnline()) return;
    final ok = await controller.refresh();
    if (!ok) showAppToast(AppConstant.presetsRefreshFailed, isError: true);
  }

  Future<void> _retry(
    PaginatedPresetsController<PlaygroundAdventure> controller,
  ) async {
    if (await NetworkGuard.ensureOnline()) controller.loadInitial();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playgroundPresetsControllerProvider);
    final controller = ref.read(playgroundPresetsControllerProvider.notifier);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _refresh(controller),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
              notification.metrics.maxScrollExtent - 240) {
            controller.loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20.w, 18.h, 20.w, 14.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppConstant.fumblePlaygroundEyebrow.toText(
                      color: AppColors.primary,
                      fontSize: 11,
                      fontWeight: AppStyle.w600,
                      letterSpacing: 1.4,
                    ),
                    2.height,
                    AppConstant.fumblePlaygroundHeadline.toText(
                      color: AppColors.textPrimary,
                      fontSize: 24,
                      fontWeight: AppStyle.w700,
                    ),
                    2.height,
                    AppConstant.fumblePlaygroundTagline.toText(
                      color: AppColors.textPrimary,
                      fontSize: 11,
                      fontWeight: AppStyle.w500,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 0.8,
                    ),
                    const _PlaygroundSharedWithYou(),
                  ],
                ),
              ),
            ),
            if (state.isLoading && state.items.isEmpty)
              SliverToBoxAdapter(
                child: PresetGridSkeleton(
                  semanticsLabel: AppConstant.playgroundPresetsLoading,
                  padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
                  spacing: 12.w,
                ),
              )
            else if (state.hasError && state.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: AppErrorState(
                  message:
                      isPresetOfflineError(state.error) ||
                          !ConnectionManager().isConnected
                      ? AppConstant.presetsOffline
                      : AppConstant.playgroundPresetsLoadFailed,
                  onRetry: () => _retry(controller),
                ),
              )
            else if (state.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 28.w),
                    child: AppConstant.playgroundPresetsEmpty.toText(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      fontWeight: AppStyle.w500,
                      textAlign: TextAlign.center,
                      lineHeight: 1.4,
                    ),
                  ),
                ),
              )
            else ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12.w,
                    mainAxisSpacing: 12.h,
                    childAspectRatio: 0.72,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final adventure = state.items[index];
                    return _PlaygroundCard(
                      adventure: adventure,
                      onTap: () => push(
                        AppRoutes.fumblePlaygroundDetail,
                        arguments: FumblePlaygroundDetailArgs(
                          adventureId: adventure.id,
                        ),
                      ),
                    );
                  }, childCount: state.items.length),
                ),
              ),
              SliverToBoxAdapter(
                child: _PresetListFooter(
                  isLoadingMore: state.isLoadingMore,
                  reachedEnd: state.reachedEnd,
                  hasError: state.hasError && state.items.isNotEmpty,
                  onRetryMore: () => controller.loadMore(retry: true),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PresetListFooter extends StatelessWidget {
  const _PresetListFooter({
    required this.isLoadingMore,
    required this.reachedEnd,
    required this.hasError,
    required this.onRetryMore,
  });

  final bool isLoadingMore;
  final bool reachedEnd;
  final bool hasError;
  final VoidCallback onRetryMore;

  @override
  Widget build(BuildContext context) {
    if (isLoadingMore) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 28.h),
        child: PresetGridSkeleton(
          semanticsLabel: AppConstant.playgroundPresetsLoading,
          itemCount: 2,
          padding: EdgeInsets.zero,
          spacing: 12.w,
        ),
      );
    }
    if (hasError) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 28.h),
        child: Center(
          child: TextButton(
            onPressed: onRetryMore,
            child: AppConstant.presetsLoadMoreFailed.toText(
              color: AppColors.primary,
              fontSize: 13,
              fontWeight: AppStyle.w600,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    if (reachedEnd) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 28.h),
        child: AppConstant.endOfPresets.toText(
          color: AppColors.textSecondary,
          fontSize: 12,
          fontWeight: AppStyle.w500,
          textAlign: TextAlign.center,
        ),
      );
    }
    return SizedBox(height: 24.h);
  }
}

class _PlaygroundSharedWithYou extends ConsumerWidget {
  const _PlaygroundSharedWithYou();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shares =
        ref.watch(playgroundIncomingSharesProvider).valueOrNull ??
        const <PlaygroundPresetShare>[];
    if (shares.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.28)),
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
              _PlaygroundSharedTile(share: shares[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlaygroundSharedTile extends ConsumerWidget {
  const _PlaygroundSharedTile({required this.share});

  final PlaygroundPresetShare share;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adventure =
        ref.watch(playgroundPresetByIdProvider(share.adventureId)).valueOrNull;
    final title = adventure?.title ??
        (share.adventureTitle?.trim().isNotEmpty == true
            ? share.adventureTitle!
            : share.adventureId);
    final imageUrl = adventure?.displayImageUrl;
    final sender = share.senderName?.trim() ?? '';

    return Material(
      color: AppColors.background.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () {
          push(
            AppRoutes.fumblePlaygroundDetail,
            arguments: FumblePlaygroundDetailArgs(
              adventureId: share.adventureId,
              sharedByName: share.senderName,
              sharedVideoUrl: share.outputVideoUrl,
            ),
          );
        },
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
                      ? const ColoredBox(color: AppColors.surfaceElevated)
                      : CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              const ColoredBox(color: AppColors.surfaceElevated),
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

class _PlaygroundCard extends StatelessWidget {
  const _PlaygroundCard({required this.adventure, this.onTap});

  final PlaygroundAdventure adventure;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final imageUrl = adventure.displayImageUrl;
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.surface,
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
                  child: imageUrl.isEmpty
                      ? const ColoredBox(color: AppColors.surfaceElevated)
                      : CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                          placeholder: (_, _) => const PresetImageShimmer(),
                          errorWidget: (_, _, _) =>
                              const ColoredBox(color: AppColors.surfaceElevated),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    adventure.title.toText(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: AppStyle.w700,
                      letterSpacing: 0.5,
                      maxLine: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    4.height,
                    adventure.description.toText(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: AppStyle.w400,
                      maxLine: 3,
                      overflow: TextOverflow.ellipsis,
                      lineHeight: 1.35,
                    ),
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
